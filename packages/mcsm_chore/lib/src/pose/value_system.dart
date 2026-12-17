import 'package:prismarine_ecs/prismarine_ecs.dart';

import '../model/curve.dart' show keyGapEpsilon;
import 'pose_assets.dart';
import 'pose_mixer.dart';
import 'poses.g.dart';
import 'value_mixer.dart';
import 'value_ops.dart';

/// Mixes the values of each agent whose `ValueMix.run` is the schedule's
/// `ValueRun.run`. It runs the agent's records in order into one isolate's
/// [ValueMixer] for the key slots and [PoseMixer] for the Mover's mixers,
/// one joint per mixer, and writes its `ValueOut`. It reads only its own
/// rows, the single run and the curves' asset table.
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
  final _j = PoseMixer();

  /// The next layer of the agent that no record uses.
  int _scratch = 0;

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
    final v = t.valueMix, out = t.valueOut, m = _m, j = _j, a = assets;
    m.begin();
    j.begin(4);
    _scratch = v.layersAt(r);
    final ops = v.opsData, o0 = v.opsOffsetAt(r), count = v.opsLengthAt(r);
    final movers = v.valsLengthAt(r) > 0;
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
      } else if (op == valueOpJoint) {
        final s = j.loadFrom(
          v.valsData,
          v.valsOffsetAt(r) + ops[o + 3].toInt() * 8,
        );
        final w = ops[o + 6];
        j.addEntry(
          ops[o + 1].toInt(),
          ops[o + 2].toInt(),
          s,
          ops[o + 5].toInt(),
          w,
          ops[o + 7],
          head & valueAdditive != 0,
          w,
        );
      } else if (op == valueOpMerge) {
        final flags = ops[o + 6].toInt();
        final parent = ops[o + 1].toInt(), child = ops[o + 2].toInt();
        final priority = ops[o + 3].toInt();
        if (flags & mergeDropProps == 0) {
          m.merge(
            parent,
            child,
            priority,
            ops[o + 4],
            ops[o + 5],
            flags & mergeDropLocation != 0,
          );
        }
        if (movers && flags & mergeDropMover == 0) {
          _mergeMovers(parent, child, priority, ops[o + 4], flags);
        }
      } else if (op == valueOpFinish) {
        final layer = ops[o + 1].toInt();
        written = m.finish(layer, out, r, written);
        if (movers) _finishMovers(layer, ops[o + 2].toInt(), out, r, written);
      }
    }
    out.setCountAt(r, written);
  }

  /// Adds the parts of each Mover mixer of [child] to [parent] as a nested
  /// mixer's output enters its parent's. The main enters at its coverage and
  /// the additive part at weight 1, both at [priority], masking by
  /// [additiveMix] times the part's own. With [valueMergePath] the path mixer enters the
  /// absolute one.
  void _mergeMovers(
    int parent,
    int child,
    int priority,
    double additiveMix,
    int flags,
  ) {
    final j = _j;
    for (var k = 0; k < 4; k++) {
      _part(child, k, flags);
      final to = k == moverPath && flags & valueMergePath != 0
          ? moverAbsolute
          : k;
      final hasMain = j.hasMain, hasAdditive = j.hasAdditive;
      final main = j.main, additive = j.additive, coverage = j.coverage;
      final mix = additiveMix * j.additiveMix;
      if (hasMain && coverage * 1.0 >= 1e-5) {
        j.addEntry(parent, to, main, priority, coverage * 1.0, mix, false, 1.0);
      }
      if (hasAdditive) {
        j.addEntry(parent, to, additive, priority, 1.0, mix, true, 1.0);
      }
    }
  }

  /// Mixes Mover mixer [k] of [layer] into the mixer's parts. The relative
  /// mixer's coverage is its shown group's weight when that is above 1, and
  /// with [mergeTransientUnder] in [flags] the transient mixer's walk takes
  /// the persistent entries above its own priorities.
  void _part(int layer, int k, int flags) {
    final j = _j;
    if (k == moverRelative) {
      j.mix(layer, k);
      if (!j.hasMain) return;
      var top = 0, has = false;
      var w = 0.0;
      for (var e = j.headOf(layer, k); e >= 0; e = j.eNext[e]) {
        if (j.eAdd[e] != 0 || !(j.eW[e] >= 1e-5)) continue;
        if (!has || j.ePri[e] > top) {
          has = true;
          top = j.ePri[e];
          w = j.eW[e];
        } else if (j.ePri[e] == top && j.eW[e] > w) {
          w = j.eW[e];
        }
      }
      if (w > 1) j.coverage = w;
      return;
    }
    if (k != moverTransient) {
      j.mix(layer, k);
      return;
    }
    final first = j.headOf(layer, k);
    final persistent = j.headOf(layer, moverAbsolute);
    if (first < 0 || flags & mergeTransientUnder == 0 || persistent < 0) {
      j.mix(layer, k);
      return;
    }
    var top = j.ePri[first];
    for (var e = j.eNext[first]; e >= 0; e = j.eNext[e]) {
      if (j.ePri[e] > top) top = j.ePri[e];
    }
    var above = false;
    for (var e = persistent; e >= 0 && !above; e = j.eNext[e]) {
      above = j.eAdd[e] == 0 && j.ePri[e] > top && j.eW[e] >= 1e-5;
    }
    if (!above) {
      j.mix(layer, k);
      return;
    }
    final s = _scratch++;
    for (var e = first; e >= 0; e = j.eNext[e]) {
      _copyEntry(s, e);
    }
    for (var e = persistent; e >= 0; e = j.eNext[e]) {
      if (j.eAdd[e] == 0 && j.ePri[e] > top) _copyEntry(s, e);
    }
    j.mix(s, 0);
  }

  void _copyEntry(int layer, int e) {
    final j = _j;
    j.addEntry(
      layer,
      0,
      j.eSlot[e],
      j.ePri[e],
      j.eW[e],
      j.eAddMix[e],
      j.eAdd[e] != 0,
      j.eMaskW[e],
    );
  }

  /// Writes the parts of the absolute, relative and transient mixers of
  /// [layer] into row [row] of [out] from record [at] on, [moverRecords] in
  /// all.
  void _finishMovers(int layer, int flags, ValueOutTable out, int row, int at) {
    final j = _j;
    if (at + moverRecords > out.outLengthAt(row)) return;
    for (var n = 0; n < 3; n++) {
      final k = n == 0
          ? moverAbsolute
          : n == 1
          ? moverRelative
          : moverTransient;
      _part(layer, k, flags);
      final o = at + 3 * n;
      out
        ..setOutAt(row, o, 0, k + 0.0)
        ..setOutAt(
          row,
          o,
          1,
          (j.hasMain ? outMain : 0) + (j.hasAdditive ? outAdditive : 0) + 0.0,
        )
        ..setOutAt(row, o, 2, j.coverage)
        ..setOutAt(row, o, 3, j.additiveMix);
      for (var w = 4; w < valueWords; w++) {
        out.setOutAt(row, o, w, 0);
      }
      _putJoint(out, row, o + 1, k, j.hasMain ? j.main : -1);
      _putJoint(out, row, o + 2, k, j.hasAdditive ? j.additive : -1);
    }
  }

  void _putJoint(ValueOutTable out, int row, int o, int k, int slot) {
    out.setOutAt(row, o, 0, k + 0.0);
    final v = _j.v;
    for (var w = 0; w < 7; w++) {
      out.setOutAt(row, o, w + 1, slot < 0 ? 0.0 : v[slot * 8 + w]);
    }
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
