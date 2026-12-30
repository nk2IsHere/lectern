// The pools of S1's cooked meshes: each primitive's vertices as
// fscene_vertices.dart packs them, in a pool with a batch over its indices. The
// converter cooks the episodes' sets with it, and the player those of the meshes
// that mods borrow (lent_meshes.dart).
import 'dart:typed_data';

import 'package:prismarine_assets/prismarine_assets.dart';
import 'package:prismarine_frame/prismarine_frame.dart';

import 'fscene_vertices.dart';

// alloc-cold: once per mesh that is cooked.
/// Adds the primitives of the mesh [mesh] of [glb], or of every mesh but the
/// shipped `<name> streams` copies without it, to [pools], and their batches to
/// [batches].
///
/// They are named as S1's builder names its primitives (look_glb.dart,
/// skin_once.dart): the GLB's [name], then `#k` over every primitive of the GLB
/// in mesh order; one batch each over its whole index list. Without a named mesh
/// every mesh of the GLB is cooked: some hold two of one name
/// (ui_action_arrowCurved's #2 and #3 are its second's), and a draw of a later
/// one would find no batch.
void addFsceneMeshes(
  GeometryPools pools,
  Map<String, List<CookedBatch>> batches,
  ({Map<String, Object?> json, Uint8List bin}) glb,
  String name, {
  String? mesh,
}) {
  final doc = GltfDocument(glb.json, [glb.bin]);
  var k = 0;
  for (final m in (glb.json['meshes'] as List?) ?? const []) {
    final ps = ((m as Map)['primitives']! as List).cast<Map<String, Object?>>();
    final own = m['name'] as String? ?? '';
    final take = mesh == null ? !own.endsWith(' streams') : own == mesh;
    for (final p in ps) {
      final at = k++;
      if (!take) continue;
      batches['$name#$at'] = [_addFscene(pools, fsceneVertices(doc, p), p)];
    }
  }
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
