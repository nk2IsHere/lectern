import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_math/libm.dart' as libm;
import 'package:vector_math/vector_math.dart';

/// One probe sample: the weighted SH (9 × rgb, shader order), the cell the
/// walk ended in, its weights and whether it is an outer (hull) cell.
class ProbeSample {
  ProbeSample(this.sh, this.cell, this.weights, this.outer, this.steps);
  final List<Vector3> sh;
  final int cell, steps;
  final List<double> weights;
  final bool outer;
}

/// A scene's LightEnv probes (the slice's `probes/<stem>.{json,bin}`), sampled
/// as GameApp.exe's LightProbeData sampler 0x6cc200 does. A line-by-line port
/// of research/2026-10-10/sp3e/probe/probe.py (`tet_weights`, `sample`);
/// inner cells in float32 as the exe, outer cells in doubles like the
/// reference.
///
/// The walk has no guard against bad cells [EXE 0x6cc844..0x6cc8aa]: it
/// stops when all four weights are ≥ 0, when the step would go back to the
/// cell just left, or after T steps (then in the next cell with the last
/// evaluated cell's weights). Weights are never clamped or renormalised;
/// negative ones add nothing (0x6ccaca). Outside the probe hull, a walk can
/// end in a sliver cell with weights of 1e5 and more: the sample is that big
/// in the exe too.
class ProbeSet {
  ProbeSet.fromBytes(Uint8List blob, this.tetrahedra, this.probes)
    : _b = ByteData.sublistView(blob) {
    if (blob.length != 72 * tetrahedra + 80 * probes) {
      throw FormatException(
        'probe blob is ${blob.length} bytes, not 72·$tetrahedra + 80·$probes',
      );
    }
  }

  /// `probes/<stem>.json` + `.bin` for the scene's `LightEnv Probe Data`
  /// file [probeFile] (e.g. `adv_forestTreehouse.probe`); null when the slice
  /// has none.
  static ProbeSet? load(String slice, String probeFile) {
    final stem = probeFile.toLowerCase().endsWith('.probe')
        ? probeFile.substring(0, probeFile.length - 6)
        : probeFile;
    final h = File('$slice/probes/$stem.json');
    if (!h.existsSync()) return null;
    final j = jsonDecode(h.readAsStringSync()) as Map<String, Object?>;
    final blob = File('$slice/${j['blob']}').readAsBytesSync();
    return ProbeSet.fromBytes(blob, j['tetrahedra'] as int, j['probes'] as int);
  }

  final int tetrahedra, probes;
  final ByteData _b;

  /// [x] rounded to float32 (one SSE scalar op's result).
  static final _f32 = Float32List(1);
  static double _f(double x) => (_f32..[0] = x)[0];

  /// 32/32767 as the exe's float constant (0xc4c358).
  static final double shScale = ByteData.sublistView(
    Uint8List.fromList([0x00, 0x01, 0x80, 0x3a]),
  ).getFloat32(0, Endian.little);

  static const _lum = [
    0.30000001192092896,
    0.5899999737739563,
    0.10999999940395355,
  ];
  static const _fltMax = 3.4028234663852886e+38;

  double _m(int t, int k) => _b.getFloat32(72 * t + 4 * k, Endian.little);
  int _nb(int t, int j) => _b.getInt32(72 * t + 48 + 4 * j, Endian.little);
  int _pt(int t, int j) => _b.getUint16(72 * t + 64 + 2 * j, Endian.little);
  int get _posBase => 72 * tetrahedra;
  int get _rayBase => 72 * tetrahedra + 12 * probes;
  int get _shBase => 72 * tetrahedra + 24 * probes;

  // Doubles: vector_math's Vector3 is float32, the reference is double.
  List<double> _pos(int i) => _d3(_posBase, i);
  List<double> _ray(int i) => _d3(_rayBase, i);
  List<double> _d3(int base, int i) {
    final o = base + 12 * i;
    return [
      _b.getFloat32(o, Endian.little),
      _b.getFloat32(o + 4, Endian.little),
      _b.getFloat32(o + 8, Endian.little),
    ];
  }

