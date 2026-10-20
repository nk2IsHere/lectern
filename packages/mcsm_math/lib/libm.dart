/// `sin`, `cos`, `tan`, `asin`, `acos`, `atan`, `atan2`, `exp`, `log` and
/// `pow` with the same bits on every platform: a line-for-line port of the
/// Rust `libm` crate 0.2.16 (musl's fdlibm code), which the native mixer uses
/// (mcsm_audio_out native/mixer/src/dmath.rs).
///
/// dart:math calls the platform's C maths (Apple's libm differs between
/// arm64 and x86_64, glibc and the MSVC CRT differ again), so the audio path
/// and the game simulation compute with these instead: the Dart and Rust
/// mixers stay bit-identical to each other, and the game's state, event log
/// and captures are the same bits on every target
/// (docs/memory/decision-portable-float.md). Dart never fuses multiply-adds,
/// so each operation rounds as in the Rust code.
///
/// `dpow` is dart:math's `pow` on doubles (the VM's fast paths) with the
/// portable `pow` behind it; `sqrt` stays dart:math's (IEEE-exact
/// everywhere).
library;

import 'dart:math' as math;
import 'dart:typed_data';

// A double's two 32-bit words through views of one 8-byte buffer (perf: the
// ByteData accessors with an explicit endianness were a call each in the
// AOT code). Every target is little-endian: word 0 is the low half; a
// big-endian host would read the words swapped, so it is refused.
final _f64 = Float64List(1);
final _w32 = () {
  if (Endian.host != Endian.little) {
    throw UnsupportedError('mcsm_math libm: a little-endian host is assumed');
  }
  return Uint32List.view(_f64.buffer);
}();

@pragma('vm:prefer-inline')
int _hi(double x) {
  _f64[0] = x;
  return _w32[1];
}

@pragma('vm:prefer-inline')
int _lo(double x) {
  _f64[0] = x;
  return _w32[0];
}

@pragma('vm:prefer-inline')
double _fromWords(int hi, int lo) {
  _w32[1] = hi & 0xffffffff;
  _w32[0] = lo & 0xffffffff;
  return _f64[0];
}

@pragma('vm:prefer-inline')
double _withHi(double x, int hi) => _fromWords(hi, _lo(x));
@pragma('vm:prefer-inline')
double _withLo(double x, int lo) => _fromWords(_hi(x), lo);

@pragma('vm:prefer-inline')
int _i32(int v) => v.toSigned(32);
@pragma('vm:prefer-inline')
int _u32(int v) => v.toUnsigned(32);

/// 2^e for a biased exponent e in 1..2046.
@pragma('vm:prefer-inline')
double _pow2(int biased) => _fromWords(biased << 20, 0);

// ------------------------------------------------------------------ scalbn

double scalbn(double x, int n) {
  // libm's generic scalbn for f64.
  const expMax = 1023, expMin = -1022;
  final fExpMax = _pow2(2046); // 0x1p1023
  final mul = _pow2(1) * _pow2(53 + 1023); // 0x1p-1022 * 0x1p53
  const add = -expMin - 53;
  if (n > expMax) {
    x *= fExpMax;
    n -= expMax;
    if (n > expMax) {
      x *= fExpMax;
      n -= expMax;
      if (n > expMax) n = expMax;
    }
  } else if (n < expMin) {
    x *= mul;
    n += add;
    if (n < expMin) {
      x *= mul;
      n += add;
      if (n < expMin) n = expMin;
    }
  }
  return x * _pow2(1023 + n);
}

// --------------------------------------------------------------- sin / cos

const _s1 = -1.66666666666666324348e-01;
const _s2 = 8.33333333332248946124e-03;
const _s3 = -1.98412698298579493134e-04;
const _s4 = 2.75573137070700676789e-06;
const _s5 = -2.50507602534068634195e-08;
const _s6 = 1.58969099521155010221e-10;

double _kSin(double x, double y, int iy) {
  final z = x * x;
  final w = z * z;
  final r = _s2 + z * (_s3 + z * _s4) + z * w * (_s5 + z * _s6);
  final v = z * x;
  if (iy == 0) return x + v * (_s1 + z * r);
  return x - ((z * (0.5 * y - v * r) - y) - v * _s1);
}

const _c1 = 4.16666666666666019037e-02;
const _c2 = -1.38888888888741095749e-03;
const _c3 = 2.48015872894767294178e-05;
const _c4 = -2.75573143513906633035e-07;
const _c5 = 2.08757232129817482790e-09;
const _c6 = -1.13596475577881948265e-11;

double _kCos(double x, double y) {
  final z = x * x;
  var w = z * z;
  final r =
      z * (_c1 + z * (_c2 + z * _c3)) + w * w * (_c4 + z * (_c5 + z * _c6));
  final hz = 0.5 * z;
  w = 1.0 - hz;
  return w + (((1.0 - w) - hz) + (z * r - x * y));
}

