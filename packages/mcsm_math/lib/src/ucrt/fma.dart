// An exact fused multiply-add on doubles, for the CRT's FMA3 paths.
part of '../../ucrt.dart';

/// a·b + c with one rounding (round to nearest even), as `vfmadd`.
///
/// The product is split exactly into two doubles (Dekker), added to c
/// exactly (Knuth's TwoSum), and the two small parts are summed with
/// rounding to odd before the final rounding (Boldo and Melquiond, "Emulation
/// of FMA and correctly rounded sums: proved algorithms using rounding to
/// odd", IEEE TC 2008), which makes the last addition round correctly. The
/// CRT's operands stay far from overflow and underflow, where the split is
/// exact.
double fma(double a, double b, double c) {
  if (a == 0 || b == 0 || !a.isFinite || !b.isFinite || !c.isFinite) {
    return a * b + c;
  }
  final uh = a * b;
  final ul = _twoProductLow(a, b, uh);
  final th = c + uh;
  final tl = _twoSumLow(c, uh, th);
  final v = _addRoundOdd(tl, ul);
  return th + v;
}

// The low part of a·b given its rounded value [p] (Veltkamp split).
double _twoProductLow(double a, double b, double p) {
  const split = 134217729.0; // 2^27 + 1
  final ca = split * a;
  final ah = ca - (ca - a);
  final al = a - ah;
  final cb = split * b;
  final bh = cb - (cb - b);
  final bl = b - bh;
  return ((ah * bh - p) + ah * bl + al * bh) + al * bl;
}

// The error of s = x + y.
double _twoSumLow(double x, double y, double s) {
  final yv = s - x;
  final xv = s - yv;
  return (x - xv) + (y - yv);
}

// x + y rounded to odd: the nearest sum, moved one ulp towards the exact
// sum when it was inexact and its last bit is even.
double _addRoundOdd(double x, double y) {
  final s = x + y;
  final e = _twoSumLow(x, y, s);
  if (e == 0 || !s.isFinite) return s;
  final b = f64Bits(s);
  if (b & 1 == 1) return s;
  // Towards e: away from zero when e has s's sign, else towards zero.
  final away = (e > 0) == (s > 0);
  if (s == 0) return e > 0 ? f64FromBits(1) : f64FromBits(0x8000000000000001);
  return f64FromBits(away ? b + 1 : b - 1);
}
