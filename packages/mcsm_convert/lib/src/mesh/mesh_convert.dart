import 'dart:math';
import 'dart:typed_data';

import 'package:telltale/telltale.dart';

import '../gltf/gltf_builder.dart';
import '../gltf/mat4.dart';

class TextureBinding {
  const TextureBinding(
    this.uri, {
    required this.nearest,
    required this.wrapS,
    required this.wrapT,
  });
  final String uri;
  final bool nearest;
  final String wrapS, wrapT;
}

const _slotNames = {
  1: 'lightmap',
  2: 'normal',
  3: 'environment',
  4: 'detail',
  11: 'emissive',
};

Object? _plain(Object? v) => switch (v) {
  MetaSymbol s => hex64(s.crc),
  MetaHandle h => hex64(h.crc),
  MetaObject o => {for (final e in o.fields.entries) e.key: _plain(e.value)},
  List l => [for (final e in l) _plain(e)],
  MetaF32Bits b => 'f32:${b.bits.toRadixString(16)}',
  _ => v,
};

/// glTF requires unit normals; some source vertices carry (0,0,0) (mostly on degenerate
/// triangles). Use the area-weighted normal of the triangles using the vertex, else +Y.
void _repairZeroNormals(MeshS1 mesh, Float32List out, List<int> zero) {
  final p = mesh.attribute(0);
  final pc = mesh.component(0)!.count;
  final acc = {for (final v in zero) v: Float64List(3)};
  for (final set in mesh.sets) {
    for (
      var i = set.startIndex;
      i < set.startIndex + 3 * set.numPrimitives;
      i += 3
    ) {
      final a = mesh.indices[i],
          b = mesh.indices[i + 1],
          c = mesh.indices[i + 2];
      if (!acc.containsKey(a) && !acc.containsKey(b) && !acc.containsKey(c)) {
        continue;
      }
      double d(int v, int k) => p[v * pc + k] - p[a * pc + k];
      final cx = d(b, 1) * d(c, 2) - d(b, 2) * d(c, 1);
      final cy = d(b, 2) * d(c, 0) - d(b, 0) * d(c, 2);
      final cz = d(b, 0) * d(c, 1) - d(b, 1) * d(c, 0);
      for (final v in {a, b, c}) {
        final s = acc[v];
        if (s == null) continue;
        s[0] += cx;
        s[1] += cy;
        s[2] += cz;
      }
    }
  }
  for (final MapEntry(key: v, value: s) in acc.entries) {
    final l = sqrt(s[0] * s[0] + s[1] * s[1] + s[2] * s[2]);
    final (x, y, z) = l > 1e-12
        ? (s[0] / l, s[1] / l, s[2] / l)
        : (0.0, 1.0, 0.0);
    out[v * 3] = x;
    out[v * 3 + 1] = y;
    out[v * 3 + 2] = z;
  }
}

