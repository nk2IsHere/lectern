// powf on the CRT's FMA3 path: ln|x| in double (a 1/F table, or a series
// near 1), times y, and the exponential of expf's table; the special cases
// as the CRT orders them.
part of '../../ucrt.dart';

/// `powf`.
double powf(double x, double y) {
  final uy = f32Bits(y), ux = f32Bits(x);
  final ay = uy & 0x7FFFFFFF, ax = ux & 0x7FFFFFFF;
  if (ay >= 0x7F800000) return _powYSpecial(x, y, ux, uy, ax, ay);
  if (ay <= 0x3F800000) {
    if (ay == 0) return ax > 0x7F800000 && ax < 0x7FC00000 ? _quiet(x) : 1.0;
    if (uy == 0x3F800000) return ax > 0x7F800000 ? _quiet(x) : x;
  }
  if (ax >= 0x7F800000) return _powXSpecial(x, y, ux, uy, ay);
  var sign = 0;
  if (ux.toSigned(32) < 0x3F880000) {
    if (ux.toSigned(32) <= 0) {
      if (ax == 0) return _powZero(ux, uy, ay);
      final odd = _oddInteger(y, ay);
      if (odd == null) return crtNaN;
      if (odd) sign = 0x80000000;
    }
    final r = x - 1.0;
    if (r.abs() < 0.0625) {
      return _powExpPlain(y * _lnNearOne(r), sign);
    }
  }
  return _powExp(y * _lnTable(x), sign);
}

// ln|x| from the table: |x| = 2^(e+1) f, F the nearest 0.5 + j/512, u =
// (F - f)/F.
double _lnTable(double x) {
  final bits = f64Bits(x);
  final mant = bits & 0xFFFFFFFFFFFFF;
  final j = (mant >>> 44) + ((mant >>> 43) & 1);
  final bigF = f64FromBits((j | 0x3FE00) << 44);
  final f = f64FromBits(mant | 0x3FE0000000000000);
  final e = (((bits >>> 52) & 0x7FF) - 1023).toDouble();
  final u = (bigF - f) * _powInv[j];
  final q = u * fma(fma(0.3333333333333333, u, 0.5), u, 1.0);
  return (e * 0.6931471805599453 + _powLn[j]) - q;
}

// ln(1 + r) for |r| < 1/16: 2 atanh(u) with u = r/(2 + r), as r - (r·u -
// series), the series' two halves in paired (unfused) operations.
double _lnNearOne(double r) {
  final u = r / (r + 2.0);
  final ru = u * r;
  final w = u + u;
  final v = w * w;
  final a = v * 0.012500000003771751 + 0.08333333333333179;
  final b = v * 0.0004348877777076146 + 0.0022321399879194482;
  final w3 = w * v;
  final w7 = (v * v) * w3;
  final s = w7 * b + w3 * a;
  return r + (s - ru);
}

// e^t as the core path computes it, with fused operations; [sign] the
// result's sign bit.
double _powExp(double t, int sign) {
  if (t > 88.72283935546875) return f32FromBits(0x7F800000 | sign);
  if (t <= -103.2789306640625) return f32FromBits(sign);
  final n = _cvtpd2dq(t * 92.33248261689366);
  final r = fma(-n.toDouble(), 0.010830424696249145, t);
  final p = r * fma(fma(0.16666666666666666, r, 0.5), r, 1.0);
  final j = n & 0x3F;
  final v = fma(p, _exp2j64[j], _exp2j64[j]);
  return _powFinish(v, n, sign);
}

// e^t as the path near x = 1 continues in the CRT's plain code.
double _powExpPlain(double t, int sign) {
  if (t > 88.72283935546875) return f32FromBits(0x7F800000 | sign);
  if (t <= -103.2789306640625) return f32FromBits(sign);
  final n = _cvtpd2dq(t * 92.33248261689366);
  final r = t - n * 0.010830424696249145;
  final p = r * r * (0.16666666666666666 * r + 0.5) + r;
  final j = n & 0x3F;
  final v = p * _exp2j64[j] + _exp2j64[j];
  return _powFinish(v, n, sign);
}

// v·2^(n >> 6) by adding to the exponent bits, then to float, sign or'ed.
double _powFinish(double v, int n, int sign) {
  final scaled = f64FromBits(f64Bits(v) + ((n >> 6) << 52));
  return f32FromBits(f32Bits(r32(scaled)) | sign);
}

// Whether y is an odd integer (null: not an integer); |y| ≥ 2^24 is even.
bool? _oddInteger(double y, int ay) {
  if (ay & 0x7F800000 > 0x4B000000) return false;
  final n = _cvtpd2dq(y);
  if (n.toDouble() != y) return null;
  return n.isOdd;
}

double _powZero(int ux, int uy, int ay) {
  final neg = uy.toSigned(32) < 0;
  final mag = neg ? 0x7F800000 : 0;
  final odd = ay & 0x7F800000 > 0x4B000000
      ? false
      : _oddInteger(f32FromBits(uy), ay) ?? false;
  return f32FromBits((odd ? ux & 0x80000000 : 0) | mag);
}

double _powXSpecial(double x, double y, int ux, int uy, int ay) {
  final neg = uy.toSigned(32) < 0;
  if (ux == 0x7F800000) return neg ? 0.0 : double.infinity;
  if (ux == 0xFF800000) {
    final mag = neg ? 0 : 0x7F800000;
    final odd = _oddInteger(y, ay) ?? false;
    return f32FromBits((odd ? 0x80000000 : 0) | mag);
  }
  return _quiet(x);
}

double _powYSpecial(double x, double y, int ux, int uy, int ax, int ay) {
  if (ay > 0x7F800000) {
    if (ax > 0x7F800000) return ux == 0xFFC00000 ? _quiet(y) : _quiet(x);
    if (ux == 0x3F800000) return 1.0;
    return _quiet(y);
  }
  if (ax > 0x7F800000) return _quiet(x);
  if (ax == 0x3F800000) return 1.0;
  final small = ax < 0x3F800000;
  if (uy.toSigned(32) >= 0) return small ? 0.0 : double.infinity;
  return small ? double.infinity : 0.0;
}
