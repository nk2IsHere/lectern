// acosf, asinf (single-precision rational approximations), atanf and
// atan2f (double) as the UCRT computes them; no FMA paths.
part of '../../ucrt.dart';

const _piby2f = 1.5707963705062866; // 0x3fc90fdb
const _pif = 3.1415927410125732; // 0x40490fdb
const _piby2 = 1.5707963267948966;
const _pi = 3.141592653589793;
const _piby2Tail = 6.123233995736766e-17;

// The rational approximation acosf and asinf share, in float: r/(1 - ...)
// over r = x² or r = (1 - |x|)/2.
double _acosPoly(double r) {
  var p = r32(-0.013381929136812687 - r32(r * 0.003961374517530203));
  p = r32(r32(p * r) - 0.05652986839413643);
  p = r32(r32(p * r) + 0.18416160345077515);
  final q = r32(1.1049696207046509 - r32(r * 0.8364112973213196));
  return r32(r32(p * r) / q);
}

/// `acosf`.
double acosf(double x) {
  final ux = f32Bits(x);
  final xexp = ((ux >> 23) & 0xFF) - 127;
  final xneg = ux & 0x80000000 != 0;
  if (ux & 0x7FFFFFFF > 0x7F800000) return _quiet(x);
  if (xexp < -26) return _piby2f;
  if (xexp >= 0) {
    if (x == 1) return 0.0;
    if (x == -1) return _pif;
    return crtNaN;
  }
  var y = x.abs();
  final transform = xexp >= -1;
  double r, s = 0.0;
  if (transform) {
    r = r32(r32(1 - y) * 0.5);
    s = r32(math.sqrt(r));
    y = s;
  } else {
    r = r32(y * y);
  }
  final u = _acosPoly(r);
  if (!transform) {
    return r32(_piby2 - (x - (_piby2Tail - r32(u * x))));
  }
  if (xneg) {
    return r32(_pi - 2.0 * ((r32(u * y) - _piby2Tail) + s));
  }
  final s1 = f32FromBits(f32Bits(s) & 0xFFFF0000);
  final c = r32(r32(r - r32(s1 * s1)) / r32(s1 + s));
  return r32(r32(r32(c * 2) + r32(r32(s * 2) * u)) + r32(s1 * 2));
}

/// `asinf`.
double asinf(double x) {
  final ux = f32Bits(x);
  final xexp = ((ux >> 23) & 0xFF) - 127;
  final xneg = ux & 0x80000000 != 0;
  if (ux & 0x7FFFFFFF > 0x7F800000) return _quiet(x);
  if (xexp < -14) return x;
  if (xexp >= 0) {
    if (x == 1) return _piby2f;
    if (x == -1) return -_piby2f;
    return crtNaN;
  }
  var y = x.abs();
  final transform = xexp >= -1;
  double r, s = 0.0;
  if (transform) {
    r = r32(r32(1 - y) * 0.5);
    s = r32(math.sqrt(r));
    y = s;
  } else {
    r = r32(y * y);
  }
  final u = _acosPoly(r);
  double v;
  if (transform) {
    const piby4 = 0.7853981256484985, tail = 7.549789415861596e-08;
    final s1 = f32FromBits(f32Bits(s) & 0xFFFF0000);
    var p = r32(r32(s * 2) * u);
    final c = r32(r32(r32(r - r32(s1 * s1)) / r32(s1 + s)) * 2);
    p = r32(p - r32(tail - c));
    p = r32(p - r32(piby4 - r32(s1 * 2)));
    v = r32(piby4 - p);
  } else {
    v = r32(r32(u * y) + y);
  }
  return xneg ? -v : v;
}

