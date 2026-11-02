import 'dart:math' as math;

import 'package:vector_math/vector_math.dart';

/// F·M·F with F = diag(1, 1, −1): a Telltale-frame transform as the
/// `.fscene`'s mirrored scene node holds it, and back (F is its own inverse).
Matrix4 mirrorTransform(Matrix4 m) {
  final f = Matrix4.diagonal3Values(1, 1, -1);
  return f * m * f;
}

/// A scene node's world transform as a Telltale-frame position and rotation,
/// the rotation as a quaternion in the exe's convention (q·v·q*;
/// formats/telltale/visual/frame.md "Rotations").
({Vector3 position, Quaternion rotation}) telltaleTransform(Matrix4 mirrored) {
  final tt = mirrorTransform(mirrored);
  final r = tt.getRotation();
  // Strip scale (columns to unit length).
  for (var c = 0; c < 3; c++) {
    final col = r.getColumn(c);
    final l = col.length;
    if (l > 1e-12) r.setColumn(c, col / l);
  }
  return (position: tt.getTranslation(), rotation: quaternionOf(r));
}

/// q with q·v·q* = R·v (Shepperd's method).
Quaternion quaternionOf(Matrix3 r) {
  double e(int row, int col) => r.entry(row, col);
  final tr = e(0, 0) + e(1, 1) + e(2, 2);
  double x, y, z, w;
  if (tr > 0) {
    final s = math.sqrt(tr + 1) * 2;
    w = 0.25 * s;
    x = (e(2, 1) - e(1, 2)) / s;
    y = (e(0, 2) - e(2, 0)) / s;
    z = (e(1, 0) - e(0, 1)) / s;
  } else if (e(0, 0) > e(1, 1) && e(0, 0) > e(2, 2)) {
    final s = math.sqrt(1 + e(0, 0) - e(1, 1) - e(2, 2)) * 2;
    w = (e(2, 1) - e(1, 2)) / s;
    x = 0.25 * s;
    y = (e(0, 1) + e(1, 0)) / s;
    z = (e(0, 2) + e(2, 0)) / s;
  } else if (e(1, 1) > e(2, 2)) {
    final s = math.sqrt(1 + e(1, 1) - e(0, 0) - e(2, 2)) * 2;
    w = (e(0, 2) - e(2, 0)) / s;
    x = (e(0, 1) + e(1, 0)) / s;
    y = 0.25 * s;
    z = (e(1, 2) + e(2, 1)) / s;
  } else {
    final s = math.sqrt(1 + e(2, 2) - e(0, 0) - e(1, 1)) * 2;
    w = (e(1, 0) - e(0, 1)) / s;
    x = (e(0, 2) + e(2, 0)) / s;
    y = (e(1, 2) + e(2, 1)) / s;
    z = 0.25 * s;
  }
  return Quaternion(x, y, z, w);
}

/// The matrix of an exe-convention quaternion (inverse of [quaternionOf]).
Matrix3 rotationOf(Quaternion q) {
  final x = q.x, y = q.y, z = q.z, w = q.w;
  return Matrix3(
    1 - 2 * (y * y + z * z),
    2 * (x * y + w * z),
    2 * (x * z - w * y),
    2 * (x * y - w * z),
    1 - 2 * (x * x + z * z),
    2 * (y * z + w * x),
    2 * (x * z + w * y),
    2 * (y * z - w * x),
    1 - 2 * (x * x + y * y),
  );
}

/// [v] rotated by [q] as GameApp.exe does it (formats/telltale/visual/
/// frame.md "Rotations"):
/// t = 2·q×v; v + w·t + q×t.
Vector3 exeRotate(Quaternion q, Vector3 v) {
  final tx = 2 * (q.y * v.z - q.z * v.y);
  final ty = 2 * (q.z * v.x - q.x * v.z);
  final tz = 2 * (q.x * v.y - q.y * v.x);
  return Vector3(
    v.x + q.w * tx + (q.y * tz - q.z * ty),
    v.y + q.w * ty + (q.z * tx - q.x * tz),
    v.z + q.w * tz + (q.x * ty - q.y * tx),
  );
}
