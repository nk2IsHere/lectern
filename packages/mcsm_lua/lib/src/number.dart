// Ported from Lua 5.2.3 lobject.c (luaO_str2d, lua_strx2number) and the
// luaconf.h/llimits.h number macros (MIT; see LICENSE-lua). Numbers are
// float32 as in GameApp.exe (docs/formats/lua-runtime.md).

import 'dart:typed_data';

import 'package:prismarine_math/libm.dart' as libm;
import 'profile.dart';

final _f32 = Float32List(1);
final _bits = ByteData(8);

/// The NaN that invalid operations produce on x86 (sign set, quiet), which
/// the exe prints as `-1.#IND`. Every NaN result is canonicalised to it.
final double luaNaN = (ByteData(
  8,
)..setUint64(0, 0xFFF8000000000000)).getFloat64(0);

/// Rounds [x] to the nearest float32 (as storing a C `float`). Inlined: a
/// call takes its argument boxed in the player's AOT build (some call site
/// keeps the parameter boxed), so each call outside an inline allocated a
/// double (512 bytes a Quat.rotate; perf).
@pragma('vm:prefer-inline')
double f32(double x) {
  _f32[0] = x;
  final r = _f32[0];
  return r.isNaN ? luaNaN : r;
}

/// `luai_nummod` as GameApp.exe computes it (x87 at 53-bit precision; the D3D9
/// device is created with D3DCREATE_FPU_PRESERVE): a/b in double, `floor`
/// stored as float, the product and difference in double, stored as float.
/// The reference oracle is built with the same definition.
double luaMod(double a, double b) => f32(a - f32((a / b).floorToDouble()) * b);

/// `luai_numpow`: double `pow`, stored to float.
double luaPow(double a, double b) => f32(libm.dpow(a, b));

bool _signBit(double v) {
  _bits.setFloat64(0, v);
  return _bits.getUint8(0) & 0x80 != 0;
}

/// `lua_number2str`: C `"%.14g"` of the float widened to double.
String numberToString(double n, LuaProfile p) {
  if (n == n.truncateToDouble() && n.abs() < 1e14) {
    if (n == 0) return _signBit(n) ? '-0' : '0';
    return n.toInt().toString();
  }
  return cFormatG(n, 14, p);
}

/// The old MSVC CRT formats inf/NaN as the digit string "1#INF" (or "1#IND",
/// "1#QNAN") with the usual precision and half-up rounding on characters:
/// `%f` of inf is `1.#INF00`, `%.2f` is `1.#J`. INFERRED from that CRT's
/// documented behaviour; the 3-digit exponent template is traced.
String _msvcSpecial(double v, int prec, bool alt) {
  final neg = _signBit(v);
  final body = v.isInfinite ? '#INF' : (neg ? '#IND' : '#QNAN');
  var lead = 0x31; // '1'
  final digits = body.padRight(prec + 1, '0').codeUnits.toList();
  final frac = digits.sublist(0, prec);
  if (digits[prec] >= 0x35) {
    if (prec == 0) {
      lead++;
    } else {
      frac[prec - 1]++;
    }
  }
  final sign = neg ? '-' : '';
  final f = prec > 0 || alt ? '.${String.fromCharCodes(frac)}' : '';
  return '$sign${String.fromCharCode(lead)}$f';
}

/// The text the CRT prints for inf/NaN, or null for finite values.
String? nonFiniteText(double v, LuaProfile p, {bool upper = false}) {
  if (v.isFinite) return null;
  final neg = _signBit(v);
  String s;
  switch (p.crt) {
    case LuaCrt.msvcrt:
      s = v.isNaN
          ? (neg ? '-1.#IND' : '1.#QNAN')
          : (neg ? '-1.#INF' : '1.#INF');
    case LuaCrt.ucrt:
      // The UCRT names the x86 default NaN (sign set, quiet bit only)
      // "indeterminate" (formats/s2/lua.md, "Number text").
      _bits.setFloat64(0, v);
      final ind = (_bits.getUint64(0) & 0xFFFFFFFFFFFFF) == 0x8000000000000;
      s = v.isNaN
          ? (neg ? (ind ? '-nan(ind)' : '-nan') : 'nan')
          : (neg ? '-inf' : 'inf');
      if (upper) s = s.toUpperCase();
    case LuaCrt.libc:
      s = v.isNaN ? (neg ? '-nan' : 'nan') : (neg ? '-inf' : 'inf');
      if (upper) s = s.toUpperCase();
  }
  return s;
}

