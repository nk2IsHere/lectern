// The engine's global random generator as the dialog executor draws from it
// (a Shuffle Sequence's order, 0x9723e0 → 0x640aa0 on the object 0xda3f94).

/// Marsaglia's xorshift128 (step 0x640aa0). The global object 0xda3f94
/// starts at the default state in the exe's .data and has no seeding call;
/// other engine systems draw from it too, so a run matches the exe's draws
/// only when the host shares one generator among them.
class XorShift128 {
  int x = 123456789, y = 362436069, z = 521288629, w = 88675123;

  /// The next uint32.
  int next() {
    final t = (x ^ (x << 11)) & 0xFFFFFFFF;
    x = y;
    y = z;
    z = w;
    w = (w ^ (w >> 19) ^ t ^ (t >> 8)) & 0xFFFFFFFF;
    return w;
  }
}