const _toInt = 1.5 / 2.2204460492503131e-16;
const _invPio2 = 6.36619772367581382433e-01;
const _pio2_1 = 1.57079632673412561417e+00;
const _pio2_1t = 6.07710050650619224932e-11;
const _pio2_2 = 6.07710050630396597660e-11;
const _pio2_2t = 2.02226624879595063154e-21;
const _pio2_3 = 2.02226624871116645580e-21;
const _pio2_3t = 8.47842766036889956997e-32;

// rem_pio2's result: n, y0, y1.
int _n = 0;
double _y0 = 0, _y1 = 0;

void _medium(double x, int ix) {
  final tmp = x * _invPio2 + _toInt;
  final fN = tmp - _toInt;
  final n = fN.toInt();
  var r = x - fN * _pio2_1;
  var w = fN * _pio2_1t;
  var y0 = r - w;
  var ey = (_hi(y0) >> 20) & 0x7ff;
  final ex = ix >> 20;
  if (ex - ey > 16) {
    var t = r;
    w = fN * _pio2_2;
    r = t - w;
    w = fN * _pio2_2t - ((t - r) - w);
    y0 = r - w;
    ey = (_hi(y0) >> 20) & 0x7ff;
    if (ex - ey > 49) {
      t = r;
      w = fN * _pio2_3;
      r = t - w;
      w = fN * _pio2_3t - ((t - r) - w);
      y0 = r - w;
    }
  }
  _n = n;
  _y0 = y0;
  _y1 = (r - y0) - w;
}

void _set(int n, double y0, double y1) {
  _n = n;
  _y0 = y0;
  _y1 = y1;
}

void _remPio2(double x) {
  final x1p24 = _pow2(1023 + 24);
  final sign = _hi(x) >> 31;
  final ix = _hi(x) & 0x7fffffff;
  if (ix <= 0x400f6a7a) {
    if ((ix & 0xfffff) == 0x921fb) return _medium(x, ix);
    if (ix <= 0x4002d97c) {
      if (sign == 0) {
        final z = x - _pio2_1;
        final y0 = z - _pio2_1t;
        return _set(1, y0, (z - y0) - _pio2_1t);
      } else {
        final z = x + _pio2_1;
        final y0 = z + _pio2_1t;
        return _set(-1, y0, (z - y0) + _pio2_1t);
      }
    } else if (sign == 0) {
      final z = x - 2.0 * _pio2_1;
      final y0 = z - 2.0 * _pio2_1t;
      return _set(2, y0, (z - y0) - 2.0 * _pio2_1t);
    } else {
      final z = x + 2.0 * _pio2_1;
      final y0 = z + 2.0 * _pio2_1t;
      return _set(-2, y0, (z - y0) + 2.0 * _pio2_1t);
    }
  }
  if (ix <= 0x401c463b) {
    if (ix <= 0x4015fdbc) {
      if (ix == 0x4012d97c) return _medium(x, ix);
      if (sign == 0) {
        final z = x - 3.0 * _pio2_1;
        final y0 = z - 3.0 * _pio2_1t;
        return _set(3, y0, (z - y0) - 3.0 * _pio2_1t);
      } else {
        final z = x + 3.0 * _pio2_1;
        final y0 = z + 3.0 * _pio2_1t;
        return _set(-3, y0, (z - y0) + 3.0 * _pio2_1t);
      }
    } else {
      if (ix == 0x401921fb) return _medium(x, ix);
      if (sign == 0) {
        final z = x - 4.0 * _pio2_1;
        final y0 = z - 4.0 * _pio2_1t;
        return _set(4, y0, (z - y0) - 4.0 * _pio2_1t);
      } else {
        final z = x + 4.0 * _pio2_1;
        final y0 = z + 4.0 * _pio2_1t;
        return _set(-4, y0, (z - y0) + 4.0 * _pio2_1t);
      }
    }
  }
  if (ix < 0x413921fb) return _medium(x, ix);
  if (ix >= 0x7ff00000) {
    final y0 = x - x;
    return _set(0, y0, y0);
  }
  // Large arguments: z = scalbn(|x|, -ilogb(x) + 23).
  var z = _fromWords((_hi(x) & 0x000fffff) | ((0x3ff + 23) << 20), _lo(x));
  final tx = Float64List(3);
  for (var i = 0; i < 2; i++) {
    tx[i] = z.toInt().toDouble();
    z = (z - tx[i]) * x1p24;
  }
  tx[2] = z;
  var i = 2;
  while (i != 0 && tx[i] == 0.0) {
    i--;
  }
  final ty = Float64List(3);
  final n = _remPio2Large(tx, i + 1, ty, (ix >> 20) - (0x3ff + 23), 1);
  if (sign != 0) return _set(-n, -ty[0], -ty[1]);
  _set(n, ty[0], ty[1]);
}

const _initJk = [3, 4, 4, 6];

