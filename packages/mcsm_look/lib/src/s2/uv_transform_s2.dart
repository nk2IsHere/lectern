import 'dart:typed_data';

import 'package:mcsm_math/ucrt.dart' as ucrt;

/// The thirteen properties of a material UV transform, in the exe's order:
/// each key is the transform's prefix, a space and one of these names.
/// [formats/s2/materials.md]
const s2UvTransformParts = [
  'Move U',
  'Move V',
  'Scale U',
  'Scale V',
  'Scale Origin U',
  'Scale Origin V',
  'Shear U',
  'Shear V',
  'Shear Origin U',
  'Shear Origin V',
  'Rotate Origin U',
  'Rotate Origin V',
  'Rotate',
];

/// A material UV transform from its thirteen parts (in
/// [s2UvTransformParts] order), as the six scalars the exe writes: the 2×2
/// linear part row by row, then the translation. It composes, in row-vector
/// order, the scale about its origin, the shear about its origin, the
/// rotation (degrees) about its origin and the move, each step a float32
/// 4×4 product in the exe's operand order. [formats/s2/materials.md]
Float32List s2UvTransform(Float32List p) {
  double r(double x) => ucrt.r32(x);
  final scale = _identity()
    ..[0] = p[2]
    ..[5] = p[3];
  final toScale = _translate(p[4], p[5]);
  final fromScale = _translate(-p[4], -p[5]);
  final half = r(r(p[12] * _degToRad) * 0.5);
  final s = ucrt.sinf(half);
  final q = Float32List.fromList([
    r(s * 0),
    r(s * 0),
    r(s * 1),
    ucrt.cosf(half),
  ]);
  _normalize(q);
  final rotate = _fromQuaternion(q);
  final toRotate = _translate(p[10], p[11]);
  final fromRotate = _translate(-p[10], -p[11]);
  final shear = _identity()
    ..[4] = p[6]
    ..[1] = p[7]
    ..[12] = -r(p[6] * p[9])
    ..[13] = -r(p[7] * p[8]);
  var m = _mul(fromScale, scale);
  m = _mul(m, toScale);
  m = _mul(m, shear);
  m = _mul(m, fromRotate);
  m = _mul(m, rotate);
  m = _mul(m, toRotate);
  m[12] = r(m[12] + p[0]);
  m[13] = r(m[13] + p[1]);
  m = _mul(m, _identity());
  return Float32List.fromList([m[0], m[1], m[4], m[5], m[12], m[13]]);
}

final _degToRad = ucrt.f32FromBits(0x3c8efa35);

Float32List _identity() => Float32List(16)
  ..[0] = 1
  ..[5] = 1
  ..[10] = 1
  ..[15] = 1;

Float32List _translate(double x, double y) => _identity()
  ..[12] = x
  ..[13] = y;

/// a × b, row-major, each sum taken left to right in float32.
/// [formats/s2/frame.md]
Float32List _mul(Float32List a, Float32List b) {
  final o = Float32List(16);
  for (var i = 0; i < 4; i++) {
    for (var j = 0; j < 4; j++) {
      var s = ucrt.r32(a[i * 4] * b[j]);
      for (var k = 1; k < 4; k++) {
        s = ucrt.r32(s + ucrt.r32(a[i * 4 + k] * b[k * 4 + j]));
      }
      o[i * 4 + j] = s;
    }
  }
  return o;
}

/// [formats/s2/materials.md]
void _normalize(Float32List q) {
  double r(double x) => ucrt.r32(x);
  final n = r(
    r(r(r(q[0] * q[0]) + r(q[1] * q[1])) + r(q[2] * q[2])) + r(q[3] * q[3]),
  );
  final ok = r(n - _tiny) >= 0;
  final inv = ok ? r(1 / ucrt.sqrtf(n)) : 0.0;
  q[0] = r(q[0] * inv);
  q[1] = r(q[1] * inv);
  q[2] = r(q[2] * inv);
  q[3] = ok ? r(q[3] * inv) : 1.0;
}

final _tiny = ucrt.f32FromBits(0x1e3ce508);

/// [formats/s2/materials.md]
Float32List _fromQuaternion(Float32List q) {
  double r(double x) => ucrt.r32(x);
  final x = q[0], y = q[1], z = q[2], w = q[3];
  final x2 = r(x * 2), y2 = r(y * 2), z2 = r(z * 2);
  final wy = r(w * y2), xy = r(x * y2), yy = r(y * y2), wx = r(w * x2);
  final xx = r(x * x2), zz = r(z * z2), xz = r(x * z2), wz = r(w * z2);
  final yz = r(y * z2);
  return Float32List(16)
    ..[0] = r(r(1 - yy) - zz)
    ..[1] = r(xy + wz)
    ..[2] = r(xz - wy)
    ..[4] = r(xy - wz)
    ..[5] = r(r(1 - xx) - zz)
    ..[6] = r(yz + wx)
    ..[8] = r(xz + wy)
    ..[9] = r(yz - wx)
    ..[10] = r(r(1 - xx) - yy)
    ..[15] = 1;
}
