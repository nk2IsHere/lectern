import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:prismarine_frame/prismarine_frame.dart';

const _components = {5120: 1, 5121: 1, 5122: 2, 5123: 2, 5125: 4, 5126: 4};
const _counts = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4, 'MAT4': 16};

/// One attribute stream of a pool: its glTF accessor shape and the bytes
/// of every vertex so far, tightly packed.
class _Stream {
  _Stream(this.componentType, this.type, this.normalized);
  final int componentType;
  final String type;
  final bool normalized;
  final bytes = BytesBuilder(copy: false);
  int get elementSize => _components[componentType]! * _counts[type]!;
}

class _Pool {
  _Pool(this.layout);
  final String layout;
  final streams = <String, _Stream>{};
  final indices = BytesBuilder(copy: false);
  int vertexCount = 0, indexCount = 0;
}

/// Where a mesh's editable form is: a GLB and, for a rig's GLB (several
/// meshes and a skin), the glTF mesh's name; null takes the GLB's own
/// editable mesh.
typedef MeshSource = ({String path, String? mesh});

/// Concatenates the batches of [meshes] (by stem) into one pool per vertex
/// layout (skinned meshes, with joints and weights, land in pools of their
/// own), written as GLBs into [outDir]. A mesh's primitives share its
/// vertices: they go in once, at the mesh's base vertex, and each primitive
/// keeps its own indices (relative to the mesh) as a range of the pool's
/// 32-bit index buffer.
///
/// The editable glTF mesh is the input, never the shipped `<name> streams`
/// copy; a mesh without an editable form is left out and listed in
/// [skipped].
({List<CookedPool> pools, Map<String, List<CookedBatch>> meshes}) cookGeometry(
  Map<String, MeshSource> meshes,
  String outDir,
  List<String> skipped,
) {
  final pools = <String, _Pool>{};
  final order = <String>[];
  final batches = <String, List<CookedBatch>>{};
  final read = <String, ({Map<String, Object?> json, Uint8List bin})>{};
  final stems = meshes.keys.toList()..sort();
  for (final stem in stems) {
    final src = meshes[stem]!;
    final glb = read[src.path] ??= readGlb(File(src.path).readAsBytesSync());
    final j = glb.json;
    final mesh = [
      for (final m in (j['meshes'] as List?) ?? const [])
        if (src.mesh == null
            ? !((m as Map)['name'] as String? ?? '').endsWith(' streams')
            : (m as Map)['name'] == src.mesh)
          m,
    ].firstOrNull;
    if (mesh == null) {
      skipped.add(stem);
      continue;
    }
    final acc = (j['accessors']! as List).cast<Map<String, Object?>>();
    final views = (j['bufferViews']! as List).cast<Map<String, Object?>>();
    final prims = (mesh['primitives']! as List).cast<Map<String, Object?>>();
    // Primitives of one mesh share one attribute set in our slices; the
    // pool is chosen by the first's layout and the vertices go in once.
    // The converter numbers TEXCOORD_n in each mesh's own set order and
    // names the shipped set in extras.uvSets (`uv<set>` → n); a pool's
    // streams are named by the shipped set (`UV<set>`), so two meshes whose
    // TEXCOORD_1 are different sets never share a stream.
    final uvSets = {
      for (final MapEntry(:key, :value)
          in (((mesh['extras'] as Map?)?['uvSets'] as Map?) ?? const {})
              .entries)
        'TEXCOORD_$value': 'UV${(key as String).substring(2)}',
    };
    final attrs = {
      for (final MapEntry(:key, :value)
          in (prims.first['attributes']! as Map).cast<String, int>().entries)
        (uvSets[key] ??
                (key.startsWith('TEXCOORD_') ? 'UV${key.substring(9)}' : key)):
            value,
    };
    final names = attrs.keys.toList()..sort();
    String shape(int i) {
      final a = acc[i];
      return '${a['componentType']}:${a['type']}'
          '${a['normalized'] == true ? ':n' : ''}';
    }

    final layout = [for (final n in names) '$n:${shape(attrs[n]!)}'].join('|');
    final pool = pools.putIfAbsent(layout, () {
      order.add(layout);
      return _Pool(layout);
    });
    final baseVertex = pool.vertexCount;
    final vertexCount = acc[attrs['POSITION']!]['count']! as int;
    for (final n in names) {
      final a = acc[attrs[n]!];
      final s = pool.streams.putIfAbsent(
        n,
        () => _Stream(
          a['componentType']! as int,
          a['type']! as String,
          a['normalized'] == true,
        ),
      );
      s.bytes.add(_packed(glb.bin, a, views, s.elementSize));
    }
    pool.vertexCount += vertexCount;
    final out = <CookedBatch>[];
    for (final p in prims) {
      final ia = acc[p['indices']! as int];
      final idx = _indices(glb.bin, ia, views);
      out.add(
        CookedBatch(
          pool: order.indexOf(layout),
          firstIndex: pool.indexCount,
          indexCount: idx.length,
          baseVertex: baseVertex,
          material: (p['material'] as int?) ?? -1,
          startIndex:
              ((p['extras'] as Map?)?['telltale'] as Map?)?['mStartIndex']
                  as int? ??
              -1,
          sphere: _sphereOf(p),
        ),
      );
      pool.indices.add(idx.buffer.asUint8List());
      pool.indexCount += idx.length;
    }
    // The shadow batches (the shadow maps' own index buffer): the mesh's
    // extras name each one's indices and batch record.
    for (final s
        in ((mesh['extras'] as Map?)?['shadowBatches'] as List?) ?? const []) {
      final b = s as Map;
      final idx = _indices(glb.bin, acc[b['indices']! as int], views);
      final t = b['telltale'] as Map?;
      out.add(
        CookedBatch(
          pool: order.indexOf(layout),
          firstIndex: pool.indexCount,
          indexCount: idx.length,
          baseVertex: baseVertex,
          material: (b['material'] as int?) ?? -1,
          startIndex: t?['mStartIndex'] as int? ?? -1,
          sphere: _sphereOf({
            'extras': {'telltale': t},
          }),
          shadow: true,
        ),
      );
      pool.indices.add(idx.buffer.asUint8List());
      pool.indexCount += idx.length;
    }
    batches[stem] = out;
  }
  final cooked = <CookedPool>[];
  for (var i = 0; i < order.length; i++) {
    final p = pools[order[i]]!;
    final file = 'pool_$i.glb';
    File('$outDir/$file').writeAsBytesSync(_poolGlb(p));
    cooked.add(
      CookedPool(
        file: file,
        layout: p.layout,
        vertexCount: p.vertexCount,
        indexCount: p.indexCount,
      ),
    );
  }
  return (pools: cooked, meshes: batches);
}