// The first 66 words of 2/pi: all a double's reduction reads.
const _ipio2 = [
  0xA2F983, 0x6E4E44, 0x1529FC, 0x2757D1, 0xF534DD, 0xC0DB62, 0x95993C, //
  0x439041, 0xFE5163, 0xABDEBB, 0xC561B7, 0x246E3A, 0x424DD2, 0xE00649,
  0x2EEA09, 0xD1921C, 0xFE1DEB, 0x1CB129, 0xA73EE8, 0x8235F5, 0x2EBB44,
  0x84E99C, 0x7026B4, 0x5F7E41, 0x3991D6, 0x398353, 0x39F49C, 0x845F8B,
  0xBDF928, 0x3B1FF8, 0x97FFDE, 0x05980F, 0xEF2F11, 0x8B5A0A, 0x6D1F6D,
  0x367ECF, 0x27CB09, 0xB74F46, 0x3F669E, 0x5FEA2D, 0x7527BA, 0xC7EBE5,
  0xF17B3D, 0x0739F7, 0x8A5292, 0xEA6BFB, 0x5FB11F, 0x8D5D08, 0x560330,
  0x46FC7B, 0x6BABF0, 0xCFBC20, 0x9AF436, 0x1DA9E3, 0x91615E, 0xE61B08,
  0x659985, 0x5F14A0, 0x68408D, 0xFFD880, 0x4D7327, 0x310606, 0x1556CA,
  0x73A8C9, 0x60E27B, 0xC08C6B,
];

const _pio2 = [
  1.57079625129699707031e+00,
  7.54978941586159635335e-08,
  5.39030252995776476554e-15,
  3.28200341580791294123e-22,
  1.27065575308067607349e-29,
  1.22933308981111328932e-36,
  2.73370053816464559624e-44,
  2.16741683877804819444e-51,
];

int _remPio2Large(Float64List x, int nx, Float64List y, int e0, int prec) {
  final x1p24 = _pow2(1023 + 24);
  final x1p_24 = _pow2(1023 - 24);
  double fw;
  int n, ih;
  double z;
  final f = Float64List(20), fq = Float64List(20), q = Float64List(20);
  final iq = Int32List(20);
  final jk = _initJk[prec];
  final jp = jk;
  final jx = nx - 1;
  var jv = (e0 - 3) ~/ 24;
  if (jv < 0) jv = 0;
  var q0 = e0 - 24 * (jv + 1);
  var j = jv - jx;
  final m = jx + jk;
  for (var i = 0; i <= m; i++) {
    f[i] = j < 0 ? 0.0 : _ipio2[j].toDouble();
    j++;
  }
  for (var i = 0; i <= jk; i++) {
    fw = 0.0;
    for (var j = 0; j <= jx; j++) {
      fw += x[j] * f[jx + i - j];
    }
    q[i] = fw;
  }
  var jz = jk;
  while (true) {
    var i = 0;
    z = q[jz];
    for (var j = jz; j >= 1; j--) {
      fw = (x1p_24 * z).toInt().toDouble();
      iq[i] = (z - x1p24 * fw).toInt();
      z = q[j - 1] + fw;
      i++;
    }
    z = scalbn(z, q0);
    z -= 8.0 * (z * 0.125).floorToDouble();
    n = z.toInt();
    z -= n.toDouble();
    ih = 0;
    if (q0 > 0) {
      i = iq[jz - 1] >> (24 - q0);
      n += i;
      iq[jz - 1] -= i << (24 - q0);
      ih = iq[jz - 1] >> (23 - q0);
    } else if (q0 == 0) {
      ih = iq[jz - 1] >> 23;
    } else if (z >= 0.5) {
      ih = 2;
    }
    if (ih > 0) {
      n += 1;
      var carry = 0;
      for (var i = 0; i < jz; i++) {
        final j = iq[i];
        if (carry == 0) {
          if (j != 0) {
            carry = 1;
            iq[i] = 0x1000000 - j;
          }
        } else {
          iq[i] = 0xffffff - j;
        }
      }
      if (q0 > 0) {
        if (q0 == 1) {
          iq[jz - 1] &= 0x7fffff;
        } else if (q0 == 2) {
          iq[jz - 1] &= 0x3fffff;
        }
      }
      if (ih == 2) {
        z = 1.0 - z;
        if (carry != 0) z -= scalbn(1.0, q0);
      }
    }
    if (z == 0.0) {
      var j = 0;
      for (var i = jz - 1; i >= jk; i--) {
        j |= iq[i];
      }
      if (j == 0) {
        var k = 1;
        while (iq[jk - k] == 0) {
          k++;
        }
        for (var i = jz + 1; i <= jz + k; i++) {
          f[jx + i] = _ipio2[jv + i].toDouble();
          fw = 0.0;
          for (var j = 0; j <= jx; j++) {
            fw += x[j] * f[jx + i - j];
          }
          q[i] = fw;
        }
        jz += k;
        continue;
      }
    }
    break;
  }
  if (z == 0.0) {
    jz -= 1;
    q0 -= 24;
    while (iq[jz] == 0) {
      jz -= 1;
      q0 -= 24;
    }
  } else {
    z = scalbn(z, -q0);
    if (z >= x1p24) {
      fw = (x1p_24 * z).toInt().toDouble();
      iq[jz] = (z - x1p24 * fw).toInt();
      jz += 1;
      q0 += 24;
      iq[jz] = fw.toInt();
    } else {
      iq[jz] = z.toInt();
    }
  }
  fw = scalbn(1.0, q0);
  for (var i = jz; i >= 0; i--) {
    q[i] = fw * iq[i].toDouble();
    fw *= x1p_24;
  }
  for (var i = jz; i >= 0; i--) {
    fw = 0.0;
    var k = 0;
    while (k <= jp && k <= jz - i) {
      fw += _pio2[k] * q[i + k];
      k++;
    }
    fq[jz - i] = fw;
  }
  // prec 1 (the only one sin and cos use).
  fw = 0.0;
  for (var i = jz; i >= 0; i--) {
    fw += fq[i];
  }
  y[0] = ih == 0 ? fw : -fw;
  fw = fq[0] - fw;
  for (var i = 1; i <= jz; i++) {
    fw += fq[i];
  }
  y[1] = ih == 0 ? fw : -fw;
  return n & 7;
}

