import 'package:mcsm_math/ucrt.dart' as ucrt;

/// An S2 emitter's own generator: Marsaglia's xorshift128 as
/// Minecraft2.exe's emitters, VFX groups and buckets carry it, with its
/// seeding and float conversions (formats/s2/particles.md "Random
/// numbers"). Every float step is one float32 operation.
class S2Xorshift {
  S2Xorshift() : _x = 123456789, _y = 362436069, _z = 521288629, _w = 88675123;

  int _x, _y, _z, _w;

  /// Seed(s): the state (s, s², s³, s⁴) mod 2³².
  void seed(int s) {
    s &= 0xffffffff;
    _x = s;
    _y = (s * s) & 0xffffffff;
    _z = (_y * s) & 0xffffffff;
    _w = (_z * s) & 0xffffffff;
  }

  /// The next 32-bit draw (the new w).
  int next() {
    final t = (_x ^ (_x << 11)) & 0xffffffff;
    _x = _y;
    _y = _z;
    _z = _w;
    _w = (_w ^ (_w >>> 19) ^ t ^ (t >>> 8)) & 0xffffffff;
    return _w;
  }

  /// float(u32) · 2⁻³², in [0, 1].
  double unit() =>
      ucrt.r32(ucrt.r32(next().toDouble()) * 2.3283064365386963e-10);

  /// RandRange(lo, hi) = unit · (hi − lo) + lo.
  double range(double lo, double hi) =>
      ucrt.r32(ucrt.r32(unit() * ucrt.r32(hi - lo)) + lo);

  /// Rand(k) = unit · k.
  double scaled(double k) => ucrt.r32(unit() * k);

  /// RandInt(lo, hi) = lo + u32 mod (hi − lo + 1).
  int integer(int lo, int hi) => lo + next() % (hi - lo + 1);
}
