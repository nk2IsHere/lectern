import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart' show FsceneVertices, fsceneVertices;
import 'package:mcsm_paths/mcsm_paths.dart' show GameFile;
import 'package:prismarine_assets/prismarine_assets.dart';
import 'package:prismarine_frame/prismarine_frame.dart';

/// Where a mesh's editable form is: a GLB and, for a rig's GLB (several
/// meshes and a skin), the glTF mesh's name; null takes the GLB's own
/// editable mesh. [name] is the GLB as the scene asks for it (its stem, or
/// `rigs/<rig>`), which S1's primitives are named by: on a volume that keeps
/// case [file] can spell it otherwise (slice files' case lookup).
typedef MeshSource = ({GameFile file, String? mesh, String name});

/// Concatenates the batches of [meshes] (by stem) into one pool per vertex
/// layout (skinned meshes, with joints and weights, land in pools of their
/// own), written as GLBs into [outDir]. A mesh's primitives share its
/// vertices: they go in once, at the mesh's base vertex, and each primitive
/// keeps its own indices (relative to the mesh) as a range of the pool's
/// 32-bit index buffer.
///
/// The editable glTF mesh is the input, never the shipped `<name> streams`
/// copy; a mesh without one is listed in [skipped]. [fscene] (S1) packs each
/// primitive on vertices of its own as [fsceneVertices] does.
({List<CookedPool> pools, Map<String, List<CookedBatch>> meshes}) cookGeometry(
  Map<String, MeshSource> meshes,
  String outDir,
  List<String> skipped, {
  bool fscene = false,
}) {
  final pools = GeometryPools(generator: 'mcsm_convert');
  final batches = <String, List<CookedBatch>>{};
  final read = <GameFile, ({Map<String, Object?> json, Uint8List bin})>{};
  final stems = meshes.keys.toList()..sort();
  for (final stem in stems) {
    final src = meshes[stem]!;
    final glb = read[src.file] ??= readGlb(src.file.bytes());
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
    final prims = (mesh['primitives']! as List).cast<Map<String, Object?>>();
    if (fscene) {
      // Named as S1's builder names its primitives (look_glb.dart,
      // skin_once.dart): the GLB's name ([MeshSource.name]), then `#k` over
      // every primitive of the GLB in mesh order; one batch each over its
      // whole index list. Without a named mesh every mesh of the GLB is
      // cooked: some hold two of one name (ui_action_arrowCurved's #2 and
      // #3 are its second's), and a draw of a later one found no batch.
      final doc = GltfDocument(j, [glb.bin]);
      var k = 0;
      for (final m in (j['meshes'] as List?) ?? const []) {
        final ps = ((m as Map)['primitives']! as List)
            .cast<Map<String, Object?>>();
        final name = m['name'] as String? ?? '';
        final take = src.mesh == null
            ? !name.endsWith(' streams')
            : name == src.mesh;
        for (final p in ps) {
          final at = k++;
          if (!take) continue;
          batches['${src.name}#$at'] = [
            _addFscene(pools, fsceneVertices(doc, p), p),
          ];
        }
      }
      continue;
    }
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
    final (:pool, :baseVertex) = pools.addVertices(j, glb.bin, attrs);
    final out = <CookedBatch>[];
    for (final p in prims) {
      final (:firstIndex, :indexCount) = pools.addIndices(
        pool,
        j,
        glb.bin,
        p['indices']! as int,
      );
      out.add(
        CookedBatch(
          pool: pool,
          firstIndex: firstIndex,
          indexCount: indexCount,
          baseVertex: baseVertex,
          material: (p['material'] as int?) ?? -1,
          startIndex:
              ((p['extras'] as Map?)?['telltale'] as Map?)?['mStartIndex']
                  as int? ??
              -1,
          sphere: _sphereOf(p),
        ),
      );
    }
    // The shadow batches (the shadow maps' own index buffer): the mesh's
    // extras name each one's indices and batch record.
    for (final s
        in ((mesh['extras'] as Map?)?['shadowBatches'] as List?) ?? const []) {
      final b = s as Map;
      final (:firstIndex, :indexCount) = pools.addIndices(
        pool,
        j,
        glb.bin,
        b['indices']! as int,
      );
      final t = b['telltale'] as Map?;
      out.add(
        CookedBatch(
          pool: pool,
          firstIndex: firstIndex,
          indexCount: indexCount,
          baseVertex: baseVertex,
          material: (b['material'] as int?) ?? -1,
          startIndex: t?['mStartIndex'] as int? ?? -1,
          sphere: _sphereOf({
            'extras': {'telltale': t},
          }),
          shadow: true,
        ),
      );
    }
    batches[stem] = out;
  }
  return (pools: pools.write(outDir), meshes: batches);
}

