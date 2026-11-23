// The static VS2015 UCRT under Minecraft2.exe's Lua (docs/formats/s2/lua.md,
// "Number text", "os").

import 'dart:typed_data';

import 'package:mcsm_math/ucrt.dart' as ucrt;
import 'package:prismarine_lua/prismarine_lua.dart';

import 'crt_msvc.dart' show msvcLong, msvcPointer, msvcULong;

final _bits = ByteData(8);

bool _signBit(double v) {
  _bits.setFloat64(0, v);
  return _bits.getUint8(0) & 0x80 != 0;
}

bool _isDigit(int c) => c >= 0x30 && c <= 0x39;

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

/// Minecraft2.exe's static VS2015 UCRT: exact digits rounded half up,
/// two-digit exponents, `inf`, `nan` and `-nan(ind)`, `%a`, a 32-bit `long`,
/// `%016X` pointers, the ANSI strftime conversions, its `gmtime` and its
/// `powf`.
class UcrtRuntime extends LuaCRuntime {
  const UcrtRuntime();

  @override
  bool get halfEven => false;

  // The UCRT takes zero's decimal point as 0, so its exponent is -1 and
  // `%#g` keeps P zeros after the point (formats/s2/lua.md).
  @override
  int get zeroExponent => -1;

  @override
  String nonFiniteText(double v, {bool upper = false}) {
    final neg = _signBit(v);
    // The UCRT names the x86 default NaN (sign set, quiet bit only)
    // "indeterminate" (formats/s2/lua.md, "Number text").
    _bits.setFloat64(0, v);
    final ind = (_bits.getUint64(0) & 0xFFFFFFFFFFFFF) == 0x8000000000000;
    final s = v.isNaN
        ? (neg ? (ind ? '-nan(ind)' : '-nan') : 'nan')
        : (neg ? '-inf' : 'inf');
    return upper ? s.toUpperCase() : s;
  }

  @override
  String pointNonFinite(String s) => ucrtForcePoint(s);

  @override
  bool get hexFloat => true;

  @override
  bool get zeroPadsNonFinite => true;

  /// The UCRT's `%a`: the value as a double, `0x1.` and 13 hex digits by
  /// default, the exponent in decimal with its sign. A shorter precision
  /// rounds up only when the first dropped hex digit is above 8, and a carry
  /// shows as a leading `2` (`0x2.0p+0`) (formats/s2/lua.md, "Number text").
  @override
  String formatA(double v, int prec, {bool upper = false, bool alt = false}) {
    if (!v.isFinite) {
      final nf = nonFiniteText(v, upper: upper);
      if (!alt || prec != 0) return nf;
      // `%#.0a` of inf and NaN: the point after the first character, or
      // after a `0x` that only negative values get.
      return nf.startsWith('-')
          ? '-${upper ? '0X' : '0x'}.${nf.substring(1)}'
          : ucrtForcePoint(nf);
    }
    _bits.setFloat64(0, v.abs());
    final raw = _bits.getUint64(0);
    final exp = (raw >> 52) & 0x7FF;
    final mant = raw & 0xFFFFFFFFFFFFF;
    var lead = exp == 0 ? 0 : 1;
    // Floats widened to double are never subnormal; zero prints p+0.
    final e = v == 0 ? 0 : exp - 1023;
    final digits = prec < 0 ? 13 : prec;
    String frac;
    if (digits >= 13) {
      frac = mant.toRadixString(16).padLeft(13, '0').padRight(digits, '0');
    } else {
      final drop = 13 - digits;
      final next = (mant >> (4 * (drop - 1))) & 0xF;
      var kept = mant >> (4 * drop);
      if (next > 8) {
        kept++;
        if (kept >> (4 * digits) != 0) {
          kept &= (1 << (4 * digits)) - 1;
          lead++;
        }
      }
      frac = digits == 0 ? '' : kept.toRadixString(16).padLeft(digits, '0');
    }
    var body =
        '0x$lead${frac.isEmpty ? '' : '.$frac'}p${e < 0 ? '-' : '+'}'
        '${e.abs()}';
    if (alt && digits == 0) body = ucrtForcePoint(body);
    if (upper) body = body.toUpperCase();
    return _signBit(v) ? '-$body' : body;
  }

  @override
  int toLong(double n) => msvcLong(n);

  @override
  double toULong(double n) => msvcULong(n);

  @override
  String pointerText(int id) => msvcPointer(id, 16);

  @override
  bool get posixDate => false;

  @override
  bool get gmtimeFloors => true;

  // The UCRT's gmtime refuses times before -12 h or after its
  // _MAX__TIME64_T (3001-01-01 07:59:59) + 13 h: os.date gives nil
  // (formats/s2/lua.md, "os").
  @override
  bool gmtimeAccepts(int t) => t >= -43200 && t <= 32535244799 + 46800;

  @override
  double powf(double a, double b) => ucrt.powf(a, b);
}
