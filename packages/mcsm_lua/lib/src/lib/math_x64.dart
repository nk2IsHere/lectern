// The math library of the x64 build (LuaProfile.minecraft2): lmathlib.c
// with `l_mathop` naming the float functions, so each call is the UCRT's
// float function on the float argument, and the engine's math.random
// and randomseed on its 64-bit lua_Integer (docs/formats/s2/lua.md, "The
// math library" and "Random numbers").

import 'package:mcsm_math/ucrt.dart' as ucrt;

import '../number.dart';
import '../number_x64.dart';
import '../state.dart';
import '../table.dart';

typedef _F1 = double Function(double);

// The CRT's results are float values already, NaNs with their own sign.
LuaCFunction _u1(_F1 f) => (L) {
  L.push(f(L.checkNumber(1)));
  return 1;
};

final double _pi = f32(3.1415926535897932384626433832795);
const _radiansPerDegree = 0.01745329238474369; // (float)(pi / 180)

// `divss` and `mulss`: a NaN operand passes on, a new NaN is x86's.
double _div(double a, double b) {
  final r = a / b;
  return r.isNaN ? nanResult(a, b) : ucrt.r32(r);
}

double _mul(double a, double b) {
  final r = a * b;
  return r.isNaN ? nanResult(a, b) : ucrt.r32(r);
}

// `fabs` in double: the sign cleared, NaN's too.
double _abs(double x) => ucrt.f64FromBits(ucrt.f64Bits(x) & 0x7FFFFFFFFFFFFFFF);

int _log(LuaThread L) {
  final x = L.checkNumber(1);
  final b = L.arg(2);
  if (b == null) {
    L.push(ucrt.logf(x));
  } else {
    final base = L.checkNumber(2);
    L.push(base == 10.0 ? ucrt.log10f(x) : _div(ucrt.logf(x), ucrt.logf(base)));
  }
  return 1;
}

int _frexp(LuaThread L) {
  final (m, e) = ucrt.frexp(L.checkNumber(1));
  L.push(ucrt.r32(m));
  L.push(e.toDouble());
  return 2;
}

int _ldexp(LuaThread L) {
  final x = L.checkNumber(1);
  final e = L.checkInt(2);
  L.push(ucrt.r32(ucrt.ldexp(x, e)));
  return 1;
}

int _modf(LuaThread L) {
  final (ip, fp) = ucrt.modff(L.checkNumber(1));
  L.push(ip);
  L.push(fp);
  return 2;
}

int _min(LuaThread L) {
  final n = L.getTop();
  var d = L.checkNumber(1);
  for (var i = 2; i <= n; i++) {
    final v = L.checkNumber(i);
    if (v < d) d = v;
  }
  L.push(d);
  return 1;
}

int _max(LuaThread L) {
  final n = L.getTop();
  var d = L.checkNumber(1);
  for (var i = 2; i <= n; i++) {
    final v = L.checkNumber(i);
    if (v > d) d = v;
  }
  L.push(d);
  return 1;
}

/// The engine's `math.random`: the xorshift generator's u32, converted to
/// float and scaled by 2^-32 with no arguments, else reduced by signed
/// 64-bit division over the 64-bit bounds (`r % n + 1`, `m + r % (n - m +
/// 1)`), pushed as a 64-bit integer.
int _random(LuaThread L) {
  final rng = L.vm.rng;
  switch (L.getTop()) {
    case 0:
      L.push(f32(int64ToF32(rng.next()) * 2.3283064365386963e-10));
    case 1:
      final n = L.checkInteger(1);
      if (n < 1) L.argError(1, 'interval is empty');
      L.push(int64ToF32(rng.next().remainder(n) + 1));
    case 2:
      final m = L.checkInteger(1);
      final n = L.checkInteger(2);
      if (m > n) L.argError(2, 'interval is empty');
      final r = rng.next();
      final d = (n - m + 1).toSigned(64);
      L.push(int64ToF32((r.remainder(d) + m).toSigned(64)));
    default:
      L.luaError('wrong number of arguments');
  }
  return 1;
}

/// The engine's `math.randomseed`: 0 resets the default state, else
/// Seed(n, 0, 0, 0) on the unsigned 32-bit argument.
int _randomseed(LuaThread L) {
  final n = L.checkUnsigned(1);
  if (n == 0) {
    L.vm.rng.reset();
  } else {
    L.vm.rng.seed(n);
  }
  return 0;
}

/// `luaopen_math` for the x64 build into [t] (`mathlib` order, then pi
/// and huge); the engine's random functions replace the stock pair at once,
/// as they are set over the same keys at boot.
LuaTable openMathX64(LuaTable t) {
  for (final (name, f) in <(String, LuaCFunction)>[
    ('abs', (L) => L.pushRet(_abs(L.checkNumber(1)))),
    ('acos', _u1((x) => ucrt.acosf(x))),
    ('asin', _u1((x) => ucrt.asinf(x))),
    (
      'atan2',
      (L) => L.pushRet(ucrt.atan2f(L.checkNumber(1), L.checkNumber(2))),
    ),
    ('atan', _u1((x) => ucrt.atanf(x))),
    ('ceil', _u1((x) => ucrt.ceilf(x))),
    ('cosh', _u1((x) => ucrt.coshf(x))),
    ('cos', _u1((x) => ucrt.cosf(x))),
    ('deg', (L) => L.pushRet(_div(L.checkNumber(1), _radiansPerDegree))),
    ('exp', _u1((x) => ucrt.expf(x))),
    ('floor', _u1((x) => ucrt.floorf(x))),
    ('fmod', (L) => L.pushRet(ucrt.fmodf(L.checkNumber(1), L.checkNumber(2)))),
    ('frexp', _frexp),
    ('ldexp', _ldexp),
    ('log', _log),
    ('max', _max),
    ('min', _min),
    ('modf', _modf),
    ('pow', (L) => L.pushRet(ucrt.powf(L.checkNumber(1), L.checkNumber(2)))),
    ('rad', (L) => L.pushRet(_mul(L.checkNumber(1), _radiansPerDegree))),
    ('random', _random),
    ('randomseed', _randomseed),
    ('sinh', _u1((x) => ucrt.sinhf(x))),
    ('sin', _u1((x) => ucrt.sinf(x))),
    ('sqrt', _u1((x) => ucrt.sqrtf(x))),
    ('tanh', _u1((x) => ucrt.tanhf(x))),
    ('tan', _u1((x) => ucrt.tanf(x))),
  ]) {
    t.set(name, LuaNative(f, name));
  }
  t
    ..set('pi', _pi)
    ..set('huge', double.infinity);
  return t;
}

extension on LuaThread {
  int pushRet(double v) {
    push(v);
    return 1;
  }
}