/// libm's sin.
double sin(double x) {
  final ix = _hi(x) & 0x7fffffff;
  if (ix <= 0x3fe921fb) {
    if (ix < 0x3e500000) return x;
    return _kSin(x, 0.0, 0);
  }
  if (ix >= 0x7ff00000) return x - x;
  _remPio2(x);
  switch (_n & 3) {
    case 0:
      return _kSin(_y0, _y1, 1);
    case 1:
      return _kCos(_y0, _y1);
    case 2:
      return -_kSin(_y0, _y1, 1);
    default:
      return -_kCos(_y0, _y1);
  }
}

/// libm's cos.
double cos(double x) {
  final ix = _hi(x) & 0x7fffffff;
  if (ix <= 0x3fe921fb) {
    if (ix < 0x3e46a09e) {
      if (x.toInt() == 0) return 1.0;
    }
    return _kCos(x, 0.0);
  }
  if (ix >= 0x7ff00000) return x - x;
  _remPio2(x);
  switch (_n & 3) {
    case 0:
      return _kCos(_y0, _y1);
    case 1:
      return -_kSin(_y0, _y1, 1);
    case 2:
      return -_kCos(_y0, _y1);
    default:
      return _kSin(_y0, _y1, 1);
  }
}

// --------------------------------------------------------------------- exp

const _half = [0.5, -0.5];
const _ln2hi = 6.93147180369123816490e-01;
const _ln2lo = 1.90821492927058770002e-10;
const _invln2 = 1.44269504088896338700e+00;
const _p1 = 1.66666666666666019037e-01;
const _p2 = -2.77777777770155933842e-03;
const _p3 = 6.61375632143793436117e-05;
const _p4 = -1.65339022054652515390e-06;
const _p5 = 4.13813679705723846039e-08;

/// libm's exp.
double exp(double x) {
  final x1p1023 = _pow2(2046);
  double hi, lo;
  int k;
  var hx = _hi(x);
  final sign = hx >> 31;
  hx &= 0x7fffffff;
  if (hx >= 0x4086232b) {
    if (x.isNaN) return x;
    if (x > 709.782712893383973096) {
      x *= x1p1023;
      return x;
    }
    if (x < -708.39641853226410622) {
      if (x < -745.13321910194110842) return 0.0;
    }
  }
  if (hx > 0x3fd62e42) {
    if (hx >= 0x3ff0a2b2) {
      k = (_invln2 * x + _half[sign]).toInt();
    } else {
      k = 1 - sign - sign;
    }
    hi = x - k.toDouble() * _ln2hi;
    lo = k.toDouble() * _ln2lo;
    x = hi - lo;
  } else if (hx > 0x3e300000) {
    k = 0;
    hi = x;
    lo = 0.0;
  } else {
    return 1.0 + x;
  }
  final xx = x * x;
  final c = x - xx * (_p1 + xx * (_p2 + xx * (_p3 + xx * (_p4 + xx * _p5))));
  final y = 1.0 + (x * c / (2.0 - c) - lo + hi);
  return k == 0 ? y : scalbn(y, k);
}

// --------------------------------------------------------------------- log

const _lg1 = 6.666666666666735130e-01;
const _lg2 = 3.999999999940941908e-01;
const _lg3 = 2.857142874366239149e-01;
const _lg4 = 2.222219843214978396e-01;
const _lg5 = 1.818357216161805012e-01;
const _lg6 = 1.531383769920937332e-01;
const _lg7 = 1.479819860511658591e-01;