/// The UCRT's `#` flag at precision 0: a decimal point after the first
/// character and the digits that follow it, also in inf/NaN text and after
/// a minus sign (`i.nf`, `-.inf`; formats/s2/lua.md, "Number text").
String ucrtForcePoint(String s) {
  var i = 1;
  while (i < s.length && _isDigit(s.codeUnitAt(i))) {
    i++;
  }
  if (i < s.length && (s.codeUnitAt(i) | 0x20) == 0x78) i += 2;
  return '${s.substring(0, i)}.${s.substring(i)}';
}

/// The exact decimal digits of a finite non-zero [v]: value =
/// 0.`digits` × 10^`point` (no leading or trailing zeros in `digits`).
(String, int) _exactDigits(double v) {
  _bits.setFloat64(0, v.abs());
  final bits = _bits.getUint64(0);
  final exp = (bits >> 52) & 0x7FF;
  var mant = bits & 0xFFFFFFFFFFFFF;
  int e;
  if (exp == 0) {
    e = -1074;
  } else {
    mant |= 1 << 52;
    e = exp - 1075;
  }
  while (mant & 1 == 0 && e < 0) {
    mant >>= 1;
    e++;
  }
  String d;
  int point;
  if (e >= 0) {
    d = (BigInt.from(mant) << e).toString();
    point = d.length;
  } else {
    d = (BigInt.from(mant) * BigInt.from(5).pow(-e)).toString();
    point = d.length + e;
  }
  var end = d.length;
  while (end > 1 && d.codeUnitAt(end - 1) == 0x30) {
    end--;
  }
  return (d.substring(0, end), point);
}

/// Keeps the first [keep] digits of [d] (may be ≤ 0), rounding the rest:
/// half-even on the exact value (macOS libc), or half-up on the digit
/// string (old MSVC CRT). Returns the kept digits and 1 if a carry added a
/// leading digit.
(String, int) _roundAt(String d, int keep, bool halfEven) {
  if (keep >= d.length) return (d, 0);
  bool up;
  if (keep < 0) {
    up = false;
  } else {
    final c = d.codeUnitAt(keep) - 0x30;
    if (c != 5) {
      up = c > 5;
    } else if (!halfEven) {
      up = true;
    } else {
      var rest = false;
      for (var i = keep + 1; i < d.length; i++) {
        if (d.codeUnitAt(i) != 0x30) {
          rest = true;
          break;
        }
      }
      up = rest || (keep > 0 && (d.codeUnitAt(keep - 1) - 0x30).isOdd);
    }
  }
  final kept = keep <= 0 ? '' : d.substring(0, keep);
  if (!up) return (kept, 0);
  if (kept.isEmpty) return ('1', 1);
  final cs = kept.codeUnits.toList();
  var i = cs.length - 1;
  while (i >= 0 && cs[i] == 0x39) {
    cs[i] = 0x30;
    i--;
  }
  if (i < 0) return ('1${String.fromCharCodes(cs)}', 1);
  cs[i]++;
  return (String.fromCharCodes(cs), 0);
}

/// The digits the CRT works from: exact for macOS libc and the UCRT; for the
/// old MSVC CRT 17 significant digits (rounded half-up) followed by zeros.
/// INFERRED from that CRT's documented behaviour (pre-VS2015 printf), not
/// traced in GameApp.exe; the UCRT's are checked against Minecraft2.exe
/// (formats/s2/lua.md, "Number text").
(String, int) _crtDigits(double v, LuaProfile p) {
  var (d, point) = _exactDigits(v);
  if (p.crt == LuaCrt.msvcrt && d.length > 17) {
    final (r, carry) = _roundAt(d, 17, false);
    d = r;
    point += carry;
    var end = d.length;
    while (end > 1 && d.codeUnitAt(end - 1) == 0x30) {
      end--;
    }
    d = d.substring(0, end);
  }
  return (d, point);
}

