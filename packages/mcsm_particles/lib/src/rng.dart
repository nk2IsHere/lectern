/// A seeded xorshift128 for the emitter's draws. The exe draws every spawn
/// random from the engine's never-seeded shared generator, whose position is
/// everything drawn since launch (other emitters, idle starts), so its
/// sequence can't be reproduced (see formats/telltale/visual/particles.md,
/// "Spawn randoms come from the engine's shared generator"); the draws only
/// shape the distribution, and seeding keeps captures
/// deterministic.
class ParticleRng {
  ParticleRng(int seed)
    : _x = 123456789 ^ (seed & 0xffffffff),
      _y = 362436069,
      _z = 521288629,
      _w = 88675123;
  int _x, _y, _z, _w;

  /// The next value in [0, 1).
  double next() {
    final t = (_x ^ (_x << 11)) & 0xffffffff;
    _x = _y;
    _y = _z;
    _z = _w;
    _w = (_w ^ (_w >>> 19) ^ (t ^ (t >>> 8))) & 0xffffffff;
    return _w / 4294967296.0;
  }

  double lerp((double, double) r) => r.$1 + (r.$2 - r.$1) * next();

  int below(int n) => n <= 1 ? 0 : (next() * n).floor().clamp(0, n - 1);
}