/// libm's log (natural).
double log(double x) {
  final x1p54 = _pow2(1023 + 54);
  var hx = _hi(x);
  var lo = _lo(x);
  var k = 0;
  if (hx < 0x00100000 || (hx >> 31) != 0) {
    if (((hx & 0x7fffffff) | lo) == 0) return -1.0 / (x * x);
    if (hx >> 31 != 0) return (x - x) / 0.0;
    k -= 54;
    x *= x1p54;
    hx = _hi(x);
    lo = _lo(x);
  } else if (hx >= 0x7ff00000) {
    return x;
  } else if (hx == 0x3ff00000 && lo == 0) {
    return 0.0;
  }
  hx = _u32(hx + (0x3ff00000 - 0x3fe6a09e));
  k += (hx >> 20) - 0x3ff;
  hx = (hx & 0x000fffff) + 0x3fe6a09e;
  x = _fromWords(hx, lo);
  final f = x - 1.0;
  final hfsq = 0.5 * f * f;
  final s = f / (2.0 + f);
  final z = s * s;
  final w = z * z;
  final t1 = w * (_lg2 + w * (_lg4 + w * _lg6));
  final t2 = z * (_lg1 + w * (_lg3 + w * (_lg5 + w * _lg7)));
  final r = t2 + t1;
  final dk = k.toDouble();
  return s * (hfsq + r) + dk * _ln2lo - hfsq + f + dk * _ln2hi;
}

// --------------------------------------------------------------------- pow

const _bp = [1.0, 1.5];
const _dpH = [0.0, 5.84962487220764160156e-01];
const _dpL = [0.0, 1.35003920212974897128e-08];
const _two53 = 9007199254740992.0;
const _huge = 1.0e300;
const _tiny = 1.0e-300;
const _l1 = 5.99999999999994648725e-01;
const _l2 = 4.28571428578550184252e-01;
const _l3 = 3.33333329818377432918e-01;
const _l4 = 2.72728123808534006489e-01;
const _l5 = 2.30660745775561754067e-01;
const _l6 = 2.06975017800338417784e-01;
const _lg2c = 6.93147180559945286227e-01;
const _lg2H = 6.93147182464599609375e-01;
const _lg2L = -1.90465429995776804525e-09;
const _ovt = 8.0085662595372944372e-017;
const _cp = 9.61796693925975554329e-01;
const _cpH = 9.61796700954437255859e-01;
const _cpL = -7.02846165095275826516e-09;
const _ivln2 = 1.44269504088896338700e+00;
const _ivln2H = 1.44269502162933349609e+00;
const _ivln2L = 1.92596299112661746887e-08;