String _sign(double v, bool plus, bool space) => _signBit(v)
    ? '-'
    : plus
    ? '+'
    : space
    ? ' '
    : '';

/// C `%.<prec>e` (without width): mantissa and an exponent of at least two
/// digits.
String cFormatE(
  double v,
  int prec,
  LuaProfile p, {
  bool upper = false,
  bool alt = false,
  bool plus = false,
  bool space = false,
}) {
  if (!v.isFinite && p.crt == LuaCrt.msvcrt) {
    return '${_msvcSpecial(v, prec, alt)}${upper ? 'E' : 'e'}+000';
  }
  final nf = nonFiniteText(v, p, upper: upper);
  if (nf != null) return nf;
  String r;
  int x;
  if (v == 0) {
    r = '';
    x = 0;
  } else {
    final (d, point) = _crtDigits(v, p);
    final (rr, carry) = _roundAt(d, prec + 1, p.crt == LuaCrt.libc);
    r = carry == 1 ? rr.substring(0, prec + 1) : rr;
    x = point - 1 + carry;
  }
  r = r.padRight(prec + 1, '0');
  final mant = prec > 0 || alt ? '${r[0]}.${r.substring(1)}' : r[0];
  // The exe's old MSVC CRT writes at least 3 exponent digits (see
  // formats/telltale/lua-runtime.md, "The C runtime's text").
  final ex = x.abs().toString().padLeft(p.crt == LuaCrt.msvcrt ? 3 : 2, '0');
  return '${_sign(v, plus, space)}$mant${upper ? 'E' : 'e'}${x < 0 ? '-' : '+'}$ex';
}

/// C `%.<prec>f` (without width).
String cFormatF(
  double v,
  int prec,
  LuaProfile p, {
  bool alt = false,
  bool plus = false,
  bool space = false,
  bool upper = false,
}) {
  if (!v.isFinite && p.crt == LuaCrt.msvcrt) return _msvcSpecial(v, prec, alt);
  final nf = nonFiniteText(v, p, upper: upper);
  if (nf != null) return nf;
  String s; // the digits of round(|v| × 10^prec), with `point` integer digits
  int point;
  if (v == 0) {
    s = '';
    point = 0;
  } else {
    final (d, pt) = _crtDigits(v, p);
    final (r, carry) = _roundAt(d, pt + prec, p.crt == LuaCrt.libc);
    s = r;
    point = pt + carry;
  }
  final total = point + prec;
  if (total > 0) s = s.padRight(total, '0');
  String ip, fp;
  if (point > 0) {
    ip = s.substring(0, point);
    fp = s.substring(point);
  } else {
    ip = '0';
    fp = ('0' * -point + s);
    fp = fp.length > prec ? fp.substring(0, prec) : fp.padRight(prec, '0');
  }
  final frac = prec > 0 || alt ? '.$fp' : '';
  return '${_sign(v, plus, space)}$ip$frac';
}

