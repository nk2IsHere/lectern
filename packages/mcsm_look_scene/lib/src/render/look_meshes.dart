// S1's meshes for the runner: each glTF primitive packed as the old look's
// import packed it, so the runner draws S1's vertices and indices byte for
// byte as that look uploaded them. The vertex is position, normal, two UV
// sets, colour and tangent (72 bytes), then joints and weights when skinned
// (104), in the .fscene frame: z negated and the winding swapped.
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:prismarine_assets/prismarine_assets.dart'
    show GltfDocument, readGlb;

const _unskinned = [
  ('position', 'f32x3', 0, 0),
  ('normal', 'f32x3', 0, 12),
  ('texCoord', 'f32x2', 0, 24),
  ('texCoord', 'f32x2', 1, 32),
  ('color', 'f32x4', 0, 40),
  ('tangent', 'f32x4', 0, 56),
];
const _skinned = [
  ..._unskinned,
  ('blendIndex', 'f32x4', 0, 72),
  ('blendWeight', 'f32x4', 0, 88),
];

/// [glb]'s primitives as streams, named `<stem>#<k>` in the glb's mesh then
/// primitive order (one batch each: its whole index list). A primitive with
/// 32-bit indices is left out (null): the streams hold 16-bit ones.
List<MeshStreams?> ttMeshStreams(String stem, Uint8List glb) {
  final read = readGlb(glb);
  final doc = GltfDocument(read.json, [read.bin]);
  final out = <MeshStreams?>[];
  for (final mesh in doc.list('meshes')) {
    for (final primitive in (mesh['primitives']! as List).cast<Map>()) {
      final p = _pack(doc, primitive.cast<String, Object?>());
      if (p.indices32Bit) {
        out.add(null);
        continue;
      }
      final stride = p.skinned ? 104 : 72;
      final payload = Uint8List(p.vertexBytes.length + p.indexBytes.length)
        ..setAll(0, p.vertexBytes)
        ..setAll(p.vertexBytes.length, p.indexBytes);
      out.add(
        MeshStreams.packed({
          'name': '$stem#${out.length}',
          'vertexCount': p.vertexCount,
          'attributes': [
            for (final (semantic, format, set, offset)
                in p.skinned ? _skinned : _unskinned)
              {
                'semantic': semantic,
                'format': format,
                'set': set,
                'buffer': 0,
                'offset': offset,
              },
          ],
          'vertexBuffers': [
            {'offset': 0, 'size': p.vertexBytes.length, 'stride': stride},
          ],
          'indexBuffers': [
            {'offset': p.vertexBytes.length, 'count': p.indexCount},
          ],
          'batches': [
            {
              'shadow': false,
              'startIndex': 0,
              'numIndices': p.indexCount,
              'minVert': 0,
              'maxVert': p.vertexCount - 1,
              'material': 0,
            },
          ],
          'materials': const [],
          'bones': const [],
          'flags': 0,
        }, payload),
      );
    }
  }
  return out;
}

typedef _Packed = ({
  Uint8List vertexBytes,
  int vertexCount,
  Uint8List indexBytes,
  int indexCount,
  bool indices32Bit,
  bool skinned,
});

/// [primitive] of [doc] as the old look uploaded it ([fsceneVertices]): the
/// vertices' bytes, and the indices narrowed to 16 bits where they fit.
_Packed _pack(GltfDocument doc, Map<String, Object?> primitive) {
  final v = fsceneVertices(doc, primitive);
  final outIndices = v.indices;
  final Uint8List indexBytes;
  if (v.indices32Bit) {
    indexBytes = outIndices.buffer.asUint8List(
      outIndices.offsetInBytes,
      outIndices.lengthInBytes,
    );
  } else {
    final narrow = Uint16List(outIndices.length);
    for (var i = 0; i < outIndices.length; i++) {
      narrow[i] = outIndices[i];
    }
    indexBytes = narrow.buffer.asUint8List();
  }
  return (
    vertexBytes: v.vertices.buffer.asUint8List(),
    vertexCount: v.vertexCount,
    indexBytes: indexBytes,
    indexCount: outIndices.length,
    indices32Bit: v.indices32Bit,
    skinned: v.skinned,
  );
}