/// libm's pow.
double pow(double x, double y) {
  double t1, t2;
  final hx = _i32(_hi(x)), lx = _lo(x);
  final hy = _i32(_hi(y)), ly = _lo(y);
  var ix = hx & 0x7fffffff;
  final iy = hy & 0x7fffffff;
  if ((iy | ly) == 0) return 1.0;
  if (hx == 0x3ff00000 && lx == 0) return 1.0;
  if (ix > 0x7ff00000 ||
      (ix == 0x7ff00000 && lx != 0) ||
      iy > 0x7ff00000 ||
      (iy == 0x7ff00000 && ly != 0)) {
    return x + y;
  }
  var yisint = 0;
  int k, j;
  if (hx < 0) {
    if (iy >= 0x43400000) {
      yisint = 2;
    } else if (iy >= 0x3ff00000) {
      k = (iy >> 20) - 0x3ff;
      if (k > 20) {
        j = _i32(ly >> (52 - k));
        if (_i32(j << (52 - k)) == _i32(ly)) yisint = 2 - (j & 1);
      } else if (ly == 0) {
        j = iy >> (20 - k);
        if ((j << (20 - k)) == iy) yisint = 2 - (j & 1);
      }
    }
  }
  if (ly == 0) {
    if (iy == 0x7ff00000) {
      if (((ix - 0x3ff00000) | _i32(lx)) == 0) return 1.0;
      if (ix >= 0x3ff00000) return hy >= 0 ? y : 0.0;
      return hy >= 0 ? 0.0 : -y;
    }
    if (iy == 0x3ff00000) return hy >= 0 ? x : 1.0 / x;
    if (hy == 0x40000000) return x * x;
    if (hy == 0x3fe00000) {
      if (hx >= 0) return math.sqrt(x);
    }
  }
  var ax = x.abs();
  if (lx == 0) {
    if (ix == 0x7ff00000 || ix == 0 || ix == 0x3ff00000) {
      var z = ax;
      if (hy < 0) z = 1.0 / z;
      if (hx < 0) {
        if (((ix - 0x3ff00000) | yisint) == 0) {
          z = (z - z) / (z - z);
        } else if (yisint == 1) {
          z = -z;
        }
      }
      return z;
    }
  }
  var s = 1.0;
  if (hx < 0) {
    if (yisint == 0) return (x - x) / (x - x);
    if (yisint == 1) s = -1.0;
  }
  if (iy > 0x41e00000) {
    if (iy > 0x43f00000) {
      if (ix <= 0x3fefffff) return hy < 0 ? _huge * _huge : _tiny * _tiny;
      if (ix >= 0x3ff00000) return hy > 0 ? _huge * _huge : _tiny * _tiny;
    }
    if (ix < 0x3fefffff) {
      return hy < 0 ? s * _huge * _huge : s * _tiny * _tiny;
    }
    if (ix > 0x3ff00000) {
      return hy > 0 ? s * _huge * _huge : s * _tiny * _tiny;
    }
    final t = ax - 1.0;
    final w = (t * t) * (0.5 - t * (0.3333333333333333333333 - t * 0.25));
    final u = _ivln2H * t;
    final v = t * _ivln2L - w * _ivln2;
    t1 = _withLo(u + v, 0);
    t2 = v - (t1 - u);
  } else {
    var n = 0;
    if (ix < 0x00100000) {
      ax *= _two53;
      n -= 53;
      ix = _hi(ax);
    }
    n += (ix >> 20) - 0x3ff;
    j = ix & 0x000fffff;
    int k;
    ix = j | 0x3ff00000;
    if (j <= 0x3988E) {
      k = 0;
    } else if (j < 0xBB67A) {
      k = 1;
    } else {
      k = 0;
      n += 1;
      ix -= 0x00100000;
    }
    ax = _withHi(ax, ix);
    final u = ax - _bp[k];
    final v = 1.0 / (ax + _bp[k]);
    final ss = u * v;
    final sH = _withLo(ss, 0);
    var tH = _fromWords(((ix >> 1) | 0x20000000) + 0x00080000 + (k << 18), 0);
    var tL = ax - (tH - _bp[k]);
    final sL = v * ((u - sH * tH) - sH * tL);
    var s2 = ss * ss;
    var r =
        s2 *
        s2 *
        (_l1 + s2 * (_l2 + s2 * (_l3 + s2 * (_l4 + s2 * (_l5 + s2 * _l6)))));
    r += sL * (sH + ss);
    s2 = sH * sH;
    tH = _withLo(3.0 + s2 + r, 0);
    tL = r - ((tH - 3.0) - s2);
    final u2 = sH * tH;
    final v2 = sL * tH + tL * ss;
    final pH = _withLo(u2 + v2, 0);
    final pL = v2 - (pH - u2);
    final zH = _cpH * pH;
    final zL = _cpL * pH + pL * _cp + _dpL[k];
    final t = n.toDouble();
    t1 = _withLo(((zH + zL) + _dpH[k]) + t, 0);
    t2 = zL - (((t1 - t) - _dpH[k]) - zH);
  }
  final y1 = _withLo(y, 0);
  final pL = (y - y1) * t1 + y * t2;
  var pH = y1 * t1;
  var z = pL + pH;
  j = _i32(_hi(z));
  final i0 = _i32(_lo(z));
  if (j >= 0x40900000) {
    if (((j - 0x40900000) | i0) != 0) return s * _huge * _huge;
    if (pL + _ovt > z - pH) return s * _huge * _huge;
  } else if ((j & 0x7fffffff) >= 0x4090cc00) {
    if (((_u32(j) - 0xc090cc00) | _u32(i0)) != 0) return s * _tiny * _tiny;
    if (pL <= z - pH) return s * _tiny * _tiny;
  }
  final i = j & 0x7fffffff;
  k = (i >> 20) - 0x3ff;
  var n = 0;
  if (i > 0x3fe00000) {
    n = _i32(j + (0x00100000 >> (k + 1)));
    k = ((n & 0x7fffffff) >> 20) - 0x3ff;
    final t = _fromWords(n & ~(0x000fffff >> k), 0);
    n = ((n & 0x000fffff) | 0x00100000) >> (20 - k);
    if (j < 0) n = -n;
    pH -= t;
  }
  final t = _withLo(pL + pH, 0);
  final u = t * _lg2H;
  final v = (pL - (t - pH)) * _lg2c + t * _lg2L;
  z = u + v;
  final w = v - (z - u);
  final tt = z * z;
  final t1b = z - tt * (_p1 + tt * (_p2 + tt * (_p3 + tt * (_p4 + tt * _p5))));
  final r = (z * t1b) / (t1b - 2.0) - (w + z * w);
  z = 1.0 - (r - z);
  j = _i32(_hi(z));
  j = _i32(j + (n << 20));
  if ((j >> 20) <= 0) {
    z = scalbn(z, n);
  } else {
    z = _withHi(z, j);
  }
  return s * z;
}

/// dart:math's `pow` on doubles (the VM's fast paths: native/mixer's
/// `dpow`), with libm's pow behind them.
double dpow(double b, double e) {
  if (e == 0.0) return 1.0;
  if (!e.isNaN) {
    if (e == 1.0) return b;
    if (e == 2.0) return b * b;
    if (e == 3.0) return b * b * b;
  }
  if (b.isNaN) return double.nan;
  if (b == 1.0) return 1.0;
  if (e.isNaN) return double.nan;
  if (b != double.negativeInfinity && e == 0.5) {
    if (b == 0.0) return 0.0;
    return math.sqrt(b);
  }
  return pow(b, e);
}

// ------------------------------------------------------------ atan / atan2

