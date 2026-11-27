// A glTF primitive's vertices as S1's old look imported them: position,
// normal, two UV sets, colour and tangent, then joints and weights when
// skinned, in the .fscene frame (z negated, the winding swapped). The runner
// packs them for its draws (mcsm_look_scene's look_meshes.dart) and the cook
// puts them into pools (tools/mcsm's cook_geometry.dart), so both read the
// same floats.
import 'dart:math' show sqrt;
import 'dart:typed_data';

import 'package:prismarine_assets/prismarine_assets.dart' show GltfDocument;

/// A primitive's vertices: [vertices] holds [vertexCount] vertices of 18
/// floats, 26 when [skinned] (position 3, normal 3, UV0 2, UV1 2, colour 4,
/// tangent 4, then joints 4 and weights 4); [indices32Bit] when the indices
/// need 32 bits.
typedef FsceneVertices = ({
  Float32List vertices,
  int vertexCount,
  Uint32List indices,
  bool indices32Bit,
  bool skinned,
});

/// [primitive] of [doc] in the .fscene frame. A primitive without normals
/// gets the normal of each triangle on vertices of its own. A missing colour
/// is opaque white, a missing UV set or tangent zero.
FsceneVertices fsceneVertices(
  GltfDocument doc,
  Map<String, Object?> primitive,
) {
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
  return (
    vertices: out,
    vertexCount: count,
    indices: outIndices,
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
