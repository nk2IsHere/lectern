// The number functions of the profiles' callers, with the profile as the
// argument: forwards to the configuration of the profile.

import 'package:mcsm_math/ucrt.dart' as ucrt;

import 'config.dart';
import 'crt_ucrt.dart';
import 'number.dart';
import 'profile.dart';
import 'vm.dart' show TM, arithSingle;

/// `lua_number2str`: C `"%.14g"` in the C runtime of [p].
String numberToString(double n, LuaProfile p) => p.runtime.numberToString(n);

/// The text the C runtime of [p] prints for inf/NaN, or null for finite
/// values.
String? nonFiniteText(double v, LuaProfile p, {bool upper = false}) =>
    v.isFinite ? null : p.runtime.nonFiniteText(v, upper: upper);

/// C `%.<prec>e` without width in the C runtime of [p].
String cFormatE(
  double v,
  int prec,
  LuaProfile p, {
  bool upper = false,
  bool alt = false,
  bool plus = false,
  bool space = false,
}) => p.runtime.formatE(
  v,
  prec,
  upper: upper,
  alt: alt,
  plus: plus,
  space: space,
);

/// C `%.<prec>f` without width in the C runtime of [p].
String cFormatF(
  double v,
  int prec,
  LuaProfile p, {
  bool alt = false,
  bool plus = false,
  bool space = false,
  bool upper = false,
}) => p.runtime.formatF(
  v,
  prec,
  alt: alt,
  plus: plus,
  space: space,
  upper: upper,
);

/// C `%.<prec>g` without width in the C runtime of [p].
String cFormatG(
  double v,
  int prec,
  LuaProfile p, {
  bool upper = false,
  bool alt = false,
  bool plus = false,
  bool space = false,
}) => p.runtime.formatG(
  v,
  prec,
  upper: upper,
  alt: alt,
  plus: plus,
  space: space,
);

/// The UCRT's `%a` (formats/s2/lua.md, "Number text").
String cFormatA(
  double v,
  int prec,
  LuaProfile p, {
  bool upper = false,
  bool alt = false,
}) => const UcrtRuntime().formatA(v, prec, upper: upper, alt: alt);

/// `luaO_str2d` of the exes: a float32 value, or null.
double? stringToNumber(String s) => parseLuaNumber(s, LuaNumberMode.float32);

/// `lua_number2int` as the exe's `_ftol2` gives it: truncation, and
/// 0x80000000 outside int32 or for NaN.
int numberToInt(double n, LuaProfile p) => luaToInt32(n);

/// `lua_tointeger`'s `lua_Integer` for [p] (formats/s2/lua.md, "Build").
int numberToInteger(double n, LuaProfile p) => luaToInteger(n, p.integer64);

/// `luaL_checkint`: `(int)` of the `lua_Integer` of [p].
int numberToCInt(double n, LuaProfile p) => luaToCInt(n, p.integer64);

/// `luaO_arith` on numbers in the x64 build, [event] counted from `__add`
/// (formats/s2/lua.md, "Arithmetic").
double arithX64(int event, double a, double b) =>
    arithSingle(event + TM.add, a, b, const UcrtRuntime());

/// `luai_nummod` in the x64 build.
double luaModF32(double a, double b) => luaModSingle(a, b);

/// `luai_numpow` in the x64 build: the CRT's `powf`.
double luaPowF32(double a, double b) => ucrt.powf(a, b);

/// `tonumber(s, base)`'s digit loop in the x64 build (formats/s2/lua.md,
/// "Strings to numbers").
double baseStepF32(double n, int base, int digit) =>
    baseStep(n, base, digit, LuaNumberMode.float32Single);