  /// probe.py `tet_weights`: (w0..w3, t) of [p] in cell [ti].
  (List<double>, double?) _weights(int ti, List<double> p) {
    final pt3 = _pt(ti, 3);
    if (pt3 < 0xfffe) {
      // Inner cell, in float32 as the exe's SSE code (0x6cc792..0x6cc82c):
      // d = p − v3, w_r = (M[r][1]·dy + M[r][0]·dx) + M[r][2]·dz,
      // w3 = ((1 − w0) − w1) − w2. A sliver cell's near-singular M makes
      // the rounding decide the walk's steps, so the order matters.
      final v3 = _pos(pt3);
      final dx = _f(_f(p[0]) - v3[0]);
      final dy = _f(_f(p[1]) - v3[1]);
      final dz = _f(_f(p[2]) - v3[2]);
      double row(int r) => _f(
        _f(_f(_m(ti, 4 * r + 1) * dy) + _f(_m(ti, 4 * r) * dx)) +
            _f(_m(ti, 4 * r + 2) * dz),
      );
      final w0 = row(0), w1 = row(1), w2 = row(2);
      return ([w0, w1, w2, _f(_f(_f(1.0 - w0) - w1) - w2)], null);
    }
    final v0 = _pos(_pt(ti, 0)), v1 = _pos(_pt(ti, 1)), v2 = _pos(_pt(ti, 2));
    final n = _cross(_sub(v0, v1), _sub(v1, v2));
    if (0.0 > _dot(_sub(p, v0), n)) return ([0.0, 0.0, 0.0, -1.0], null);
    double row(int r) =>
        _m(ti, 4 * r) * p[0] +
        _m(ti, 4 * r + 1) * p[1] +
        _m(ti, 4 * r + 2) * p[2] +
        _m(ti, 4 * r + 3);
    final c0 = row(0), c1 = row(1), c2 = row(2);
    double t;
    if (pt3 == 0xfffe) {
      final (r1, r2) = _quadratic(c0, c1, c2);
      t = r1 >= 0.0 ? r1 : _fltMax;
      if (r2 >= 0.0 && t - r2 >= 0.0) t = r2;
    } else {
      final (nr, r) = _cubic(c2, c1, c0, 1.0);
      t = r[0] >= 0.0 ? r[0] : _fltMax;
      if (r[1] >= 0.0 && nr > 1 && t - r[1] >= 0.0) t = r[1];
      if (r[2] >= 0.0 && nr > 2 && t - r[2] >= 0.0) t = r[2];
    }
    List<double> q(List<double> v, int j) {
      final ray = _ray(_pt(ti, j));
      return [v[0] + ray[0] * t, v[1] + ray[1] * t, v[2] + ray[2] * t];
    }

    final q0 = q(v0, 0), q1 = q(v1, 1), q2 = q(v2, 2);
    final e1 = _sub(q1, q0), e2 = _sub(q2, q0), w = _sub(p, q0);
    final d11 = _dot(e1, e1), d12 = _dot(e2, e1), d22 = _dot(e2, e2);
    final dw1 = _dot(w, e1), dw2 = _dot(w, e2);
    final inv = _fdiv(1.0, d22 * d11 - d12 * d12);
    final b1 = (dw1 * d22 - dw2 * d12) * inv;
    final b2 = (dw2 * d11 - dw1 * d12) * inv;
    return ([1.0 - b1 - b2, b1, b2, 0.0], t);
  }

  /// probe.py `sample`: the tetrahedral walk from [start] and the weighted SH.
  ProbeSample sample(Vector3 point, {int start = 0}) {
    final p = [point.x, point.y, point.z];
    var cur = (start >= 0 && start < tetrahedra) ? start : 0;
    var prev = cur, it = 0;
    var w = [0.0, 0.0, 0.0, 0.0];
    while (it < tetrahedra) {
      (w, _) = _weights(cur, p);
      if (w[0] >= 0 && w[1] >= 0 && w[2] >= 0 && w[3] >= 0) break;
      final int next;
      if (w[1] > w[0] && w[2] > w[0] && w[3] > w[0]) {
        next = _nb(cur, 0);
      } else if (w[2] > w[1] && w[3] > w[1]) {
        next = _nb(cur, 1);
      } else if (w[3] > w[2]) {
        next = _nb(cur, 2);
      } else {
        next = _nb(cur, 3);
      }
      if (next == prev) break;
      prev = cur;
      cur = next;
      it++;
    }
    final outer = _pt(cur, 3) >= 0xfffe;
    final nv = outer ? 3 : 4;
    final sh = [for (var k = 0; k < 9; k++) Vector3.zero()];
    final acc = List<double>.filled(27, 0);
    for (var i = 0; i < nv; i++) {
      // comiss/jae: a negative or NaN weight adds nothing.
      final wi = (w[i] >= 0.0 ? w[i] : 0.0) * shScale;
      final o = _shBase + 56 * _pt(cur, i);
      for (var k = 0; k < 27; k++) {
        acc[k] += _b.getInt16(o + 2 * k, Endian.little) * wi;
      }
    }
    for (var k = 0; k < 9; k++) {
      sh[k].setValues(acc[k], acc[9 + k], acc[18 + k]);
    }
    return ProbeSample(sh, cur, w, outer, it);
  }

