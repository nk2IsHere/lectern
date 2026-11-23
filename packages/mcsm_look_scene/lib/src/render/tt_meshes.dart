// S1's meshes for the runner: each glTF primitive packed as the old look's
// import packed it, so the runner draws S1's vertices and indices byte for
// byte as that look uploaded them. The vertex is position, normal, two UV
// sets, colour and tangent (72 bytes), then joints and weights when skinned
// (104), in the .fscene frame: z negated and the winding swapped.
import 'dart:math' show sqrt;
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

/// [primitive] of [doc] packed. A primitive without normals gets the
/// normal of each triangle on vertices of its own. A missing colour is
/// opaque white, a missing UV set or tangent zero.
_Packed _pack(GltfDocument doc, Map<String, Object?> primitive) {
  final attributes = (primitive['attributes']! as Map).cast<String, int>();
  final positions = doc.floats(
    attributes['POSITION'] ??
        (throw const FormatException('a primitive has no POSITION')),
  );
  final vertexCount = positions.length ~/ 3;
  final Uint32List indexList;
  final bool indices32Bit;
  if (primitive['indices'] case final int i) {
    indexList = doc.uints(i);
    indices32Bit = doc.accessor(i)['componentType'] == 5125;
  } else {
    indexList = Uint32List(vertexCount);
    for (var i = 0; i < vertexCount; i++) {
      indexList[i] = i;
    }
    indices32Bit = false;
  }
  Float32List optional(String name, int components) =>
      switch (attributes[name]) {
        final int i => doc.floats(i),
        null => Float32List(vertexCount * components),
      };
  final uv0 = optional('TEXCOORD_0', 2);
  final uv1 = optional('TEXCOORD_1', 2);
  final colors = _colors(doc, attributes['COLOR_0'], vertexCount);
  final tangents = optional('TANGENT', 4);
  final skinned =
      attributes.containsKey('JOINTS_0') && attributes.containsKey('WEIGHTS_0');
  final joints = skinned ? doc.floats(attributes['JOINTS_0']!) : null;
  final weights = skinned ? doc.floats(attributes['WEIGHTS_0']!) : null;

  final List<int> srcOf;
  final Float32List normals;
  final Uint32List outIndices;
  final bool out32;
  if (attributes['NORMAL'] case final int n) {
    normals = doc.floats(n);
    srcOf = List<int>.generate(vertexCount, (i) => i);
    outIndices = indexList;
    out32 = indices32Bit;
  } else {
    (srcOf, normals) = _flatNormals(positions, indexList);
    outIndices = Uint32List(srcOf.length);
    for (var k = 0; k < srcOf.length; k++) {
      outIndices[k] = k;
    }
    out32 = srcOf.length > 0x10000;
  }

  final count = srcOf.length;
  final stride = skinned ? 26 : 18;
  final out = Float32List(count * stride);
  for (var k = 0; k < count; k++) {
    final o = k * stride, s = srcOf[k];
    out[o] = positions[s * 3];
    out[o + 1] = positions[s * 3 + 1];
    out[o + 2] = positions[s * 3 + 2];
    out[o + 3] = normals[k * 3];
    out[o + 4] = normals[k * 3 + 1];
    out[o + 5] = normals[k * 3 + 2];
    out[o + 6] = uv0[s * 2];
    out[o + 7] = uv0[s * 2 + 1];
    out[o + 8] = uv1[s * 2];
    out[o + 9] = uv1[s * 2 + 1];
    for (var c = 0; c < 4; c++) {
      out[o + 10 + c] = colors[s * 4 + c];
      out[o + 14 + c] = tangents[s * 4 + c];
    }
    if (skinned) {
      for (var c = 0; c < 4; c++) {
        out[o + 18 + c] = joints![s * 4 + c];
        out[o + 22 + c] = weights![s * 4 + c];
      }
    }
  }
  // Into the .fscene frame: z of the position, the normal and the tangent
  // and the tangent's handedness negated, the winding swapped to stay
  // counter-clockwise.
  for (var o = 0; o < out.length; o += stride) {
    out[o + 2] = -out[o + 2];
    out[o + 5] = -out[o + 5];
    out[o + 16] = -out[o + 16];
    out[o + 17] = -out[o + 17];
  }
  for (var i = 0; i + 2 < outIndices.length; i += 3) {
    final t = outIndices[i + 1];
    outIndices[i + 1] = outIndices[i + 2];
    outIndices[i + 2] = t;
  }
  final Uint8List indexBytes;
  if (out32) {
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
    vertexBytes: out.buffer.asUint8List(),
    vertexCount: count,
    indexBytes: indexBytes,
    indexCount: outIndices.length,
    indices32Bit: out32,
    skinned: skinned,
  );
}

/// The colours of accessor [index], opaque white without one. Three
/// components get an alpha of 1.
Float32List _colors(GltfDocument doc, int? index, int vertexCount) {
  if (index == null) {
    return Float32List(vertexCount * 4)..fillRange(0, vertexCount * 4, 1);
  }
  final raw = doc.floats(index);
  if (doc.components(index) == 4) return raw;
  final out = Float32List(vertexCount * 4);
  for (var i = 0; i < vertexCount; i++) {
    out[i * 4] = raw[i * 3];
    out[i * 4 + 1] = raw[i * 3 + 1];
    out[i * 4 + 2] = raw[i * 3 + 2];
    out[i * 4 + 3] = 1;
  }
  return out;
}

/// Each triangle of [indices] on three vertices of its own with the
/// triangle's normal: the source vertex of each and the normals. A
/// triangle without area gets +Y.
(List<int>, Float32List) _flatNormals(Float32List p, Uint32List indices) {
  final triangles = indices.length ~/ 3;
  final srcOf = List<int>.filled(triangles * 3, 0);
  final normals = Float32List(triangles * 9);
  for (var t = 0; t < triangles; t++) {
    final i0 = indices[t * 3], i1 = indices[t * 3 + 1], i2 = indices[t * 3 + 2];
    final ax = p[i0 * 3], ay = p[i0 * 3 + 1], az = p[i0 * 3 + 2];
    final e1x = p[i1 * 3] - ax, e1y = p[i1 * 3 + 1] - ay;
    final e1z = p[i1 * 3 + 2] - az;
    final e2x = p[i2 * 3] - ax, e2y = p[i2 * 3 + 1] - ay;
    final e2z = p[i2 * 3 + 2] - az;
    var nx = e1y * e2z - e1z * e2y;
    var ny = e1z * e2x - e1x * e2z;
    var nz = e1x * e2y - e1y * e2x;
    final len = sqrt(nx * nx + ny * ny + nz * nz);
    if (len > 1e-12) {
      nx /= len;
      ny /= len;
      nz /= len;
    } else {
      nx = 0;
      ny = 1;
      nz = 0;
    }
    for (var c = 0; c < 3; c++) {
      final k = t * 3 + c;
      srcOf[k] = indices[t * 3 + c];
      normals[k * 3] = nx;
      normals[k * 3 + 1] = ny;
      normals[k * 3 + 2] = nz;
    }
  }
  return (srcOf, normals);
}
