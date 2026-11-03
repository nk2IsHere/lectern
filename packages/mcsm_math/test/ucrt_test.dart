import 'dart:math' as math;

import 'package:mcsm_math/ucrt.dart';
import 'package:test/test.dart';

/// The exact value of a finite double as a rational (numerator, denominator
/// a power of two).
(BigInt, BigInt) _exact(double x) {
  final b = f64Bits(x);
  final exp = (b >>> 52) & 0x7FF;
  var mant = BigInt.from(b & 0xFFFFFFFFFFFFF);
  var e = exp - 1075;
  if (exp == 0) {
    e = -1074;
  } else {
    mant += BigInt.one << 52;
  }
  if (b < 0) mant = -mant;
  return e >= 0 ? (mant << e, BigInt.one) : (mant, BigInt.one << -e);
}

/// a·b + c rounded once to the nearest double, ties to even, by exact
/// rational arithmetic.
double _fmaRef(double a, double b, double c) {
  final (an, ad) = _exact(a);
  final (bn, bd) = _exact(b);
  final (cn, cd) = _exact(c);
  final pd = ad * bd;
  final d = pd > cd ? pd : cd;
  final n = an * bn * (d ~/ pd) + cn * (d ~/ cd);
  if (n == BigInt.zero) return a * b + c;
  // Round n/d to 53 significant bits.
  final neg = n.isNegative;
  var q = n.abs();
  var den = d;
  var e = 0;
  while (q >= den << 53) {
    den <<= 1;
    e++;
  }
  while (q < den << 52) {
    q <<= 1;
    e--;
  }
  var m = q ~/ den;
  final rem = q - m * den;
  final twice = rem * BigInt.two;
  if (twice > den || (twice == den && m.isOdd)) m += BigInt.one;
  final r = m.toDouble() * math.pow(2.0, e);
  return neg ? -r : r;
}

/// A float from the probe's notation: mantissa·2^-24 · 2^exp.
double _p(int m, int e) => m / 16777216 * math.pow(2.0, e);

void main() {
  test('fma rounds once, as a·b + c computed exactly', () {
    final rnd = math.Random(7);
    double pick() {
      final m = rnd.nextDouble() * 2 - 1;
      return m * math.pow(2.0, rnd.nextInt(40) - 20);
    }

    for (var i = 0; i < 20000; i++) {
      final a = pick(), b = pick();
      // c near -a·b makes the cancellation that separates fma from two
      // roundings.
      final c = i.isEven ? pick() : -(a * b) + pick() * 1e-12;
      expect(
        f64Bits(fma(a, b, c)),
        f64Bits(_fmaRef(a, b, c)),
        reason: '$a $b $c',
      );
    }
    // A tie that two roundings resolve the other way.
    const a = 1.0 + 1.0 / (1 << 27), b = 1.0 - 1.0 / (1 << 27);
    expect(fma(a, b, -1.0), _fmaRef(a, b, -1.0));
  });

  test('values the exe gives where the correctly rounded result differs', () {
    // Minecraft2.exe's results (formats/s2/lua.md): asinf(0.99999988), sinf and cosf of
    // values where the CRT's polynomial rounds the other way.
    expect(asinf(_p(16777214, 0)), _p(13172698, 1));
    expect(sinf(_p(11066930, 8)), _p(-11775825, 0));
    expect(cosf(_p(-10043915, -7)), _p(16777032, 0));
    expect(powf(_p(15557725, -8), _p(11476383, -1)), _p(9815159, -2));
  });

  test('special values and NaN signs as the CRT returns them', () {
    expect(f32Bits(sinf(double.infinity)), 0xFFC00000);
    expect(f32Bits(sqrtf(-1.0)), 0xFFC00000);
    expect(f32Bits(logf(-1.0)), 0xFFC00000);
    expect(logf(0.0), double.negativeInfinity);
    final posNaN = f32FromBits(0x7FC00000);
    expect(f32Bits(sinf(posNaN)), 0x7FC00000);
    expect(f32Bits(acosf(posNaN)), 0x7FC00000);
    expect(frexp(double.infinity).$2, -1);
    expect(modff(-3.0), (-3.0, -0.0));
    expect(f64Bits(modff(-3.0).$2), f64Bits(-0.0));
    expect(fmodf(5.0, double.infinity), 5.0);
    expect(f32Bits(fmodf(5.0, 0.0)), 0xFFC00000);
    expect(powf(-8.0, 3.0), -512.0);
    expect(f32Bits(powf(-8.0, 1.0 / 3)), 0xFFC00000);
    expect(powf(0.0, -1.0), double.infinity);
    expect(f32Bits(powf(-0.0, -3.0)), 0xFF800000);
    expect(coshf(0.0), 1.0);
    expect(tanhf(100.0), 1.0);
    expect(expf(100.0), double.infinity);
    expect(expf(double.negativeInfinity), 0.0);
  });
}