const _atanHi = [
  4.63647609000806093515e-01,
  7.85398163397448278999e-01,
  9.82793723247329054082e-01,
  1.57079632679489655800e+00,
];
const _atanLo = [
  2.26987774529616870924e-17,
  3.06161699786838301793e-17,
  1.39033110312309984516e-17,
  6.12323399573676603587e-17,
];
const _at = [
  3.33333333333329318027e-01,
  -1.99999999998764832476e-01,
  1.42857142725034663711e-01,
  -1.11111104054623557880e-01,
  9.09088713343650656196e-02,
  -7.69187620504482999495e-02,
  6.66107313738753120669e-02,
  -5.83357013379057348645e-02,
  4.97687799461593236017e-02,
  -3.65315727442169155270e-02,
  1.62858201153657823623e-02,
];

/// libm's atan.
double atan(double x) {
  var ix = _hi(x);
  final sign = ix >> 31;
  ix &= 0x7fffffff;
  if (ix >= 0x44100000) {
    if (x.isNaN) return x;
    final z = _atanHi[3] + _fromWords(0x03800000, 0);
    return sign != 0 ? -z : z;
  }
  int id;
  if (ix < 0x3fdc0000) {
    if (ix < 0x3e400000) return x;
    id = -1;
  } else {
    x = x.abs();
    if (ix < 0x3ff30000) {
      if (ix < 0x3fe60000) {
        x = (2.0 * x - 1.0) / (2.0 + x);
        id = 0;
      } else {
        x = (x - 1.0) / (x + 1.0);
        id = 1;
      }
    } else if (ix < 0x40038000) {
      x = (x - 1.5) / (1.0 + 1.5 * x);
      id = 2;
    } else {
      x = -1.0 / x;
      id = 3;
    }
  }
  final z = x * x;
  final w = z * z;
  final s1 =
      z *
      (_at[0] +
          w *
              (_at[2] +
                  w * (_at[4] + w * (_at[6] + w * (_at[8] + w * _at[10])))));
  final s2 =
      w * (_at[1] + w * (_at[3] + w * (_at[5] + w * (_at[7] + w * _at[9]))));
  if (id < 0) return x - x * (s1 + s2);
  final r = _atanHi[id] - (x * (s1 + s2) - _atanLo[id] - x);
  return sign != 0 ? -r : r;
}

const _pi = 3.1415926535897931160E+00;
const _piLo = 1.2246467991473531772E-16;

/// libm's atan2.
double atan2(double y, double x) {
  if (x.isNaN || y.isNaN) return x + y;
  var ix = _hi(x);
  final lx = _lo(x);
  var iy = _hi(y);
  final ly = _lo(y);
  if ((_u32(ix - 0x3ff00000) | lx) == 0) return atan(y);
  final m = ((iy >> 31) & 1) | ((ix >> 30) & 2);
  ix &= 0x7fffffff;
  iy &= 0x7fffffff;
  if ((iy | ly) == 0) {
    switch (m) {
      case 0:
      case 1:
        return y;
      case 2:
        return _pi;
      default:
        return -_pi;
    }
  }
  if ((ix | lx) == 0) return m & 1 != 0 ? -_pi / 2.0 : _pi / 2.0;
  if (ix == 0x7ff00000) {
    if (iy == 0x7ff00000) {
      switch (m) {
        case 0:
          return _pi / 4.0;
        case 1:
          return -_pi / 4.0;
        case 2:
          return 3.0 * _pi / 4.0;
        default:
          return -3.0 * _pi / 4.0;
      }
    } else {
      switch (m) {
        case 0:
          return 0.0;
        case 1:
          return -0.0;
        case 2:
          return _pi;
        default:
          return -_pi;
      }
    }
  }
  if (_u32(ix + (64 << 20)) < iy || iy == 0x7ff00000) {
    return m & 1 != 0 ? -_pi / 2.0 : _pi / 2.0;
  }
  final z = (m & 2 != 0) && _u32(iy + (64 << 20)) < ix
      ? 0.0
      : atan((y / x).abs());
  switch (m) {
    case 0:
      return z;
    case 1:
      return -z;
    case 2:
      return _pi - (z - _piLo);
    default:
      return (z - _piLo) - _pi;
  }
}

// ---------------------------------------------------------------------- tan

const _tanT = [
  3.33333333333334091986e-01,
  1.33333333333201242699e-01,
  5.39682539762260521377e-02,
  2.18694882948595424599e-02,
  8.86323982359930005737e-03,
  3.59207910759131235356e-03,
  1.45620945432529025516e-03,
  5.88041240820264096874e-04,
  2.46463134818469906812e-04,
  7.81794442939557092300e-05,
  7.14072491382608190305e-05,
  -1.85586374855275456654e-05,
  2.59073051863633712884e-05,
];
const _pio4 = 7.85398163397448278999e-01;
const _pio4Lo = 3.06161699786838301793e-17;

@pragma('vm:prefer-inline')
double _zeroLow(double x) => _withLo(x, 0);