  static double get lumR => _lum[0];
  static double get lumG => _lum[1];
  static double get lumB => _lum[2];
}

/// The LightEnv part of the BufferLights fill (0x98207b..0x982986): for each
/// coefficient `L = 0.30 r + 0.59 g + 0.11 b`, `C = (L + sat·(s − L))·tint·I`
/// with `I = intensity × agentIntensity`. No basis constants: slot k → c(5+k).
List<Vector3> lightEnvConstants(
  List<Vector3> sh, {
  required double intensity,
  required double saturation,
  required Vector3 tint,
  double agentIntensity = 1,
}) {
  final i = intensity * agentIntensity;
  return [
    for (final s in sh)
      () {
        final l =
            s.x * ProbeSet.lumR + s.y * ProbeSet.lumG + s.z * ProbeSet.lumB;
        return Vector3(
          ((s.x - l) * saturation + l) * tint.x * i,
          ((s.y - l) * saturation + l) * tint.y * i,
          ((s.z - l) * saturation + l) * tint.z * i,
        );
      }(),
  ];
}

List<double> _sub(List<double> a, List<double> b) => [
  a[0] - b[0],
  a[1] - b[1],
  a[2] - b[2],
];
double _dot(List<double> a, List<double> b) =>
    a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
List<double> _cross(List<double> a, List<double> b) => [
  a[1] * b[2] - a[2] * b[1],
  a[2] * b[0] - a[0] * b[2],
  a[0] * b[1] - a[1] * b[0],
];

/// IEEE division as SSE divss does it (no exception on /0).
double _fdiv(double a, double b) {
  if (b != 0.0) return a / b;
  if (a.isNaN || a == 0.0) return double.nan;
  return (a.isNegative ? -1.0 : 1.0) *
      (b.isNegative ? -1.0 : 1.0) *
      double.infinity;
}

/// 0x984eb0: (r1, r2); the caller pre-zeroes them and ignores the flag.
(double, double) _quadratic(double a, double b, double c) {
  final disc = b * b - a * 4.0 * c;
  if (!(disc > 0.0)) return (0.0, 0.0);
  final sgn = b == 0.0 ? 0.0 : (b > 0.0 ? 1.0 : -1.0);
  final q = (math.sqrt(disc) * sgn + b) * -0.5;
  return (_fdiv(q, a), _fdiv(c, q));
}

/// MSVC pow(x, 0.3333333432674408): a negative base gives NaN.
double _pow13(double x) =>
    x >= 0.0 ? libm.dpow(x, 0.3333333432674408) : double.nan;

/// 0x984f80(d, c, b, a): the roots of a t³ + b t² + c t + d.
(int, List<double>) _cubic(double d, double c, double b, double a) {
  final inv = _fdiv(1.0, a);
  final aa = b * inv, bb = c * inv, cc = d * inv;
  final q = (bb - aa * aa * (1.0 / 3.0)) * (1.0 / 3.0);
  final r = (aa * (2.0 / 27.0) * (aa * aa) - bb * (aa / 3.0) + cc) * 0.5;
  final disc = q * q * q + r * r;
  final roots = [0.0, 0.0, 0.0];
  int n;
  if (disc.abs() < 1e-6) {
    if (r.abs() < 1e-6) {
      roots[0] = 0.0;
      n = 1;
    } else {
      final u = _pow13(-r);
      roots[0] = u * 2.0;
      roots[1] = -u;
      n = 2;
    }
  } else if (disc < 0.0) {
    final s = math.sqrt(-(q * q * q));
    final x = _fdiv(-1.0, s) * r;
    final th =
        (x >= -1.0 && x <= 1.0 ? libm.acos(x) : double.nan) * (1.0 / 3.0);
    final m = math.sqrt(-q) * 2.0;
    roots[0] = libm.cos(th) * m;
    roots[1] = libm.cos(th + 1.0471975803375244) * -m;
    roots[2] = libm.cos(th - 1.0471975803375244) * -m;
    n = 3;
  } else {
    final u = _pow13(math.sqrt(disc) + r.abs());
    roots[0] = r > 0.0 ? _fdiv(q, u) - u : u - _fdiv(q, u);
    n = 1;
  }
  final sh = aa / 3.0;
  for (var k = 0; k < n; k++) {
    roots[k] -= sh;
  }
  return (n, roots);
}