/// The stream names, offsets and glTF types of [FsceneVertices]' floats.
const _fsceneStreams = [
  ('POSITION', 0, 'VEC3'),
  ('NORMAL', 3, 'VEC3'),
  ('UV0', 6, 'VEC2'),
  ('UV1', 8, 'VEC2'),
  ('COLOR_0', 10, 'VEC4'),
  ('TANGENT', 14, 'VEC4'),
  ('JOINTS_0', 18, 'VEC4'),
  ('WEIGHTS_0', 22, 'VEC4'),
];

/// Adds primitive [p]'s vertices [v] to [pools] through GLB chunks of their
/// own: one interleaved view of the floats with an accessor per stream, and
/// the 32-bit indices.
CookedBatch _addFscene(
  GeometryPools pools,
  FsceneVertices whole,
  Map<String, Object?> p,
) {
  final v = _readRange(whole);
  final floats = v.skinned ? 26 : 18;
  final vertexBytes = v.vertices.buffer.asUint8List(
    v.vertices.offsetInBytes,
    v.vertices.lengthInBytes,
  );
  final indexBytes = v.indices.buffer.asUint8List(
    v.indices.offsetInBytes,
    v.indices.lengthInBytes,
  );
  final bin = Uint8List(vertexBytes.length + indexBytes.length)
    ..setAll(0, vertexBytes)
    ..setAll(vertexBytes.length, indexBytes);
  final streams = _fsceneStreams.take(v.skinned ? 8 : 6).toList();
  final json = <String, Object?>{
    'bufferViews': [
      {'buffer': 0, 'byteLength': vertexBytes.length, 'byteStride': floats * 4},
      {
        'buffer': 0,
        'byteOffset': vertexBytes.length,
        'byteLength': indexBytes.length,
      },
    ],
    'accessors': [
      for (final (_, offset, type) in streams)
        {
          'bufferView': 0,
          'byteOffset': offset * 4,
          'componentType': 5126,
          'count': v.vertexCount,
          'type': type,
        },
      {
        'bufferView': 1,
        'componentType': 5125,
        'count': v.indices.length,
        'type': 'SCALAR',
      },
    ],
  };
  final (:pool, :baseVertex) = pools.addVertices(json, bin, {
    for (var i = 0; i < streams.length; i++) streams[i].$1: i,
  });
  final (:firstIndex, :indexCount) = pools.addIndices(
    pool,
    json,
    bin,
    streams.length,
  );
  return CookedBatch(
    pool: pool,
    firstIndex: firstIndex,
    indexCount: indexCount,
    baseVertex: baseVertex,
    material: (p['material'] as int?) ?? -1,
    startIndex: 0,
    // No sphere: S1's builder culls its draws, and the culling stage reads
    // S2's object row to place a sphere, which S1's rows are not.
    sphere: const [0, 0, 0, -1],
  );
}

/// The vertices of [v] from its least to its greatest index, with the
/// indices from the first of them. Each primitive of a GLB has every vertex
/// of its mesh and reads a range of them. A skinned primitive keeps them all,
/// since the frame's skinning writes each of its vertices (skin_once.dart)
/// and its draws read that output at the index.
FsceneVertices _readRange(FsceneVertices v) {
  if (v.skinned || v.indices.isEmpty) return v;
  var lo = v.indices[0], hi = lo;
  for (final i in v.indices) {
    if (i < lo) lo = i;
    if (i > hi) hi = i;
  }
  if (lo == 0 && hi == v.vertexCount - 1) return v;
  const floats = 18;
  return (
    vertices: Float32List.sublistView(
      v.vertices,
      lo * floats,
      (hi + 1) * floats,
    ),
    vertexCount: hi + 1 - lo,
    indices: Uint32List.fromList([for (final i in v.indices) i - lo]),
    indices32Bit: v.indices32Bit,
    skinned: false,
  );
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
