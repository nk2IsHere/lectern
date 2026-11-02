// The engine's global random generator as the dialog executor draws from it
// (a Shuffle Sequence's order; see formats/telltale/lua-runtime.md, "The
// engine's second generator").

/// Marsaglia's xorshift128. The exe's global generator starts at the default
/// state and is never seeded;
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
