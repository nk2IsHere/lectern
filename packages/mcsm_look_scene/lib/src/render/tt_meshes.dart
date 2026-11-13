// S1's meshes for the runner (the renderer merge's M2): each glTF primitive
// packed as the look's import packs it (flutter_scene's fscene emitter:
// packGltfPrimitive in its native frame), so the runner draws S1's vertices
// and indices byte for byte as the old path uploads them.
import 'dart:typed_data';

// ignore: implementation_imports
import 'package:flutter_scene/src/importer/gltf.dart';
import 'package:mcsm_look/mcsm_look.dart';

/// The engine's interleaved vertex: position, normal, two UV sets, colour
/// and tangent (72 bytes), then joints and weights when skinned (104).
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
  final container = parseGlb(glb);
  final parsed = decodeMeshoptBufferViews(
    parseGltfJson(container.json),
    container.binaryChunk,
  );
  final doc = parsed.doc;
  final out = <MeshStreams?>[];
  for (final mesh in doc.meshes) {
    for (final primitive in mesh.primitives) {
      final p = packGltfPrimitive(
        primitive: primitive,
        accessors: doc.accessors,
        bufferViews: doc.bufferViews,
        bufferData: parsed.bufferData,
        coordinatePolicy: GltfCoordinatePolicy.bakeNative,
      );
      if (p.indices32Bit) {
        out.add(null);
        continue;
      }
      final stride = p.isSkinned ? 104 : 72;
      final payload = Uint8List(p.vertexBytes.length + p.indexBytes.length)
        ..setAll(0, p.vertexBytes)
        ..setAll(p.vertexBytes.length, p.indexBytes);
      out.add(
        MeshStreams.packed({
          'name': '$stem#${out.length}',
          'vertexCount': p.vertexCount,
          'attributes': [
            for (final (semantic, format, set, offset)
                in p.isSkinned ? _skinned : _unskinned)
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
