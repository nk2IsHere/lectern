// sinf, cosf and tanf on the CRT's FMA3 path: the float widened to double,
// reduced by multiples of pi/2 (a two-part pi/2 below a threshold, the bits
// of 2/pi above it) and a polynomial in fused multiply-adds.
part of '../../ucrt.dart';

const _twoByPi = 0.6366197723675814;
const _piby2Hi = 1.5707963267341256;
const _piby2HiTail = 6.077100506506192e-11;

// sin(r) - r over r³ and cos(r) - 1 + r²/2 over r⁴ as the CRT evaluates
// them.
double _sinPoly(double r) {
  final r2 = r * r;
  var p = fma(r2, 2.7557319223985893e-06, -0.0001984126984126984);
  p = fma(p, r2, 0.008333333333333333);
  p = fma(p, r2, -0.16666666666666666);
  return fma(p, r * r2, r);
}

double _cosPolyTail(double r2) {
  var p = fma(r2, -2.755731922398589e-07, 2.4801587301587298e-05);
  p = fma(p, r2, -0.0013888888888888887);
  return fma(p, r2, 0.041666666666666664);
}

// tan(r) - r over r³ as a rational function.
double _tanPoly(double r) {
  final r2 = r * r;
  final p = fma(-0.017203248047148168, r2, 0.3852960712639954);
  var q = fma(0.01844239256901656, r2, -0.5139650547885454);
  q = fma(q, r2, 1.1558882143468838);
  return fma(r2 * r, p / q, r);
}

// The region of the last reduction, set beside its returned value.
int _region = 0;

// |x| - n·pi/2 for |x| below the function's threshold: n from
// fma(2/pi, |x|, 0.5) truncated, pi/2 in two parts. Sets [_region].
double _reduce(double ax) {
  final n = _cvttsd2si32(fma(_twoByPi, ax, 0.5));
  final nd = n.toDouble();
  final head = fma(-nd, _piby2Hi, ax);
  _region = n & 3;
  return head - nd * _piby2HiTail;
}

/// `sinf`.
double sinf(double x) {
  final ux = f32Bits(x);
  if (ux & 0x7F800000 == 0x7F800000) {
    return ux & 0x7FFFFF != 0 ? _quiet(x) : crtNaN;
  }
  final ax = x.abs();
  if (ax <= 0.7853981633974483) {
    if (ax < 0.0078125) {
      if (ax < 0.0001220703125) return x;
      return r32(fma(-(x * x * x), 0.16666666666666666, x));
    }
    return r32(_sinPoly(x));
  }
  final r = ax < 16779436.0 ? _reduce(ax) : _reduceBits(ax);
  final region = _region;
  var v = region & 1 == 1
      ? fma(_cosPolyTail(r * r), (r * r) * (r * r), fma(r * r, -0.5, 1.0))
      : _sinPoly(r);
  if ((region >= 2) != (x < 0)) v = _neg(v);
  return r32(v);
}

/// `cosf`.
double cosf(double x) {
  final ux = f32Bits(x);
  if (ux & 0x7F800000 == 0x7F800000) {
    return ux & 0x7FFFFF != 0 ? _quiet(x) : crtNaN;
  }
  final ax = x.abs();
  if (ax <= 0.7853981633974483) {
    if (ax < 0.0078125) {
      if (ax < 0.0001220703125) return 1.0;
      return r32(fma(-(ax * 0.5), ax, 1.0));
    }
    return r32(_cosNear(ax));
  }
  final r = ax < 3373259520.0 ? _reduce(ax) : _reduceBitsPrecise(ax);
  final region = _region;
  var v = region & 1 == 1 ? _sinPoly(r) : _cosNear(r);
  if (((region + 1) >> 1) & 1 == 1) v = _neg(v);
  return r32(v);
}

// cos near 0 as cosf writes it: 1 - r²/2 rounded on its own, then the
// fused tail.
double _cosNear(double r) {
  final r2 = r * r;
  return fma(_cosPolyTail(r2), r2 * r2, 1.0 - r2 * 0.5);
}

/// `tanf`.
double tanf(double x) {
  final ux = f32Bits(x);
  if (ux & 0x7F800000 == 0x7F800000) {
    return ux & 0x7FFFFF != 0 ? _quiet(x) : crtNaN;
  }
  final ax = x.abs();
  if (ax <= 0.7853981633974483) {
    if (ax < 0.0001220703125) {
      if (ax < 7.450580596923828e-09) return x;
      return r32(fma(x * x * x, 0.3333333333333333, x));
    }
    return r32(_tanPoly(x));
  }
  final r = ax < 3373259264.0 ? _reduce(ax) : _reduceBits(ax);
  final region = _region;
  var v = _tanPoly(r);
  if (region & 1 == 1) v = -1.0 / v;
  if (x < 0) v = _neg(v);
  return r32(v);
}

