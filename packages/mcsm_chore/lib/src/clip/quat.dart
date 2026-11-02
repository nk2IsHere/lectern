import 'dart:math' as math;

import 'package:mcsm_math/libm.dart' as libm;

/// Quaternion helpers on `[x, y, z, w]` lists, as GameApp.exe computes them
/// (research/2026-10-10/sp3/REPORT-transform-values.md §1–2).

double qdot(List<double> a, List<double> b) =>
    a[0] * b[0] + a[1] * b[1] + a[2] * b[2] + a[3] * b[3];

/// `Quaternion::Slerp` (0x675b10): shortest arc; near-parallel falls back to
/// lerp; not renormalised. t outside [0, 1] extrapolates.
List<double> qslerp(List<double> a, List<double> b, double t) {
  var c = qdot(a, b);
  var bb = b;
  if (c < 0) {
    bb = [for (final x in b) -x];
    c = -c;
  }
  double s0, s1;
  if (1 - c > 1e-6) {
    final w = libm.acos(c.clamp(-1.0, 1.0));
    final sw = libm.sin(w);
    s0 = libm.sin((1 - t) * w) / sw;
    s1 = libm.sin(t * w) / sw;
  } else {
    s0 = 1 - t;
    s1 = t;
  }
  return [for (var k = 0; k < 4; k++) s0 * a[k] + s1 * bb[k]];
}

List<double> qnormalize(List<double> q) {
  final n2 = qdot(q, q);
  if (n2 < 1e-20) return const [0, 0, 0, 1];
  final n = math.sqrt(n2);
  return [for (final x in q) x / n];
}

/// nlerp with the hemisphere sign of a·b (0x677420's blend).
List<double> qnlerp(List<double> a, List<double> b, double s) {
  final sg = qdot(a, b) >= 0 ? 1.0 : -1.0;
  return qnormalize([
    for (var k = 0; k < 4; k++) sg * a[k] + (b[k] - sg * a[k]) * s,
  ]);
}

/// Uniform Catmull-Rom on rotations (0x677420): a Barry–Goldman pyramid of
/// nlerps on knots −1, 0, 1, 2, then renormalised.
List<double> qcatmullRom(
  List<double> q0,
  List<double> q1,
  List<double> q2,
  List<double> q3,
  double u,
) {
  final a1 = qnlerp(q0, q1, u + 1);
  final a2 = qnlerp(q1, q2, u);
  final a3 = qnlerp(q2, q3, u - 1);
  return qnormalize(
    qnlerp(qnlerp(a1, a2, (u + 1) / 2), qnlerp(a2, a3, u / 2), u),
  );
}

/// v rotated by q (q·v·q⁻¹, 0x675a00).
List<double> qrotate(List<double> q, List<double> v) {
  final ux = q[0], uy = q[1], uz = q[2], w = q[3];
  final tx = 2 * (uy * v[2] - uz * v[1]);
  final ty = 2 * (uz * v[0] - ux * v[2]);
  final tz = 2 * (ux * v[1] - uy * v[0]);
  return [
    v[0] + w * tx + (uy * tz - uz * ty),
    v[1] + w * ty + (uz * tx - ux * tz),
    v[2] + w * tz + (ux * ty - uy * tx),
  ];
}
