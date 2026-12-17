import 'package:prismarine_ecs/prismarine_ecs.dart';

import '../model/curve.dart' show keyGapEpsilon;
import 'pose_assets.dart';
import 'poses.g.dart';
import 'value_mixer.dart';
import 'value_ops.dart';

/// Mixes the values of each agent whose `ValueMix.run` is the schedule's
/// `ValueRun.run`. It runs the agent's records in order into one isolate's
/// [ValueMixer] and writes its `ValueOut`. It reads only its own rows, the
/// single run and the curves' asset table.
final class ValueMixSystem extends ChunkSystem {
  // alloc-cold: once per store and isolate
  ValueMixSystem(this.t, this.assets)
    : super(
        'value mix',
        Query(t.valueMix.store, all: [t.valueMix, t.valueOut]),
        writes: [t.valueOut],
        parallelRows: 8,
      );

  final PosesTables t;

  /// The asset tables, set again when they are made again.
  PoseAssetViews assets;

  final _m = ValueMixer();

  @override
  void runChunk(int chunk, int from, int to, int since) {
    final v = t.valueMix..view(chunk);
    t.valueOut.view(chunk);
    final run = t.valueRun.run;
    for (var r = from; r < to; r++) {
      if (v.runAt(r) != run) continue;
      _agent(r);
    }
  }

  void _agent(int r) {
    final v = t.valueMix, out = t.valueOut, m = _m, a = assets;
    m.begin();
    final ops = v.opsData, o0 = v.opsOffsetAt(r), count = v.opsLengthAt(r);
    var written = 0;
    for (var i = 0; i < count; i++) {
      final o = o0 + i * valueWords;
      final head = ops[o].toInt();
      final op = head & 15;
      if (op == valueOpValue) {
        final kind = (head >> 8) & 15;
        final source = ops[o + 3].toInt();
        final e = m.entry();
        if (kind == kindFloat || kind == kindVector) {
          final n = kind == kindFloat ? 1 : (head >> 12) & 7;
          final t = ops[o + 4];
          for (var c = 0; c < n; c++) {
            m.setValue(e, c, sampleCurve(a, source + c, t));
          }
          m.setChannels(e, n);
        } else {
          m.setRef(e, source);
        }
        final w = ops[o + 6];
        m.add(
          ops[o + 1].toInt(),
          ops[o + 2].toInt(),
          kind,
          head & valueLocationKey != 0,
          e,
          ops[o + 5].toInt(),
          w,
          ops[o + 7],
          head & valueAdditive != 0,
          w,
        );
      } else if (op == valueOpMerge) {
        m.merge(
          ops[o + 1].toInt(),
          ops[o + 2].toInt(),
          ops[o + 3].toInt(),
          ops[o + 4],
          ops[o + 5],
          ops[o + 6] != 0,
        );
      } else if (op == valueOpFinish) {
        written = m.finish(ops[o + 1].toInt(), out, r, written);
      }
    }
    out.setCountAt(r, written);
  }
}

/// Evaluates curve [k] of the curves' table at [t] by a binary search. The
/// arithmetic is `FloatCurve.evalFloat`'s.
double sampleCurve(PoseAssetViews a, int k, double t) {
  final n = a.curveN[k];
  if (n == 0) return 0;
  final d = a.curveData, o = a.curveAt[k];
  final flags = a.curveFlags[k];
  if (flags & 1 != 0) {
    if (t >= d[o + n - 1]) return d[o + 2 * n - 1];
    if (t < d[o]) return d[o + n];
  }
  var i = -1, lo = 0, hi = n - 1;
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
