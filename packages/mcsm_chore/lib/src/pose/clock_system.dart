import 'package:prismarine_ecs/prismarine_ecs.dart';

import '../model/curve.dart' show keyGapEpsilon;
import 'pose_assets.dart';
import 'poses.g.dart';

/// The `Clock` flags.
const clockLooping = 1, clockUpdated = 2;

/// The `Clock.curves` of the resource's `Time`, `contribution` and
/// `additive` curves.
const curveTime = 0, curveContribution = 1, curveAdditive = 2;

/// Sets each resource binding of the run's depth from its chore's time, as
/// `ChoreAgentInst::Update` does. It runs over the bindings of one parity
/// of depth. Bindings of even depth read `ChoreTimeA` of their chore and
/// write their time into their own `ChoreTimeB`, those of odd depth read `B`
/// and write `A`. A binding whose chore's time is not of this run is left
/// as it is.
final class ClockStep extends ChunkSystem {
  /// With [axis] the step runs over the clocks of look-ats' axis chores,
  /// else over the others.
  // alloc-cold: once per store and isolate
  ClockStep(this.t, this.assets, {required this.odd, bool axis = false})
    : super(
        odd ? 'clock step odd' : 'clock step even',
        axis
            ? Query(t.clock.store, all: [t.clock, t.axisClock])
            : Query(t.clock.store, all: [t.clock], none: [t.axisClock]),
        writes: [t.clock, if (odd) t.choreTimeA else t.choreTimeB],
        readsOthers: [if (odd) t.choreTimeB else t.choreTimeA],
      );

  final PosesTables t;
  final bool odd;

  /// The asset tables, set again when they are made again.
  PoseAssetViews assets;

  @override
  void runChunk(int chunk, int from, int to, int since) {
    final c = t.clock..view(chunk);
    final run = t.clockRun.run, depth = t.clockRun.depth;
    if (odd) {
      final out = t.choreTimeA..view(chunk);
      final from_ = t.choreTimeB;
      for (var r = from; r < to; r++) {
        if (c.depthAt(r) != depth) continue;
        final chore = c.choreAt(r);
        if (from_.run(chore) != run) continue;
        stepClock(c, assets, r, from_.t(chore));
        out
          ..setTAt(r, c.timeAt(r))
          ..setRunAt(r, run);
      }
    } else {
      final out = t.choreTimeB..view(chunk);
      final from_ = t.choreTimeA;
      for (var r = from; r < to; r++) {
        if (c.depthAt(r) != depth) continue;
        final chore = c.choreAt(r);
        if (from_.run(chore) != run) continue;
        stepClock(c, assets, r, from_.t(chore));
        out
          ..setTAt(r, c.timeAt(r))
          ..setRunAt(r, run);
      }
    }
  }
}

/// Sets row [r] of the viewed chunk of [c] from the chore's time
/// [choreTime], as `ResourceBinding.update` and `Controller.setTime` do.
void stepClock(ClockTable c, PoseAssetViews a, int r, double choreTime) {
  c.setChoreTimeAt(r, choreTime);
  final flags = c.flagsAt(r);
  if (flags & clockUpdated == 0) c.setFlagsAt(r, flags | clockUpdated);
  final tc = c.curvesAt(r, curveTime);
  if (tc < 0) {
    c.setTimeAt(r, choreTime);
  } else {
    // SetTimePercent sets Time × length through SetTime.
    var t = evalCurve(a, tc, choreTime, c, r, curveTime) * c.lengthAt(r);
    if (c.lengthAt(r) == 0) c.setLengthAt(r, t);
    final l = c.lengthAt(r);
    if (t > l && flags & clockLooping == 0) t = l;
    if (t > l || t < 0) {
      final m = t.remainder(l);
      t = m < 0 ? l + m : m;
    }
    if (l > 0) {
      if (t <= 0) t = 0;
      if (l - t < 0) t = l;
    }
    c.setTimeAt(r, t.isFinite && t.abs() < 1e30 ? t : 0);
  }
  final cc = c.curvesAt(r, curveContribution);
  final ac = c.curvesAt(r, curveAdditive);
  c
    ..setOwnAt(
      r,
      cc < 0 ? 1.0 : evalCurve(a, cc, choreTime, c, r, curveContribution),
    )
    ..setAdditiveAt(
      r,
      1 - (ac < 0 ? 0.0 : evalCurve(a, ac, choreTime, c, r, curveAdditive)),
    );
}

/// Evaluates curve [k] of the curves' table at [t], with the key search hint
/// [h] of row [r] of [c]. The arithmetic is `FloatCurve.evalFloat`'s. The
/// hint changes no result.
double evalCurve(
  PoseAssetViews a,
  int k,
  double t,
  ClockTable c,
  int r,
  int h,
) {
  final n = a.curveN[k];
  if (n == 0) return 0;
  final d = a.curveData, o = a.curveAt[k];
  final flags = a.curveFlags[k];
  var i = -1;
  if (flags & 1 != 0) {
    if (t >= d[o + n - 1]) return d[o + 2 * n - 1];
    if (t < d[o]) return d[o + n];
    final hint = c.hintsAt(r, h);
    if (hint < n - 1 && d[o + hint] <= t) {
      if (t < d[o + hint + 1]) {
        i = hint;
      } else if (hint < n - 2 && t < d[o + hint + 2]) {
        i = hint + 1;
        c.setHintsAt(r, h, i);
      }
    }
  }
  if (i < 0) {
    var lo = 0, hi = n - 1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      if (d[o + mid] <= t) {
        i = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    if (i < 0) return d[o + n];
    if (i >= n - 1) return d[o + 2 * n - 1];
    c.setHintsAt(r, h, i);
  }
  final t0 = d[o + i], t1 = d[o + i + 1];
  final span = t1 - t0;
  final v0 = d[o + n + i], v1 = d[o + n + i + 1];
  if (span <= keyGapEpsilon) return v0;
  final perKey = flags & 2 != 0;
  final tg = a.curveTangents, tgAt = a.curveTangentsAt[k];
  final tan0 = perKey ? tg[tgAt + i] : a.curveTangent[k];
  if (tan0 == 1) return v0;
  final s = (t - t0) / span;
  final p0 = switch (tan0) {
    3 => i > 0 ? d[o + n + i - 1] : v0,
    4 => v1,
    _ => 2 * v0 - v1,
  };
  final p3 = switch (perKey ? tg[tgAt + i + 1] : a.curveTangent[k]) {
    3 => i + 2 < n ? d[o + n + i + 2] : v1,
    4 => v0,
    _ => 2 * v1 - v0,
  };
  final s2 = s * s, s3 = s2 * s;
  return 0.5 *
      (2 * v0 +
          (-p0 + v1) * s +
          (2 * p0 - 5 * v0 + 4 * v1 - p3) * s2 +
          (-p0 + 3 * v0 - 3 * v1 + p3) * s3);
}