/// C `%.<prec>g` (without width).
String cFormatG(
  double v,
  int prec,
  LuaProfile p, {
  bool upper = false,
  bool alt = false,
  bool plus = false,
  bool space = false,
}) {
  final pp = prec == 0 ? 1 : prec;
  if (!v.isFinite && p.crt == LuaCrt.msvcrt) {
    // %g of a special value takes the %f form (exponent 0), then drops
    // trailing zeros as usual.
    var s = _msvcSpecial(v, pp - 1, alt);
    if (!alt && s.contains('.')) {
      var end = s.length;
      while (s.codeUnitAt(end - 1) == 0x30) {
        end--;
      }
      if (s.codeUnitAt(end - 1) == 0x2E) end--;
      s = s.substring(0, end);
    }
    return s;
  }
  final nf = nonFiniteText(v, p, upper: upper);
  if (nf != null) return nf;
  int x;
  if (v == 0) {
    // The UCRT takes zero's decimal point as 0, so its exponent is -1 and
    // `%#g` keeps P zeros after the point (formats/s2/lua.md).
    x = p.crt == LuaCrt.ucrt ? -1 : 0;
  } else {
    final (d, point) = _crtDigits(v, p);
    final (_, carry) = _roundAt(d, pp, p.crt == LuaCrt.libc);
    x = point - 1 + carry;
  }
  String s;
  if (pp > x && x >= -4) {
    s = cFormatF(v, pp - 1 - x, p, alt: alt, plus: plus, space: space);
    if (!alt && s.contains('.')) {
      var end = s.length;
      while (s.codeUnitAt(end - 1) == 0x30) {
        end--;
      }
      if (s.codeUnitAt(end - 1) == 0x2E) end--;
      s = s.substring(0, end);
    }
  } else {
    s = cFormatE(
      v,
      pp - 1,
      p,
      upper: upper,
      alt: alt,
      plus: plus,
      space: space,
    );
    if (!alt) {
      final ei = s.indexOf(upper ? 'E' : 'e');
      var m = s.substring(0, ei);
      if (m.contains('.')) {
        var end = m.length;
        while (m.codeUnitAt(end - 1) == 0x30) {
          end--;
        }
        if (m.codeUnitAt(end - 1) == 0x2E) end--;
        m = m.substring(0, end);
      }
      s = m + s.substring(ei);
    }
  }
  return s;
}

/// Lua's `lisspace` (C locale).
bool luaIsSpace(int c) => c == 0x20 || (c >= 0x09 && c <= 0x0D);
bool _isDigit(int c) => c >= 0x30 && c <= 0x39;

int _hexValue(int c) {
  if (_isDigit(c)) return c - 0x30;
  return (c | 0x20) - 0x61 + 10;
}

bool _isHex(int c) => _isDigit(c) || ((c | 0x20) >= 0x61 && (c | 0x20) <= 0x66);

