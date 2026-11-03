// sinhf and coshf (double, through sinh(i)/cosh(i) tables or a split
// exponential) and tanhf (float) as the UCRT computes them; no FMA paths.
part of '../../ucrt.dart';

const _hyperBig = 36.12359947967774;
const _hyperOverflow = 89.41598629223294;

// exp(x) as m, z1 and z2 with exp(x) = 2^m (z1 + z2): x = (32m + j) ln2/32
// + r, 2^(j/32) from the tables and a polynomial in r.
(int, double, double) _splitExp(double x) {
  const thirtyTwoByLn2 = 46.16624130844683;
  const lead = 0.021660849335603416, trail = 5.689487495325456e-11;
  var t = x * thirtyTwoByLn2;
  t = t > 0 ? t + 0.5 : t - 0.5;
  final n = _cvttsd2si32(t);
  final j = n & 0x1F;
  final f1 = _exp2Lead[j], f2 = _exp2Trail[j];
  final m = (n - j) ~/ 32;
  final r1 = (x - n * lead) * 1.0;
  final r2 = (-n).toDouble() * trail * 1.0;
  final r = r2 + r1;
  var p = r * 0.001388894908637772 + 0.008333367984342196;
  p = p * r + 0.04166666666622608;
  p = p * r + 0.16666666666526087;
  p = (p * r + 0.5) * (r * r);
  final z2 = ((p + r2) + r1) * (f2 + f1) + f2;
  return (m, f1, z2);
}

// (sinh(f) - f)/f³ and cosh(f) - 1, the polynomials both functions share.
double _sinhPoly(double s) {
  var p = s * 7.746188980094184e-13 + 1.605767931219399e-10;
  p = p * s + 2.5052117699413348e-08;
  p = p * s + 2.7557319191363643e-06;
  p = p * s + 0.0001984126984132424;
  p = p * s + 0.008333333333333299;
  return p * s + 0.16666666666666666;
}

double _coshPoly(double s) {
  var p = s * 1.1639213881721737e-11 + 2.0874434983147137e-09;
  p = p * s + 2.755733507560166e-07;
  p = p * s + 2.4801587246062242e-05;
  p = p * s + 0.0013888888888981485;
  p = p * s + 0.04166666666666609;
  return (p * s + 0.5) * s;
}

/// `sinhf`.
double sinhf(double xf) {
  var x = xf;
  final ux = f64Bits(x);
  final ax = ux & 0x7FFFFFFFFFFFFFFF;
  if (ax < 0x3F10000000000000) return xf;
  if (ax >= 0x7FF0000000000000) {
    return ax > 0x7FF0000000000000 ? _quiet(xf) : xf;
  }
  final neg = ax != ux;
  if (neg) x = _neg(x);
  if (x >= _hyperOverflow) {
    return neg ? double.negativeInfinity : double.infinity;
  }
  double r;
  if (x >= _hyperBig) {
    final (m, z1, z2) = _splitExp(x);
    r = (z1 + z2) * f64FromBits((m - 1 + 0x3FF) << 52);
  } else {
    final i = _cvttsd2si32(x);
    final f = x - i;
    final s = f * f;
    final sp = _sinhPoly(s) * (s * f) + f;
    r = sp * _coshInt[i] + (_coshPoly(s) + 1.0) * _sinhInt[i];
  }
  if (neg) r = _neg(r);
  return r32(r);
}

/// `coshf`.
double coshf(double xf) {
  var x = xf;
  final ux = f64Bits(x);
  final ax = ux & 0x7FFFFFFFFFFFFFFF;
  if (ax < 0x3F10000000000000) return 1.0;
  if (ax >= 0x7FF0000000000000) {
    return ax > 0x7FF0000000000000 ? _quiet(xf) : double.infinity;
  }
  if (ax != ux) x = _neg(x);
  if (x >= _hyperOverflow) return double.infinity;
  double r;
  if (x >= _hyperBig) {
    final (m, z1, z2) = _splitExp(x);
    r = (z1 + z2) * f64FromBits((m - 1 + 0x3FF) << 52);
  } else {
    final i = _cvttsd2si32(x);
    final f = x - i;
    final s = f * f;
    final sp = _sinhPoly(s) * (s * f) + f;
    r = sp * _sinhInt[i] + (_coshPoly(s) + 1.0) * _coshInt[i];
  }
  return r32(r);
}

/// `tanhf`: a rational approximation below 1, else 1 - 2/(e^2x + 1) with
/// e^2x from a float table; all in float.
double tanhf(double x) {
  final ux = f32Bits(x);
  final ax = ux & 0x7FFFFFFF;
  if (ax < 0x39000000) return x;
  if (ax > 0x7F800000) return _quiet(x);
  final sign = r32(1.0 - (ax != ux ? 1.0 : 0.0) * 2.0);
  final y = r32(sign * x);
  double t;
  if (y > 10.0) {
    t = 1.0;
  } else if (1.0 >= y) {
    final s = r32(y * y);
    final z3 = r32(s * y);
    double p, q;
    if (0.8999999761581421 > y) {
      p = r32(r32(r32(s * 4.8916310333879665e-05) - 0.0014628355856984854) * s);
      p = r32(p - 0.28192806243896484);
      q = r32(r32(s * 0.34270179271698) + 0.8457841873168945);
    } else {
      p = r32(r32(r32(s * 3.827534965239465e-05) - 0.0012325644493103027) * s);
      p = r32(p - 0.24069859087467194);
      q = r32(r32(s * 0.29252907633781433) + 0.7220973968505859);
    }
    t = r32(r32(r32(p * z3) / q) + y);
  } else {
    final y2 = r32(y * 2.0);
    var a = r32(y2 * 46.16624069213867);
    a = a > 0 ? r32(a + 0.5) : r32(a - 0.5);
    final n = _cvttss2si32(a);
    final j = n & 0x1F;
    final f1 = _exp2LeadF[j], f2 = _exp2TrailF[j];
    final m = (n - j) ~/ 32;
    final m1 = m ~/ 2, m2 = m - m1;
    final r1 = r32(y2 - r32(n.toDouble() * 0.02165985107421875));
    final r2 = r32(r32((-n).toDouble()) * 9.983182280848268e-07);
    final r = r32(r2 + r1);
    var e = r32(r32(r32(r * 0.1666666716337204) + 0.5) * r32(r * r));
    e = r32(r32(r32(e + r2) + r1) * r32(f2 + f1));
    e = r32(r32(e + f2) + f1);
    e = r32(
      r32(e * f32FromBits((m1 + 0x7F) << 23)) * f32FromBits((m2 + 0x7F) << 23),
    );
    t = r32(1.0 - r32(2.0 / r32(e + 1.0)));
  }
  return r32(t * sign);
}

/// `cvttss2si r32`.
int _cvttss2si32(double v) => _cvttsd2si32(v);
