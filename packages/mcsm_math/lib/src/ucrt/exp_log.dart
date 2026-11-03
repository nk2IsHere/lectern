// expf (double, a 2^(j/64) table) and logf and log10f (float, a 1/F
// table and fused float operations) on the CRT's FMA3 path.
part of '../../ucrt.dart';

/// `expf`.
double expf(double x) {
  final ux = f32Bits(x);
  if (ux & 0x7FFFFFFF >= 0x7F800000) {
    if (ux == 0x7F800000) return x;
    if (ux == 0xFF800000) return 0.0;
    return _quiet(x);
  }
  final t = x * 92.33248261689366; // 64/ln2
  if (t >= 8192.0) return double.infinity;
  if (t < -9600.0) return 0.0;
  final n = _cvtpd2dq(t);
  final r = fma(-n.toDouble(), 0.010830424696249145, x);
  final j = n & 0x3F;
  final m = (n - j) >> 6;
  final p = fma(r * r, fma(0.16666666666666666, r, 0.5), r);
  final v = fma(p, _exp2j64[j], _exp2j64[j]);
  return r32(v * f64FromBits((m + 0x3FF) << 52));
}

/// `cvtpd2dq`: to nearest, ties to even (the default rounding mode).
int _cvtpd2dq(double t) {
  final f = t.floorToDouble();
  final d = t - f;
  final n = f.toInt();
  if (d > 0.5) return n + 1;
  if (d < 0.5) return n;
  return n.isEven ? n : n + 1;
}

/// A float fused multiply-add (`vfmadd*ss`): a·b exact in double, the sum
/// rounded to odd, then once to float.
double _fmaf(double a, double b, double c) => r32(_addRoundOdd(a * b, c));

// logf and log10f: special values, then a series near 1, else x = 2^e·2f
// with F the nearest table point, u = (F - f)/F, ln(2F) from the tables
// and -ln(1 - u) as a short series.
double _logf(double x, {required bool ten}) {
  final ux = f32Bits(x);
  if (ux & 0x7F800000 == 0x7F800000) {
    if (ux == 0x7F800000) return x;
    if (ux == 0xFF800000) return crtNaN;
    return _quiet(x);
  }
  if (x <= 0) return x == 0 ? double.negativeInfinity : crtNaN;
  var e = (((ux >>> 23) - 127).toSigned(32)).toDouble();
  var mant = ux & 0x7FFFFF;
  final xm1 = r32(x - 1.0);
  var bitsForIndex = ux;
  if (e == -127.0) {
    // Subnormal: renormalised through 1.m - 1.
    final y = f32Bits(r32(f32FromBits(mant | 0x3F800000) - 1.0));
    e = ((y >>> 23) - 253).toDouble();
    mant = y & 0x7FFFFF;
    bitsForIndex = mant;
  }
  if (xm1.abs() < 0.0625) return ten ? _log10Near(xm1) : _logNear(xm1);
  final idxBits = (bitsForIndex & 0x7F0000) + ((bitsForIndex & 0x8000) << 1);
  final k = idxBits >>> 16;
  final f = f32FromBits(mant | 0x3F000000);
  final bigF = f32FromBits(idxBits | 0x3F000000);
  final u = r32(r32(bigF - f) * _logInv[k]);
  final q = _fmaf(_fmaf(0.3333333432674408, u, 0.5), r32(u * u), u);
  if (ten) {
    final q10 = r32(q * 0.4342944920063019);
    final t = _fmaf(0.0002487456367816776, e, -q10);
    final lead = _fmaf(0.30078125, e, _log10Lead[k]);
    return r32(lead + r32(t + _log10Tail[k]));
  }
  final t = _fmaf(3.194618329871446e-05, e, -q);
  final lead = _fmaf(0.693115234375, e, _logLead[k]);
  return r32(lead + r32(t + _logTail[k]));
}

// ln(1 + r) for |r| < 1/16: r - (r·u - (2u)³ (1/12 + (2u)²/80)) with
// u = r/(2 + r).
double _logNear(double r) {
  final u = r32(r / r32(2.0 + r));
  final ru = r32(r * u);
  final u2 = r32(u + u);
  final v = r32(u2 * u2);
  final v3 = r32(u2 * v);
  final c = _fmaf(_fmaf(v, 0.012500000186264515, 0.0833333358168602), v3, -ru);
  return r32(r + c);
}

// log10(1 + r) for |r| < 1/16: ln(1 + r) split as r_hi + (r_lo + c) and
// scaled by log10(e) in two parts.
double _log10Near(double r) {
  final u = r32(r / r32(2.0 + r));
  final ru = r32(r * u);
  final u2 = r32(u + u);
  final v = r32(u2 * u2);
  final v3 = r32(u2 * v);
  var c = _fmaf(_fmaf(v, 0.012500000186264515, 0.0833333358168602), v3, -ru);
  final hi = f32FromBits(f32Bits(r) & 0xFFFF0000);
  c = r32(c + r32(r - hi));
  const lead = 0.43359375, tail = 0.0007007318781688809;
  final a = r32(c * lead);
  var t = r32(hi * tail);
  t = _fmaf(c, tail, t);
  return r32(r32(t + a) + r32(hi * lead));
}

/// `logf`.
double logf(double x) => _logf(x, ten: false);

/// `log10f`.
double log10f(double x) => _logf(x, ten: true);
