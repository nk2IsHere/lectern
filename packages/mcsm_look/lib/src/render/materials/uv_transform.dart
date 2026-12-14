import 'dart:typed_data';

import 'package:mcsm_math/ucrt.dart' as ucrt;

/// The thirteen properties of a material UV transform, in the exe's order:
/// each key is the transform's prefix, a space and one of these names.
/// [formats/s2/materials.md]
const uvTransformParts = [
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
/// [uvTransformParts] order), as the six scalars the exe writes: the 2×2
/// linear part row by row, then the translation. It composes, in row-vector
/// order, the scale about its origin, the shear about its origin, the
/// rotation (degrees) about its origin and the move, each step a float32
/// 4×4 product in the exe's operand order. [formats/s2/materials.md]
// alloc-cold: the transform as a new list, for a material's values made.
Float32List uvTransform(Float32List p) {
  final out = Float32List(6);
  uvTransformInto(p, out);
  return out;
}

/// Writes [uvTransform] of [p] into the first six floats of [out].
void uvTransformInto(Float32List p, Float32List out) {
  final scale = _identity(_scale)
    ..[0] = p[2]
    ..[5] = p[3];
  final toScale = _translate(_toScale, p[4], p[5]);
  final fromScale = _translate(_fromScale, -p[4], -p[5]);
  final half = ucrt.r32(ucrt.r32(p[12] * _degToRad) * 0.5);
  final s = ucrt.sinf(half);
  final q = _q
    ..[0] = ucrt.r32(s * 0)
    ..[1] = ucrt.r32(s * 0)
    ..[2] = ucrt.r32(s * 1)
    ..[3] = ucrt.cosf(half);
  _normalize(q);
  final rotate = _fromQuaternion(q);
  final toRotate = _translate(_toRotate, p[10], p[11]);
  final fromRotate = _translate(_fromRotate, -p[10], -p[11]);
  final shear = _identity(_shear)
    ..[4] = p[6]
    ..[1] = p[7]
    ..[12] = -ucrt.r32(p[6] * p[9])
    ..[13] = -ucrt.r32(p[7] * p[8]);
  // Two products in turn: a product never writes one of its operands.
  _mul(fromScale, scale, _m0);
  _mul(_m0, toScale, _m1);
  _mul(_m1, shear, _m0);
  _mul(_m0, fromRotate, _m1);
  _mul(_m1, rotate, _m0);
  _mul(_m0, toRotate, _m1);
  _m1[12] = ucrt.r32(_m1[12] + p[0]);
  _m1[13] = ucrt.r32(_m1[13] + p[1]);
  final m = _mul(_m1, _identity(_one), _m0);
  out
    ..[0] = m[0]
    ..[1] = m[1]
    ..[2] = m[4]
    ..[3] = m[5]
    ..[4] = m[12]
    ..[5] = m[13];
}

final _degToRad = ucrt.f32FromBits(0x3c8efa35);

// The steps' matrices, written in place by each transform.
final _scale = Float32List(16), _shear = Float32List(16);
final _toScale = Float32List(16), _fromScale = Float32List(16);
final _toRotate = Float32List(16), _fromRotate = Float32List(16);
final _rotate = Float32List(16), _one = Float32List(16), _q = Float32List(4);
final _m0 = Float32List(16), _m1 = Float32List(16);

Float32List _identity(Float32List m) => _zero(m)
  ..[0] = 1
  ..[5] = 1
  ..[10] = 1
  ..[15] = 1;

Float32List _zero(Float32List m) {
  for (var i = 0; i < 16; i++) {
    m[i] = 0;
  }
  return m;
}

Float32List _translate(Float32List m, double x, double y) => _identity(m)
  ..[12] = x
  ..[13] = y;

/// Writes a × b into [o], row-major, each sum taken left to right in
/// float32. [formats/s2/frame.md]
Float32List _mul(Float32List a, Float32List b, Float32List o) {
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
  return _zero(_rotate)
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