/// S1 D3DMesh → GLB (docs/formats/visual.md; spec plan 2b rules).
Uint8List convertMeshS1(
  MeshS1 mesh, {
  SkeletonInfo? skeleton,
  TextureBinding? Function(int textureCrc)? textures,
  SymbolNames? names,
}) {
  final b = GltfBuilder();
  if (mesh.vertexCount == 0 || mesh.sets.isEmpty) {
    // glTF meshes need >= 1 primitive: an empty source mesh becomes a named empty node.
    b.setScene([
      b.addNode({'name': mesh.name}),
    ]);
    return b.toGlb();
  }
  final attrs = <String, int>{};
  attrs['POSITION'] = b.addFloatAccessor(
    mesh.attribute(0),
    'VEC3',
    minMax: true,
  );
  var repairedNormals = 0;
  if (mesh.component(2) != null) {
    final n = mesh.attribute(2);
    final c = mesh.component(2)!.count;
    final out = Float32List(mesh.vertexCount * 3);
    final zero = <int>[];
    for (var v = 0; v < mesh.vertexCount; v++) {
      final x = n[v * c], y = n[v * c + 1], z = n[v * c + 2];
      final l = (x * x + y * y + z * z);
      if (l == 0) zero.add(v);
      final inv = l > 0 ? 1 / sqrt(l) : 0.0;
      out[v * 3] = x * inv;
      out[v * 3 + 1] = y * inv;
      out[v * 3 + 2] = z * inv;
    }
    if (zero.isNotEmpty) {
      _repairZeroNormals(mesh, out, zero);
      repairedNormals = zero.length;
    }
    attrs['NORMAL'] = b.addFloatAccessor(out, 'VEC3');
  }
  if (mesh.component(7)?.count == 4) {
    final t = mesh.attribute(7);
    for (var v = 0; v < mesh.vertexCount; v++) {
      t[v * 4 + 3] = t[v * 4 + 3] < 0 ? -1 : 1;
    }
    attrs['TANGENT'] = b.addFloatAccessor(t, 'VEC4');
  }
  // glTF numbers TEXCOORD_n contiguously from 0; the source slot of each set goes to mesh extras.
  final uvSets = <String, int>{};
  for (final (slot, name) in const [
    (1, 'uv0'),
    (9, 'lightmap'),
    (10, 'detail'),
  ]) {
    if (mesh.component(slot)?.count == 2) {
      attrs['TEXCOORD_${uvSets.length}'] = b.addFloatAccessor(
        mesh.attribute(slot),
        'VEC2',
      );
      uvSets[name] = uvSets.length;
    }
  }
  if (mesh.component(5)?.count == 4) {
    attrs['COLOR_0'] = b.addUByte4Accessor(
      mesh.attributeBytes(5),
      normalized: true,
    );
  }
  if (mesh.component(8)?.count == 3) {
    attrs['_TOON_NORMAL'] = b.addFloatAccessor(mesh.attribute(8), 'VEC3');
  }

  int? skin;
  final jointNodes = <int>[];
  if (skeleton != null &&
      mesh.bonePalettes.isNotEmpty &&
      mesh.component(4) != null) {
    final blend = mesh.attributeBytes(4);
    final bc = mesh.component(4)!.count;
    final joints = Uint16List(mesh.vertexCount * 4);
    final weights = Float32List(mesh.vertexCount * 4);
    final w = mesh.component(3) != null ? mesh.attribute(3) : null;
    final wc = mesh.component(3)?.count ?? 0;
    for (final set in mesh.sets) {
      if (set.bonePalette < 0) continue;
      final pal = mesh.bonePalettes[set.bonePalette];
      for (var v = set.minVert; v <= set.maxVert; v++) {
        var sum = 0.0;
        for (var k = 0; k < (w == null ? 1 : 4); k++) {
          final local = blend[v * bc + k] ~/ 3;
          if (local >= pal.length) {
            throw TelltaleFormatError(
              '${mesh.name}: blend index ${blend[v * bc + k]} beyond palette ${set.bonePalette}',
            );
          }
          final sym = pal[local];
          final j =
              skeleton.indexOf(sym) ??
              (throw TelltaleFormatError(
                '${mesh.name}: palette bone ${hex64(sym)} not in skeleton',
              ));
          joints[v * 4 + k] = j;
          final wt = w == null ? 1.0 : w[v * wc + k].abs();
          weights[v * 4 + k] = wt;
          sum += wt;
        }
        if (sum > 0) {
          for (var k = 0; k < 4; k++) {
            weights[v * 4 + k] /= sum;
          }
        }
        for (var k = 0; k < 4; k++) {
          // Zero-weight slots must not reference a joint (glTF validator warning otherwise).
          if (weights[v * 4 + k] == 0) joints[v * 4 + k] = 0;
        }
      }
    }
    attrs['JOINTS_0'] = b.addUShort4Accessor(joints);
    attrs['WEIGHTS_0'] = b.addFloatAccessor(weights, 'VEC4');

    final globals = <Float64List>[];
    for (var i = 0; i < skeleton.joints.length; i++) {
      final j = skeleton.joints[i];
      final local = mat4Compose(j.localPos, j.localQuat);
      globals.add(
        j.parentIndex < 0 ? local : mat4Mul(globals[j.parentIndex], local),
      );
    }
    final ibm = Float32List(16 * skeleton.joints.length);
    for (var i = 0; i < globals.length; i++) {
      ibm.setRange(i * 16, i * 16 + 16, mat4InvertAffine(globals[i]));
    }
    final firstJoint = (b.json['nodes'] as List?)?.length ?? 0;
    for (var i = 0; i < skeleton.joints.length; i++) {
      final j = skeleton.joints[i];
      jointNodes.add(
        b.addNode({
          'name': names?.nameOf(j.name) ?? hex64(j.name),
          'translation': j.localPos,
          'rotation': j.localQuat,
          if (skeleton.joints.any((c) => c.parentIndex == i))
            'children': [
              for (var c = 0; c < skeleton.joints.length; c++)
                if (skeleton.joints[c].parentIndex == i) firstJoint + c,
            ],
        }),
      );
    }
    skin = b.addSkin({
      'joints': jointNodes,
      'inverseBindMatrices': b.addMatrixAccessor(ibm),
      'skeleton': jointNodes.first,
    });
  }

  final texCache = <int, int?>{};
  int? textureIndex(int crc) => texCache.putIfAbsent(crc, () {
    final tb = textures?.call(crc);
    if (tb == null) return null;
    return b.addTexture(
      b.addImage(tb.uri),
      b.addSampler(nearest: tb.nearest, wrapS: tb.wrapS, wrapT: tb.wrapT),
    );
  });

  final prims = <Map<String, Object?>>[];
  for (var s = 0; s < mesh.sets.length; s++) {
    final set = mesh.sets[s];
    final idx = Uint16List.sublistView(
      mesh.indices,
      set.startIndex,
      set.startIndex + 3 * set.numPrimitives,
    );
    TextureRefS1? ref(int slot) {
      final i = set.txIndex[slot];
      return i >= 0 && i < mesh.textures[slot].length
          ? mesh.textures[slot][i]
          : null;
    }

    final diffuse = ref(0);
    final alpha = set.raw['mAlphaMode'] as int;
    final mat = b.addMaterial({
      'name': '${mesh.name}#$s',
      'pbrMetallicRoughness': {
        'metallicFactor': 0.0,
        'roughnessFactor': 1.0,
        if (diffuse != null &&
            uvSets['uv0'] != null &&
            textureIndex(diffuse.texture) != null)
          'baseColorTexture': {
            'index': textureIndex(diffuse.texture),
            if (uvSets['uv0'] != 0) 'texCoord': uvSets['uv0'],
          },
      },
      'alphaMode': switch (alpha) {
        0 => 'OPAQUE',
        2 || 3 || 4 => 'MASK',
        _ => 'BLEND',
      },
      if (alpha >= 2 && alpha <= 4) 'alphaCutoff': 0.5,
      'doubleSided': set.flags & 0x10 != 0,
      'extras': {
        'telltale': _plain(set.raw),
        'textures': {
          for (final e in _slotNames.entries)
            if (ref(e.key) != null)
              e.value:
                  textures?.call(ref(e.key)!.texture)?.uri ??
                  hex64(ref(e.key)!.texture),
        },
      },
    });
    prims.add({
      'attributes': attrs,
      'indices': b.addIndexAccessor(Uint16List.fromList(idx)),
      'material': mat,
    });
  }
  final meshIndex = b.addMesh(
    mesh.name,
    prims,
    extras: {
      if (uvSets.isNotEmpty) 'uvSets': uvSets,
      if (repairedNormals > 0) 'repairedZeroNormals': repairedNormals,
    },
  );
  final meshNode = b.addNode({
    'name': mesh.name,
    'mesh': meshIndex,
    'skin': ?skin,
  });
  b.setScene([meshNode, if (jointNodes.isNotEmpty) jointNodes.first]);
  return b.toGlb();
}