/// `atanf`: argument reduction against atan(1/2), pi/4 and atan(3/2), then
/// a rational approximation, all in double.
double atanf(double xf) {
  var x = xf;
  final ux = f64Bits(x);
  final aux = ux & 0x7FFFFFFFFFFFFFFF;
  final neg = ux < 0;
  if (neg) x = -x;
  double c;
  if (aux < 0x3FDC000000000000) {
    c = 0.0;
  } else if (aux < 0x3FE6000000000000) {
    c = 0.4636476090008061;
    x = (x * 2.0 - 1.0) / (x + 2.0);
  } else if (aux < 0x3FF3000000000000) {
    c = 0.7853981633974483;
    x = (x - 1.0) / (x + 1.0);
  } else if (aux < 0x4003800000000000) {
    c = 0.982793723247329;
    x = (x - 1.5) / (x * 1.5 + 1.0);
  } else {
    if (aux > 0x7FF0000000000000) return _quiet(xf);
    if (x > 5.512405943901487e18) return neg ? -_piby2f : _piby2f;
    c = _piby2;
    x = -1.0 / x;
  }
  final s = x * x;
  final sx = s * x;
  final p =
      ((s * 0.004706779342861492 + 0.19232454640210858) * s +
          0.2965285988192392) *
      sx;
  final q =
      (s * 0.2993096999596597 + 1.1107249999539954) * s + 0.8895857968624323;
  var r = c - (p / q - x);
  if (neg) r = _neg(r);
  return r32(r);
}

/// `atan2f(y, x)`.
double atan2f(double yf, double xf) {
  var x = xf, y = yf;
  final ux = f64Bits(x), uy = f64Bits(y);
  final xneg = ux < 0, yneg = uy < 0;
  final ax = ux & 0x7FFFFFFFFFFFFFFF, ay = uy & 0x7FFFFFFFFFFFFFFF;
  const inf = 0x7FF0000000000000;
  final diff = ((uy >> 52) & 0x7FF) - ((ux >> 52) & 0x7FF);
  if (ax > inf) return _quiet(xf);
  if (ay > inf) return _quiet(yf);
  if (ay == 0) {
    if (!xneg) return r32(y);
    return yneg ? -_pif : _pif;
  }
  if (ax == 0 && yneg) return -_piby2f;
  if (diff > 26) return yneg ? -_piby2f : _piby2f;
  if (diff < -13 && !xneg) {
    if (diff < -150) return yneg ? -0.0 : 0.0;
    if (diff < -126) return r32(_atan2Tiny(y, x));
    return r32(y / x);
  }
  if (diff < -26 && xneg) return yneg ? -_pif : _pif;
  if (ay == inf && ax == inf) {
    if (xneg) return yneg ? -2.356194496154785 : 2.356194496154785;
    return yneg ? -0.7853981852531433 : 0.7853981852531433;
  }
  if (xneg) x = -x;
  if (yneg) y = -y;
  final swap = y > x;
  if (swap) {
    final t = x;
    x = y;
    y = t;
  }
  final u = y / x;
  double r;
  if (u > 0.0625) {
    final k = _cvttsd2si32(u * 256.0 + 0.5);
    final kd = k.toDouble();
    final v = (y * 256.0 - kd * x) / (kd * y + x * 256.0);
    r = (v + _atan2Table[k - 16]) - v * v * v * 0.33333333333224097;
  } else if (0.0001 > u) {
    r = u;
  } else {
    final s = u * u;
    final t = (0.19999999999393223 - s * 0.1428571356180717) * s;
    r = u - (0.3333333333333317 - t) * (s * u);
  }
  if (swap) r = _piby2 - r;
  if (xneg) r = _pi - r;
  if (yneg) r = _neg(r);
  return r32(r);
}

// y/x for a result below float's normal range: the quotient scaled by
// 2^100 and brought back to a subnormal double by hand, rounding the
// dropped bits half up.
double _atan2Tiny(double y, double x) {
  final q = (1.2676506002282294e30 * y) / x;
  final uq = f64Bits(q);
  final sign = uq & 0x8000000000000000;
  final e = ((uq & 0x7FFFFFFFFFFFFFFF) >> 52) - 100;
  int bits;
  if (e > 0) {
    bits = (e << 52) | (uq & 0x800FFFFFFFFFFFFF);
  } else {
    final m = (uq & 0x801FFFFFFFFFFFFF) | 0x0010000000000000;
    final sh = 1 - e;
    if (sh > 0x36) {
      bits = 0;
    } else {
      final t = (m & 0x7FFFFFFFFFFFFFFF) >> (sh - 1);
      bits = (t >> 1) + (t & 1);
    }
  }
  return f64FromBits(bits | sign);
}