/// `luaO_str2d`: [s] as a number, or null unless all of it (surrounding
/// spaces allowed) is one. The result is a float32 value.
double? stringToNumber(String s) {
  if (s.contains('n') || s.contains('N')) return null;
  final len = s.length;
  var i = 0;
  double r;
  int end;
  if (s.contains('x') || s.contains('X')) {
    // lua_strx2number: hexadecimal, accumulated in lua_Number (float).
    while (i < len && luaIsSpace(s.codeUnitAt(i))) {
      i++;
    }
    var neg = false;
    if (i < len && s.codeUnitAt(i) == 0x2D) {
      neg = true;
      i++;
    } else if (i < len && s.codeUnitAt(i) == 0x2B) {
      i++;
    }
    if (!(i + 1 < len &&
        s.codeUnitAt(i) == 0x30 &&
        (s.codeUnitAt(i + 1) | 0x20) == 0x78)) {
      return null;
    }
    i += 2;
    var acc = 0.0;
    var nInt = 0, e = 0;
    while (i < len && _isHex(s.codeUnitAt(i))) {
      acc = f32(acc * 16 + _hexValue(s.codeUnitAt(i)));
      nInt++;
      i++;
    }
    if (i < len && s.codeUnitAt(i) == 0x2E) {
      i++;
      while (i < len && _isHex(s.codeUnitAt(i))) {
        acc = f32(acc * 16 + _hexValue(s.codeUnitAt(i)));
        e++;
        i++;
      }
    }
    if (nInt == 0 && e == 0) return null;
    e *= -4;
    end = i;
    if (i < len && (s.codeUnitAt(i) | 0x20) == 0x70) {
      var j = i + 1;
      var neg1 = false;
      if (j < len && s.codeUnitAt(j) == 0x2D) {
        neg1 = true;
        j++;
      } else if (j < len && s.codeUnitAt(j) == 0x2B) {
        j++;
      }
      if (j < len && _isDigit(s.codeUnitAt(j))) {
        var exp1 = 0;
        while (j < len && _isDigit(s.codeUnitAt(j))) {
          exp1 = exp1 * 10 + s.codeUnitAt(j) - 0x30;
          j++;
        }
        e += neg1 ? -exp1 : exp1;
        end = j;
      }
    }
    if (neg) acc = -acc;
    r = f32(acc * libm.dpow(2.0, e.toDouble()));
  } else {
    // strtod, decimal.
    while (i < len && luaIsSpace(s.codeUnitAt(i))) {
      i++;
    }
    final start = i;
    if (i < len && (s.codeUnitAt(i) == 0x2D || s.codeUnitAt(i) == 0x2B)) i++;
    var digits = 0;
    while (i < len && _isDigit(s.codeUnitAt(i))) {
      i++;
      digits++;
    }
    if (i < len && s.codeUnitAt(i) == 0x2E) {
      i++;
      while (i < len && _isDigit(s.codeUnitAt(i))) {
        i++;
        digits++;
      }
    }
    if (digits == 0) return null;
    if (i < len && (s.codeUnitAt(i) | 0x20) == 0x65) {
      var j = i + 1;
      if (j < len && (s.codeUnitAt(j) == 0x2D || s.codeUnitAt(j) == 0x2B)) j++;
      if (j < len && _isDigit(s.codeUnitAt(j))) {
        while (j < len && _isDigit(s.codeUnitAt(j))) {
          j++;
        }
        i = j;
      }
    }
    end = i;
    var tok = s.substring(start, end);
    if (tok.endsWith('.')) tok = '${tok}0';
    if (tok.startsWith('.') || tok.startsWith('-.') || tok.startsWith('+.')) {
      tok = tok.replaceFirst('.', '0.');
    }
    r = f32(double.parse(tok));
  }
  while (end < len && luaIsSpace(s.codeUnitAt(end))) {
    end++;
  }
  return end == len ? r : null;
}

/// `lua_number2int` / `lua_number2integer`: truncation; outside int32 (or
/// NaN) 0x80000000, as the exe's `_ftol2` gives. The reference oracle and
/// mcsm_lua_native are built with the same definition (C leaves the case
/// undefined), so [p] doesn't change it.
int numberToInt(double n, LuaProfile p) {
  if (n.isNaN || n >= 2147483648.0 || n < -2147483648.0) return -2147483648;
  return n.truncate();
}

/// `lua_number2unsigned` (llimits.h `SUPUNSIGNED` formula, as the exe's
/// `lua_tounsignedx`; see formats/telltale/lua-runtime.md, "Number
/// conversions"): n − floor(n / 2³²) · 2³², truncated to 64 bits, low 32 bits
/// kept.
int numberToUnsigned(double n) {
  if (!n.isFinite) return 0;
  final r = n - (n / 4294967296.0).floorToDouble() * 4294967296.0;
  return r.truncate() & 0xFFFFFFFF;
}

/// C `frexp`: (m, e) with [x] = m·2^e and 0.5 ≤ |m| < 1 (m = x for 0,
/// inf and NaN, with e = 0).
@pragma('vm:prefer-inline')
(double, int) frexp(double x) {
  if (x == 0 || !x.isFinite) return (x, 0);
  // The double's bits through one shared 8-byte buffer (perf: a ByteData
  // per call; Lua hashes every number key with it).
  _frexpF[0] = x;
  final bits = _frexpBits[0];
  final exp = (bits >> 52) & 0x7FF;
  if (exp == 0) return _frexpSubnormal(x);
  _frexpBits[0] = (bits & ~(0x7FF << 52)) | (1022 << 52);
  return (_frexpF[0], exp - 1022);
}

(double, int) _frexpSubnormal(double x) {
  final (m, e) = frexp(x * 18014398509481984.0); // 2^54
  return (m, e - 54);
}

final _frexpF = Float64List(1);
final _frexpBits = Int64List.view(_frexpF.buffer);
