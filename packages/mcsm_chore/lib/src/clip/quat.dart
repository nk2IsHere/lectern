import 'dart:math' as math;
import 'dart:typed_data';

import 'package:prismarine_math/libm.dart' as libm;

/// Quaternion helpers on `[x, y, z, w]` lists, as GameApp.exe computes them
/// (see formats/telltale/chore-values.md, "`KeyframedValue<Transform>`").

double qdot(List<double> a, List<double> b) =>
    a[0] * b[0] + a[1] * b[1] + a[2] * b[2] + a[3] * b[3];

/// `Quaternion::Slerp`: shortest arc; near-parallel falls back to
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

/// [qslerp] of [a] and [b] into [out] at [at], the same arithmetic.
void qslerpInto(
  List<double> a,
  List<double> b,
  double t,
  Float64List out,
  int at,
) {
  var c = qdot(a, b);
  final neg = c < 0;
  if (neg) c = -c;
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
  for (var k = 0; k < 4; k++) {
    out[at + k] = s0 * a[k] + s1 * (neg ? -b[k] : b[k]);
  }
}

/// [qcatmullRom] of q0 ([p] 0–3), [q1], [q2] and q3 ([p] 4–7) into [out]
/// (0–3), the same arithmetic on scratch storage (perf: nine lists a
/// value).
void qcatmullRomInto(
  Float64List p,
  List<double> q1,
  List<double> q2,
  double u,
  Float64List out,
) {
  final s = _catmull;
  for (var k = 0; k < 4; k++) {
    s[k] = p[k];
    s[4 + k] = q1[k];
    s[8 + k] = q2[k];
    s[12 + k] = p[4 + k];
  }
  _nlerpAt(s, 0, 4, u + 1, 16);
  _nlerpAt(s, 4, 8, u, 20);
  _nlerpAt(s, 8, 12, u - 1, 24);
  _nlerpAt(s, 16, 20, (u + 1) / 2, 28);
  _nlerpAt(s, 20, 24, u / 2, 32);
  _nlerpAt(s, 28, 32, u, 36);
  _normalizeAt(s[36], s[37], s[38], s[39], out, 0);
}

final _catmull = Float64List(40);

/// [qnlerp] of the quaternions of [s] at [a] and [b], written at [o].
void _nlerpAt(Float64List s, int a, int b, double t, int o) {
  final d =
      s[a] * s[b] +
      s[a + 1] * s[b + 1] +
      s[a + 2] * s[b + 2] +
      s[a + 3] * s[b + 3];
  final sg = d >= 0 ? 1.0 : -1.0;
  _normalizeAt(
    sg * s[a] + (s[b] - sg * s[a]) * t,
    sg * s[a + 1] + (s[b + 1] - sg * s[a + 1]) * t,
    sg * s[a + 2] + (s[b + 2] - sg * s[a + 2]) * t,
    sg * s[a + 3] + (s[b + 3] - sg * s[a + 3]) * t,
    s,
    o,
  );
}

/// [qnormalize] of (x, y, z, w) into [out] at [at].
void _normalizeAt(
  double x,
  double y,
  double z,
  double w,
  Float64List out,
  int at,
) {
  final n2 = x * x + y * y + z * z + w * w;
  if (n2 < 1e-20) {
    out
      ..[at] = 0
      ..[at + 1] = 0
      ..[at + 2] = 0
      ..[at + 3] = 1;
    return;
  }
  final n = math.sqrt(n2);
  out
    ..[at] = x / n
    ..[at + 1] = y / n
    ..[at + 2] = z / n
    ..[at + 3] = w / n;
}

List<double> qnormalize(List<double> q) {
  final n2 = qdot(q, q);
  if (n2 < 1e-20) return const [0, 0, 0, 1];
  final n = math.sqrt(n2);
  return [for (final x in q) x / n];
}

/// nlerp with the hemisphere sign of a·b (the Catmull-Rom's blend).
List<double> qnlerp(List<double> a, List<double> b, double s) {
  final sg = qdot(a, b) >= 0 ? 1.0 : -1.0;
  return qnormalize([
    for (var k = 0; k < 4; k++) sg * a[k] + (b[k] - sg * a[k]) * s,
  ]);
}

/// Uniform Catmull-Rom on rotations: a Barry–Goldman pyramid of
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

/// v rotated by q (q·v·q⁻¹).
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
