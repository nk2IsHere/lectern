// floorf, ceilf, sqrtf, fmodf, modff, frexp and ldexp as the UCRT builds
// them (formats/s2/lua.md, "The math library").
part of '../../ucrt.dart';

/// `floorf`: masks the fraction bits; NaN quieted, ±0 and |x| ≥ 2^24 kept.
double floorf(double x) {
  if (x.isNaN) return _quiet(x);
  return x.floorToDouble();
}

/// `ceilf`: as [floorf] upwards (`ceilf(-0.5)` is -0).
double ceilf(double x) {
  if (x.isNaN) return _quiet(x);
  return x.ceilToDouble();
}

/// `sqrtf`: `sqrtss`; a negative argument (not -0), -inf included, is a
/// domain error.
double sqrtf(double x) {
  if (x.isNaN) return _quiet(x);
  if (x < 0) return crtNaN;
  return r32(math.sqrt(x));
}

/// `fmodf`: in double, `x - trunc(x / y) * y` taken 24 bits of quotient at a
/// time from the top, so the remainder is exact; `fmodf(x, ±inf)` is x,
/// and an infinite x or a zero y is a domain error.
double fmodf(double x, double y) {
  final ux = f64Bits(x), uy = f64Bits(y);
  final ax = ux & 0x7FFFFFFFFFFFFFFF, ay = uy & 0x7FFFFFFFFFFFFFFF;
  final xexp = (ux >> 52) & 0x7FF, yexp = (uy >> 52) & 0x7FF;
  if (xexp < 1 || xexp > 0x7FE || yexp < 1 || yexp > 0x7FE) {
    if (xexp > 0x7FE) return ax & 0xFFFFFFFFFFFFF != 0 ? _quiet(x) : crtNaN;
    if (yexp > 0x7FE) return ay & 0xFFFFFFFFFFFFF != 0 ? _quiet(y) : x;
    if (xexp < 1 && yexp >= 1) return x;
    return crtNaN;
  }
  if (ax == ay) return ux < 0 ? -0.0 : 0.0;
  var dx = f64FromBits(ax);
  var w = f64FromBits(ay);
  if (ax < ay) return x;
  if (xexp > yexp) {
    final ntimes = (xexp - yexp) ~/ 24;
    w *= f64FromBits((ntimes * 24 + 0x3FF) << 52);
    for (var i = 0; i < ntimes; i++) {
      final t = _cvttsd2si32(dx / w);
      dx -= t * w;
      w *= 5.9604644775390625e-8; // 2^-24
    }
  }
  final t = _cvttsd2si32(dx / w);
  dx -= t * w;
  return r32(x < 0 ? -dx : dx);
}

/// `cvttsd2si r32`: truncation, 0x80000000 out of range.
int _cvttsd2si32(double v) {
  if (v.isNaN || v >= 2147483648.0 || v <= -2147483649.0) return -2147483648;
  return v.truncate();
}

/// `modff`: (integral part, fraction); the fraction of an integral
/// negative value or of -inf is -0, of a NaN the NaN.
(double, double) modff(double x) {
  final ux = f32Bits(x);
  final e = ((ux >> 23) & 0xFF) - 127;
  if (e < 0) return (f32FromBits(ux & 0x80000000), x);
  if (e < 23) {
    final ip = f32FromBits(ux & ~((1 << (23 - e)) - 1));
    if (x == ip && x < 0) return (ip, -0.0);
    return (ip, r32(x - ip));
  }
  if (ux & 0x7FFFFFFF > 0x7F800000) return (x, r32(x + x));
  return (x, f32FromBits(ux & 0x80000000));
}

/// `frexp` (double): (m, e) with x = m·2^e, 0.5 ≤ |m| < 1; ±0 gives
/// exponent 0, and inf and NaN give exponent -1.
(double, int) frexp(double x) {
  if (x.isNaN || x.isInfinite) return (x, -1);
  if (x == 0) return (x, 0);
  final b = f64Bits(x);
  final exp = (b >> 52) & 0x7FF;
  if (exp == 0) {
    final (m, e) = frexp(x * 18014398509481984.0); // 2^54
    return (m, e - 54);
  }
  return (f64FromBits((b & ~(0x7FF << 52)) | (1022 << 52)), exp - 1022);
}

/// `ldexp` (double) of a float32 [x]: x·2^e, exact for every result a
/// float can hold (beyond ±400 the product is past float range either way).
double ldexp(double x, int e) {
  if (x == 0 || x.isNaN || x.isInfinite) return x;
  if (e > 400) return x * double.infinity;
  if (e < -400) return x * 0.0;
  return x * f64FromBits((e + 1023) << 52);
}