/// A primitive's bounding sphere from its T3MeshBatch extras (centre xyz,
/// radius), or an unknown one.
List<double> _sphereOf(Map<String, Object?> p) {
  final t = (p['extras'] as Map?)?['telltale'] as Map?;
  final s = t?['mBoundingSphere'] as Map?;
  final c = s?['mCenter'] as List?;
  final r = s?['mRadius'] as num?;
  if (c == null || r == null) return const [0, 0, 0, -1];
  return [for (final v in c) (v as num).toDouble(), r.toDouble()];
}

/// Accessor [a]'s elements, tightly packed (a strided view is
/// de-interleaved).
Uint8List _packed(
  Uint8List bin,
  Map<String, Object?> a,
  List<Map<String, Object?>> views,
  int size,
) {
  final v = views[a['bufferView']! as int];
  final count = a['count']! as int;
  final start =
      ((v['byteOffset'] as int?) ?? 0) + ((a['byteOffset'] as int?) ?? 0);
  final stride = (v['byteStride'] as int?) ?? size;
  if (stride == size) {
    return Uint8List.sublistView(bin, start, start + size * count);
  }
  final out = Uint8List(size * count);
  for (var e = 0; e < count; e++) {
    out.setRange(e * size, e * size + size, bin, start + e * stride);
  }
  return out;
}

/// Accessor [a]'s indices as 32-bit values.
Uint32List _indices(
  Uint8List bin,
  Map<String, Object?> a,
  List<Map<String, Object?>> views,
) {
  final v = views[a['bufferView']! as int];
  final count = a['count']! as int;
  final start =
      ((v['byteOffset'] as int?) ?? 0) + ((a['byteOffset'] as int?) ?? 0);
  final d = ByteData.sublistView(bin);
  final out = Uint32List(count);
  final type = a['componentType']! as int;
  for (var i = 0; i < count; i++) {
    out[i] = switch (type) {
      5121 => d.getUint8(start + i),
      5123 => d.getUint16(start + 2 * i, Endian.little),
      _ => d.getUint32(start + 4 * i, Endian.little),
    };
  }
  return out;
}

/// A pool as a viewable glTF: each stream an accessor over all vertices,
/// one uint32 index accessor and one primitive drawing everything (indices
/// are mesh-relative, so the viewer's picture is only a sanity check).
Uint8List _poolGlb(_Pool p) {
  final b = GltfBuilder();
  final attributes = <String, int>{};
  for (final MapEntry(key: name, value: s) in p.streams.entries) {
    final view = b.addView(s.bytes.toBytes(), target: 34962);
    attributes[name] = b.addAccessor({
      'bufferView': view,
      'componentType': s.componentType,
      'type': s.type,
      'count': p.vertexCount,
      if (s.normalized) 'normalized': true,
    });
  }
  final iv = b.addView(p.indices.toBytes(), target: 34963);
  final indices = b.addAccessor({
    'bufferView': iv,
    'componentType': 5125,
    'type': 'SCALAR',
    'count': p.indexCount,
  });
  b.json['meshes'] = [
    {
      'name': p.layout,
      'primitives': [
        {'attributes': attributes, 'indices': indices},
      ],
    },
  ];
  return b.toGlb();
}