/// libm's k_tan.
double _kTan(double x, double y, int odd) {
  final hx = _hi(x);
  final big = (hx & 0x7fffffff) >= 0x3FE59428;
  if (big) {
    if (hx >> 31 != 0) {
      x = -x;
      y = -y;
    }
    x = (_pio4 - x) + (_pio4Lo - y);
    y = 0.0;
  }
  final z = x * x;
  var w = z * z;
  var r =
      _tanT[1] +
      w *
          (_tanT[3] +
              w * (_tanT[5] + w * (_tanT[7] + w * (_tanT[9] + w * _tanT[11]))));
  var v =
      z *
      (_tanT[2] +
          w *
              (_tanT[4] +
                  w *
                      (_tanT[6] +
                          w * (_tanT[8] + w * (_tanT[10] + w * _tanT[12])))));
  var s = z * x;
  r = y + z * (s * (r + v) + y) + s * _tanT[0];
  w = x + r;
  if (big) {
    s = 1.0 - 2.0 * odd.toDouble();
    v = s - 2.0 * (x + (r - w * w / (w + s)));
    return hx >> 31 != 0 ? -v : v;
  }
  if (odd == 0) return w;
  final w0 = _zeroLow(w);
  v = r - (w0 - x);
  final a = -1.0 / w;
  final a0 = _zeroLow(a);
  return a0 + a * (1.0 + a0 * w0 + a0 * v);
}

/// libm's tan.
double tan(double x) {
  final ix = _hi(x) & 0x7fffffff;
  if (ix <= 0x3fe921fb) {
    if (ix < 0x3e400000) return x;
    return _kTan(x, 0.0, 0);
  }
  if (ix >= 0x7ff00000) return x - x;
  _remPio2(x);
  return _kTan(_y0, _y1, _n & 1);
}

// ------------------------------------------------------------- asin / acos

const _pio2Hi = 1.57079632679489655800e+00;
const _pio2Lo = 6.12323399573676603587e-17;
const _pS0 = 1.66666666666666657415e-01;
const _pS1 = -3.25565818622400915405e-01;
const _pS2 = 2.01212532134862925881e-01;
const _pS3 = -4.00555345006794114027e-02;
const _pS4 = 7.91534994289814532176e-04;
const _pS5 = 3.47933107596021167570e-05;
const _qS1 = -2.40339491173441421878e+00;
const _qS2 = 2.02094576023350569471e+00;
const _qS3 = -6.88283971605453293030e-01;
const _qS4 = 7.70381505559019352791e-02;

/// 0x1p-120.
final _x1p120neg = _fromWords(0x38700000, 0);

double _asinR(double z) {
  final p =
      z * (_pS0 + z * (_pS1 + z * (_pS2 + z * (_pS3 + z * (_pS4 + z * _pS5)))));
  final q = 1.0 + z * (_qS1 + z * (_qS2 + z * (_qS3 + z * _qS4)));
  return p / q;
}

/// libm's asin.
double asin(double x) {
  final hx = _hi(x);
  final ix = hx & 0x7fffffff;
  if (ix >= 0x3ff00000) {
    if ((_u32(ix - 0x3ff00000) | _lo(x)) == 0) return x * _pio2Hi + _x1p120neg;
    return 0.0 / (x - x);
  }
  if (ix < 0x3fe00000) {
    if (ix >= 0x00100000 && ix < 0x3e500000) return x;
    return x + x * _asinR(x * x);
  }
  final z = (1.0 - x.abs()) * 0.5;
  final s = math.sqrt(z);
  final r = _asinR(z);
  if (ix >= 0x3fef3333) {
    x = _pio2Hi - (2.0 * (s + s * r) - _pio2Lo);
  } else {
    final f = _zeroLow(s);
    final c = (z - f * f) / (s + f);
    x =
        0.5 * _pio2Hi -
        (2.0 * s * r - (_pio2Lo - 2.0 * c) - (0.5 * _pio2Hi - 2.0 * f));
  }
  return hx >> 31 != 0 ? -x : x;
}

/// libm's acos.
double acos(double x) {
  final hx = _hi(x);
  final ix = hx & 0x7fffffff;
  if (ix >= 0x3ff00000) {
    if ((_u32(ix - 0x3ff00000) | _lo(x)) == 0) {
      if (hx >> 31 != 0) return 2.0 * _pio2Hi + _x1p120neg;
      return 0.0;
    }
    return 0.0 / (x - x);
  }
  if (ix < 0x3fe00000) {
    if (ix <= 0x3c600000) return _pio2Hi + _x1p120neg;
    return _pio2Hi - (x - (_pio2Lo - x * _asinR(x * x)));
  }
  if (hx >> 31 != 0) {
    final z = (1.0 + x) * 0.5;
    final s = math.sqrt(z);
    final w = _asinR(z) * s - _pio2Lo;
    return 2.0 * (_pio2Hi - (s + w));
  }
  final z = (1.0 - x) * 0.5;
  final s = math.sqrt(z);
  final df = _zeroLow(s);
  final c = (z - df * df) / (s + df);
  final w = _asinR(z) * s + c;
  return 2.0 * (df + w);
}