// The CRT's large-argument reduction: |x|'s 53-bit mantissa times 192
// bits of 2/pi read at a byte offset set by the exponent; the region from
// the bits above the point (rounded), the fraction renormalised into a
// double head (and [tail] its next 52 bits).
(int, int, int, int, int, int) _reduceCore(double ax) {
  final bits = f64Bits(ax);
  var e = (bits >>> 52) - 0x3FF;
  final off = 0x86 - (e >>> 3);
  final m = (bits & 0xFFFFFFFFFFFFF) | (1 << 52);
  final t0 = _twoByPiBits.getUint64(off, Endian.little);
  final t1 = _twoByPiBits.getUint64(off + 8, Endian.little);
  final t2 = _twoByPiBits.getUint64(off + 16, Endian.little);
  final (lo0, hi0) = _mul64(t0, m);
  final (lo1, hi1) = _mul64(t1, m);
  e &= 7;
  var r8 = lo0;
  var r9 = lo1 + hi0;
  var r10 = hi1 + (_ult(r9, lo1) ? 1 : 0);
  r10 += _mul64(t2, m).$1;
  final cnt = 54 - e;
  var rax = r10 >>> cnt;
  final cf = (r10 >>> (cnt - 1)) & 1;
  var sign = 0;
  if (cf == 1) {
    r10 = ~r10;
    r9 = ~r9;
    r8 = ~r8;
    sign = 0x8000000000000000;
  }
  rax += cf;
  final region = rax & 3;
  final c2 = e + 10;
  r10 = (r10 << c2) >>> c2;
  var r11 = c2 - 64;
  if (r10 == 0) {
    r10 = r9;
    r9 = r8;
    r8 = 0;
    r11 -= 64;
  }
  final top = _bsr(r10);
  r11 += top;
  final c = top - 52;
  if (c < 0) {
    final k = -c;
    final carry = r9 >>> ((64 - k) & 63);
    r10 = (r10 << k) | carry;
    r9 = (r9 << k) | (r8 >>> ((64 - k) & 63));
  } else if (c > 0) {
    final low = r10 << ((64 - c) & 63);
    r10 = r10 >>> c;
    r9 = (r9 >>> c) | low;
  }
  r11 += 0x3FF;
  r10 = (r10 & ~(1 << 52)) | sign | (r11 << 52);
  return (r10, r9, r11, sign, region, 0);
}

// sinf's and tanf's reduction: the head times pi/2. Sets [_region].
double _reduceBits(double ax) {
  final (head, _, _, _, region, _) = _reduceCore(ax);
  _region = region;
  return f64FromBits(head) * 1.5707963267948966;
}

// cosf's reduction: head and tail times pi/2 in two-part arithmetic. Sets
// [_region].
double _reduceBitsPrecise(double ax) {
  final (headBits, r9In, r11, sign, region, _) = _reduceCore(ax);
  final head = f64FromBits(headBits);
  var r9 = r9In;
  final k = 64 - _bsr(r9);
  r9 = (r9 << (k & 63)) >>> 12;
  final tail = f64FromBits(r9 | sign | ((r11 - (k + 52)) << 52));
  const piby2 = 1.5707963267948966;
  const p1 = 1.5707963109016418, p2 = 1.5893254712295857e-08;
  const p3 = 6.123233995736765e-17;
  final hh = f64FromBits(headBits & 0xFFFFFFFFF8000000);
  final hl = head - hh;
  final prod = head * piby2;
  var t = hh * p1 - prod;
  t = fma(hl, p1, t);
  t = fma(hh, p2, t);
  t = fma(hl, p2, t);
  t += fma(head, p3, tail * piby2);
  _region = region;
  return prod + t;
}

// The 128-bit product of two unsigned 64-bit values as (low, high).
(int, int) _mul64(int a, int b) {
  final a0 = a & 0xFFFFFFFF, a1 = a >>> 32;
  final b0 = b & 0xFFFFFFFF, b1 = b >>> 32;
  final p00 = a0 * b0, p01 = a0 * b1, p10 = a1 * b0, p11 = a1 * b1;
  final mid = (p00 >>> 32) + (p01 & 0xFFFFFFFF) + (p10 & 0xFFFFFFFF);
  final lo = (p00 & 0xFFFFFFFF) | (mid << 32);
  final hi = p11 + (p01 >>> 32) + (p10 >>> 32) + (mid >>> 32);
  return (lo, hi);
}

bool _ult(int a, int b) => (a ^ 0x8000000000000000) < (b ^ 0x8000000000000000);

// `bsr`: the index of the highest set bit.
int _bsr(int v) => v < 0 ? 63 : v.bitLength - 1;
