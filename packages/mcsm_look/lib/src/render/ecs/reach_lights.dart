import 'package:prismarine_ecs/prismarine_ecs.dart';

import 'build.g.dart';

/// The local lights that fit in a store's `Lights`.
const reachSlots = 128;

/// Returns true when a caster's sphere [x], [y], [z], [r] in the light groups
/// [lo] and [hi] reaches the light of [slot] in [lights]. It does when the
/// caster casts in a group that the light lights and the two spheres meet.
@pragma('vm:prefer-inline')
bool reachesSlot(
  LightsTable lights,
  int slot,
  double x,
  double y,
  double z,
  double r,
  int lo,
  int hi,
) {
  if ((lo & lights.groups(2 * slot)) | (hi & lights.groups(2 * slot + 1)) ==
      0) {
    return false;
  }
  final dx = x - lights.spheres(4 * slot);
  final dy = y - lights.spheres(4 * slot + 1);
  final dz = z - lights.spheres(4 * slot + 2);
  final rr = r + lights.spheres(4 * slot + 3);
  return dx * dx + dy * dy + dz * dz <= rr * rr;
}

/// Writes into each caster's `Reach` the local lights of the store's
/// `Lights` that its sphere reaches. A caster that changed since the run
/// before is tested against every light, any other caster against the
/// lights that changed alone. The bits that changed go into its flips.
final class ReachLights extends ChunkSystem {
  // alloc-cold: a system is made once per store and isolate
  ReachLights(this.t)
    : super(
        'reach lights',
        Query(t.caster.store, all: [t.caster, t.reach], changed: t.caster),
        writes: [t.reach],
      );

  final BuildTables t;

  @override
  void runChunk(int chunk, int from, int to, int since) {
    final c = t.caster..view(chunk);
    final out = t.reach..view(chunk);
    final lights = t.lights;
    final n = lights.count, before = lights.since;
    var dirty = 0;
    for (var w = 0; w < reachSlots >> 5; w++) {
      dirty |= lights.dirty(w);
    }
    for (var row = from; row < to; row++) {
      final changed = c.versionAt(row) > before;
      if (!changed && dirty == 0) continue;
      final x = c.sphereAt(row, 0), y = c.sphereAt(row, 1);
      final z = c.sphereAt(row, 2), r = c.sphereAt(row, 3);
      final lo = c.groupsAt(row, 0), hi = c.groupsAt(row, 1);
      for (var w = 0; w < reachSlots >> 5; w++) {
        final moved = changed ? 0xFFFFFFFF : lights.dirty(w);
        if (moved == 0) continue;
        final old = out.lightsAt(row, w);
        var bits = changed ? 0 : old;
        final end = n < (w + 1) << 5 ? n : (w + 1) << 5;
        for (var s = w << 5; s < end; s++) {
          final bit = 1 << (s & 31);
          if (moved & bit == 0) continue;
          bits = reachesSlot(lights, s, x, y, z, r, lo, hi)
              ? bits | bit
              : bits & ~bit;
        }
        out
          ..setFlipsAt(row, w, bits ^ old)
          ..setLightsAt(row, w, bits);
      }
    }
  }
}

/// The systems of a build store's worker pool.
List<ChunkSystem> buildSystems(FrameStore store, Object? context) => [
  ReachLights(BuildTables(store)),
];
