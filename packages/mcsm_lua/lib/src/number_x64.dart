// Number conversions of the x64 build (LuaProfile.minecraft2): its 64-bit
// lua_Integer, float `%`, the UCRT's `%a` and the float-accumulating
// `tonumber(s, base)` (docs/formats/s2/lua.md).

import 'dart:typed_data';

import 'package:mcsm_math/ucrt.dart' as ucrt;

import 'number.dart';
import 'profile.dart';

final _bits = ByteData(8);

/// `lua_tointeger`'s `lua_Integer` for [p]: the x64 build truncates to 64
/// bits (`cvttss2si`), NaN and values outside int64 giving int64's minimum
/// (formats/s2/lua.md, "Build"); the 32-bit builds keep [numberToInt].
int numberToInteger(double n, LuaProfile p) {
  if (!p.x64) return numberToInt(n, p);
  if (n.isNaN || n >= 9223372036854775808.0 || n < -9223372036854775808.0) {
    return -0x8000000000000000;
  }
  return n.truncate();
}

/// `luaL_checkint`: `(int)` of the `lua_Integer`, so the x64 build keeps
/// its low 32 bits (`(int)(2^32 + 5)` is 5) where the 32-bit builds already
/// saturated to 0x80000000.
int numberToCInt(double n, LuaProfile p) =>
    p.x64 ? numberToInteger(n, p).toSigned(32) : numberToInt(n, p);

/// `lua_pushinteger` of a 64-bit value: `cvtsi2ss`, one rounding to float
/// (a double in between would round twice above 2^53).
double int64ToF32(int v) {
  if (v == -0x8000000000000000) return -9223372036854775808.0;
  final m = v.abs();
  if (m < 0x20000000000000) return f32(v.toDouble());
  final shift = m.bitLength - 24;
  final dropped = m & ((1 << shift) - 1);
  final half = 1 << (shift - 1);
  var keep = m >> shift;
  if (dropped > half || (dropped == half && keep.isOdd)) keep++;
  final r = keep.toDouble() * (1 << shift).toDouble();
  return v < 0 ? -r : r;
}

/// A NaN result of an SSE operation on [a] and [b]: the first NaN operand,
/// quieted, else the x86 default NaN (an ARM host would give a positive
/// one) (formats/s2/lua.md, "Arithmetic").
double nanResult(double a, double b) => a.isNaN
    ? ucrt.r32(a)
    : b.isNaN
    ? ucrt.r32(b)
    : luaNaN;

/// `luaO_arith` on numbers in the x64 build: single operations in float
/// that pass a NaN operand on, float `%` and `powf`.
double arithX64(int event, double a, double b) {
  final r = switch (event) {
    0 => a + b,
    1 => a - b,
    2 => a * b,
    3 => a / b,
    4 => luaModF32(a, b),
    5 => luaPowF32(a, b),
    _ => -a,
  };
  if (r.isNaN) return event >= 4 ? r : nanResult(a, b);
  return ucrt.r32(r);
}

/// `luai_nummod` in the x64 build: `a - floorf(a / b) * b` with every
/// operation in float (`divss`, `floorf`, `mulss`, `subss`) (formats/s2/lua.md,
/// "Arithmetic"), where GameApp.exe's x87 code kept double intermediates.
double luaModF32(double a, double b) {
  final q = _op(a / b, a, b);
  final f = ucrt.floorf(q);
  final m = _op(f * b, f, b);
  return _op(a - m, a, m);
}

double _op(double r, double a, double b) =>
    r.isNaN ? nanResult(a, b) : ucrt.r32(r);

/// `luai_numpow` in the x64 build: the CRT's `powf`.
double luaPowF32(double a, double b) => ucrt.powf(a, b);

/// `tonumber(s, base)`'s digit loop in the x64 build: `n = n * base + d`
/// as `mulss` then `addss`, two roundings per digit (formats/s2/lua.md,
/// "Strings to numbers").
double baseStepF32(double n, int base, int digit) =>
    f32(f32(base.toDouble() * n) + digit);

bool _signBit(double v) {
  _bits.setFloat64(0, v);
  return _bits.getUint8(0) & 0x80 != 0;
}

/// The UCRT's `%a`: the value as a double, `0x1.` and 13 hex digits by
/// default, the exponent in decimal with its sign. A shorter precision
/// rounds up only when the first dropped hex digit is above 8, and a carry
/// shows as a leading `2` (`0x2.0p+0`) (formats/s2/lua.md, "Number text").
String cFormatA(
  double v,
  int prec,
  LuaProfile p, {
  bool upper = false,
  bool alt = false,
}) {
  final nf = nonFiniteText(v, p, upper: upper);
  if (nf != null) {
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
