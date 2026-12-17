import 'dart:math' as math;
import 'dart:typed_data';

import 'package:prismarine_ecs/prismarine_ecs.dart';

import 'pose_assets.dart';
import 'pose_mixer.dart';
import 'pose_ops.dart';
import 'pose_target.dart';
import 'poses.g.dart';

/// The pools of the schema, in its order.
const _localPool = 2, _absolutePool = 3, _worldPool = 4;

/// Mixes each agent whose `Binding.run` is the schedule's `PoseRun.run`. It
/// runs the agent's records in order into one isolate's [PoseMixer] and
/// writes its `PoseLocal`, its pose ranges and its hints. It reads only its own rows,
/// the single run and the asset tables. It writes the pose of each agent
/// with a place in [target]'s open slot there too.
final class PoseMix extends ChunkSystem {
  // alloc-cold: once per store and isolate
  PoseMix(this.t, this.assets, {this.target})
    : _localBits = t.poseLocal.store.poolViews(_localPool).u32(),
      _absoluteBits = t.poseLocal.store.poolViews(_absolutePool).u32(),
      _worldBits = t.poseLocal.store.poolViews(_worldPool).u32(),
      _localAt = t.poseLocal.store.layout.poolData[_localPool],
      _absoluteAt = t.poseLocal.store.layout.poolData[_absolutePool],
      _worldAt = t.poseLocal.store.layout.poolData[_worldPool],
      super(
        'pose mix',
        Query(t.binding.store, all: [t.binding, t.poseLocal]),
        writes: [
          t.poseLocal,
          t.poseAbsolute,
          t.poseWorld,
          t.poseHints,
          t.poseOut,
        ],
        readsOthers: [t.weight],
        parallelRows: 4,
      );

  final PosesTables t;

  /// The asset tables, set again when they are made again.
  PoseAssetViews assets;

  /// The store that the poses also go into, set again when it changes.
  PoseTargetViews? target;

  final _m = PoseMixer();

  /// The bits of the three pose pools in each slot and their byte offsets.
  final List<Uint32List> _localBits, _absoluteBits, _worldBits;
  final int _localAt, _absoluteAt, _worldAt;

  /// The layers that a nested chore's mask covers.
  var _covered = Int32List(16);
  int _nCovered = 0;

  /// A blend graph's sums per joint, the stamp of each joint's last blend and
  /// the joints in the order in which they came.
  var _sums = Float64List(0);
  var _seen = Int32List(0);
  var _order = Int32List(0);
  int _nOrder = 0, _blendStamp = 0;
  int _blendLayer = 0, _blendPriority = 0;
  double _blendWeight = 0;

  @override
  void runChunk(int chunk, int from, int to, int since) {
    final b = t.binding..view(chunk);
    t.poseLocal.view(chunk);
    t.poseAbsolute.view(chunk);
    t.poseWorld.view(chunk);
    t.poseHints.view(chunk);
    t.poseOut.view(chunk);
    final run = t.poseRun.run;
    for (var r = from; r < to; r++) {
      if (b.runAt(r) != run) continue;
      _agent(r);
    }
  }

  void _agent(int r) {
    final b = t.binding, a = assets, m = _m;
    final sk = b.skeletonAt(r);
    final n = a.skN[sk];
    m.begin(n);
    _nCovered = 0;
    final ops = b.opsData, o0 = b.opsOffsetAt(r), count = b.opsLengthAt(r);
    for (var i = 0; i < count; i++) {
      final o = o0 + i * opWords;
      final op = ops[o];
      if (op == opSample) {
        _sample(r, ops, o, false);
      } else if (op == opMerge) {
        final mask = ops[o + 3].toInt(), clock = ops[o + 7].toInt() - 1;
        m.addMixed(
          ops[o + 2].toInt(),
          ops[o + 1].toInt(),
          ops[o + 5].toInt(),
          mask < 0 ? null : a.maskWeight,
          mask < 0 ? 0 : a.maskWeightAt[mask],
          clock < 0 ? ops[o + 4] : t.weight.a(clock),
          clock < 0 ? ops[o + 6] : t.weight.w(clock),
        );
      } else if (op == opEntry) {
        final v = ops[o + 3].toInt();
        final s = m.loadFrom(b.valuesData, b.valuesOffsetAt(r) + (v >> 1) * 8);
        m.addEntry(
          ops[o + 1].toInt(),
          ops[o + 2].toInt(),
          s,
          ops[o + 5].toInt(),
          ops[o + 4],
          ops[o + 6],
          v & 1 != 0,
          ops[o + 7],
        );
      } else if (op == opCovered) {
        if (_nCovered == _covered.length) {
          // alloc: a chore with more nested agents than any before
          _covered = Int32List(_nCovered * 2)..setAll(0, _covered);
        }
        _covered[_nCovered++] = ops[o + 1].toInt();
      } else if (op == opCover) {
        _cover(ops, o, n);
      } else if (op == opBlend) {
        _blendBegin(ops, o, n);
      } else if (op == opBlendEntry) {
        _sample(r, ops, o, true);
      } else if (op == opBlendEnd) {
        _blendEnd();
      } else if (op == opFinish) {
        _finish(r, ops, o, sk, n);
      }
    }
  }

  /// [opSample], or with [blend] [opBlendEntry] over the plan's pose joints.
  void _sample(int r, Float64List ops, int o, bool blend) {
    final a = assets, m = _m;
    final plan = ops[o + 2].toInt();
    final hb = ops[o + 7].toInt();
    final clock = hb & 2 != 0 ? ops[o + 3].toInt() : -1;
    final time = clock < 0 ? ops[o + 3] : t.weight.t(clock);
    final w = clock < 0 ? ops[o + 4] : t.weight.w(clock);
    final hints = t.poseHints.hintsData;
    final hBase = hb >> 2;
    final count = blend ? a.planPoseCount[plan] : a.planCount[plan];
    final hOk = hBase + 2 * count <= t.poseHints.hintsLengthAt(r);
    final h0 = t.poseHints.hintsOffsetAt(r) + hBase;
    final pc = a.planPoseCount[plan], at = a.planAt[plan];
    final layer = ops[o + 1].toInt(), pri = ops[o + 5].toInt();
    final am = clock < 0 ? ops[o + 6] : t.weight.a(clock);
    for (var i = 0; i < count; i++) {
      final j = a.planTarget[at + i];
      if (j < 0) continue;
      final additive = i >= pc;
      final s = _sampleSlot(
        a.planRot[at + i],
        a.planTrans[at + i],
        (at + i) * 7,
        additive,
        time,
        hints,
        hOk ? h0 + 2 * i : -1,
      );
      final mr = a.planMirror[at + i];
      if (mr >= 0) _mirror(s, mr);
      if (blend) {
        _blendAdd(j, s, w);
        continue;
      }
      final ew = w * a.planWeight[at + i];
      m.addEntry(layer, j, s, pri, ew, am, additive, ew);
    }
    if (blend || hb & 1 != 0) return;
    // A resource whose additive curve is above 0 masks the lower groups'
    // additive layers on every bone that its group mask reaches, not only
    // on the bones that its clip animates [ORACLE ep105 use_reggie_5].
    if (am < 1 - 1e-6 && w >= 1e-5) {
      final mAt = a.planMaskAt[plan], mn = a.planMaskCount[plan];
      for (var k = 0; k < mn; k++) {
        final ew = w * a.planMaskWeight[mAt + k];
        final s = m.slot();
        _identity(m.v, s * 8);
        m.addEntry(layer, a.planMaskJoint[mAt + k], s, pri, ew, am, true, ew);
      }
    }
  }

  static void _identity(Float32List v, int o) {
    v[o] = 0;
    v[o + 1] = 0;
    v[o + 2] = 0;
    v[o + 3] = 1;
    v[o + 4] = 0;
    v[o + 5] = 0;
    v[o + 6] = 0;
  }

  /// Samples a clip joint at [time] into a new slot, the rotation by the
  /// sampler [rot] or else the rest at [rest] and the translation by the
  /// sampler [trans] or else the rest. An additive joint without a track is the
  /// identity. [h] is the rotation's hint in [hints], -1 for none.
  int _sampleSlot(
    int rot,
    int trans,
    int rest,
    bool additive,
    double time,
    Int32List hints,
    int h,
  ) {
    final m = _m;
    final s = m.slot();
    final v = m.v, o = s * 8, a = assets;
    if (rot >= 0) {
      _quatAt(v, o, rot, time, hints, h);
    } else if (additive) {
      v[o] = 0;
      v[o + 1] = 0;
      v[o + 2] = 0;
      v[o + 3] = 1;
    } else {
      final p = a.planRest;
      v[o] = p[rest];
      v[o + 1] = p[rest + 1];
      v[o + 2] = p[rest + 2];
      v[o + 3] = p[rest + 3];
    }
    if (trans >= 0) {
      _vec3At(v, o + 4, trans, time, hints, h < 0 ? -1 : h + 1);
    } else if (additive) {
      v[o + 4] = 0;
      v[o + 5] = 0;
      v[o + 6] = 0;
    } else {
      final p = a.planRest;
      v[o + 4] = p[rest + 4];
      v[o + 5] = p[rest + 5];
      v[o + 6] = p[rest + 6];
    }
    return s;
  }

  /// The index of the last key of sampler [x] with time ≤ [t], -1 before
  /// the first, searched from the hint at [h] of [hints] and kept there.
  @pragma('vm:prefer-inline')
  int _key(Float32List d, int x, double t, Int32List hints, int h) {
    final a = assets;
    final n = a.xN[x], t0 = a.xT0[x];
    final hint = h < 0 ? 0 : hints[h];
    var found = -2;
    if (a.xFlags[x] & 2 != 0 && n > 0) {
      // The hinted segment first, then the next one, then the ends.
      if (hint >= 0 && hint < n - 1 && d[t0 + hint] <= t) {
        if (t < d[t0 + hint + 1]) {
          found = hint;
        } else if (hint < n - 2 && t < d[t0 + hint + 2]) {
          found = hint + 1;
        }
      }
      if (found == -2) {
        if (t >= d[t0 + n - 1]) {
          found = n - 1;
        } else if (t < d[t0]) {
          found = -1;
        }
      }
    }
    if (found == -2) {
      var lo = 0, hi = n - 1;
      found = -1;
      while (lo <= hi) {
        final mid = (lo + hi) >> 1;
        if (d[t0 + mid] <= t) {
          found = mid;
          lo = mid + 1;
        } else {
          hi = mid - 1;
        }
      }
    }
    if (found >= 0 && h >= 0) hints[h] = found;
    return found;
  }

  void _vec3At(
    Float32List out,
    int o,
    int x,
    double t,
    Int32List hints,
    int h,
  ) {
    final a = assets;
    final n = a.xN[x];
    if (n == 1) {
      final c = x * 4;
      out[o + 2] = a.xOne[c + 2];
      out[o + 1] = a.xOne[c + 1];
      out[o] = a.xOne[c];
      return;
    }
    final v = a.keys(a.xPool[x]);
    final i = _key(v, x, t, hints, h);
    final v0 = a.xV0[x], t0 = a.xT0[x], width = a.xWidth[x];
    final int p, q;
    final double f;
    if (i < 0) {
      p = q = v0;
      f = 0.0;
    } else if (i >= n - 1 || a.xFlags[x] & 1 != 0) {
      p = q = v0 + i * width;
      f = 0.0;
    } else {
      p = v0 + i * width;
      q = p + width;
      f = (t - v[t0 + i]) / (v[t0 + i + 1] - v[t0 + i]);
    }
    // Vector3.setValues stores z, y, x.
    out[o + 2] = v[p + 2] + (v[q + 2] - v[p + 2]) * f;
    out[o + 1] = v[p + 1] + (v[q + 1] - v[p + 1]) * f;
    out[o] = v[p] + (v[q] - v[p]) * f;
  }

  void _quatAt(
    Float32List out,
    int o,
    int x,
    double t,
    Int32List hints,
    int h,
  ) {
    final a = assets;
    final n = a.xN[x];
    if (n == 1) {
      final c = x * 4;
      out[o] = a.xOne[c];
      out[o + 1] = a.xOne[c + 1];
      out[o + 2] = a.xOne[c + 2];
      out[o + 3] = a.xOne[c + 3];
      return;
    }
    final v = a.keys(a.xPool[x]);
    final i = _key(v, x, t, hints, h);
    final v0 = a.xV0[x], t0 = a.xT0[x], width = a.xWidth[x];
    final int p, q;
    final double f;
    if (i < 0) {
      p = q = v0;
      f = 0.0;
    } else if (i >= n - 1 || a.xFlags[x] & 1 != 0) {
      p = q = v0 + i * width;
      f = 0.0;
    } else {
      p = v0 + i * width;
      q = p + width;
      f = (t - v[t0 + i]) / (v[t0 + i + 1] - v[t0 + i]);
    }
    final a0 = v[p], a1 = v[p + 1], a2 = v[p + 2], a3 = v[p + 3];
    final b0 = v[q], b1 = v[q + 1], b2 = v[q + 2], b3 = v[q + 3];
    final dot = a0 * b0 + a1 * b1 + a2 * b2 + a3 * b3;
    final g = dot < 0 ? -f : f;
    out[o] = a0 * (1 - f) + b0 * g;
    out[o + 1] = a1 * (1 - f) + b1 * g;
    out[o + 2] = a2 * (1 - f) + b2 * g;
    out[o + 3] = a3 * (1 - f) + b3 * g;
    PoseMixer.normalize(out, o);
  }

  /// Transforms the sample in slot [s] as [Clip.sampleMirrored] does, by the
  /// constants of mirror row [mr]. The stored value is reflected and then
  /// takes the bone rule of the joint that it goes to.
  void _mirror(int s, int mr) {
    final c = assets.mirror, k = mr * mirrorWords;
    final v = _m.v, o = s * 8;
    v[o + 1] = -v[o + 1];
    v[o + 2] = -v[o + 2];
    if (c[k] == 1) {
      v[o + 4] = -v[o + 4];
      return;
    }
    final r = _mr;
    // The stored translation st in r[8..10].
    if (c[k + 1] != 0) {
      r[8] = _div(v[o + 4], c[k + 2]);
      r[9] = _div(v[o + 5], c[k + 3]);
      r[10] = _div(v[o + 6], c[k + 4]);
    } else {
      if (c[k + 6] == 0) {
        r[8] = v[o + 4];
        r[9] = v[o + 5];
        r[10] = v[o + 6];
      } else {
        PoseMixer.rotate(
          r,
          8,
          c[k + 7],
          c[k + 8],
          c[k + 9],
          c[k + 10],
          v,
          o + 4,
        );
      }
      final inv = 1 / c[k + 5];
      r[8] = r[8] * inv;
      r[9] = r[9] * inv;
      r[10] = r[10] * inv;
    }
    // The reflection, then the target's rule.
    r[8] = -r[8];
    if (c[k + 11] != 0) {
      v[o + 4] = r[8] * c[k + 12];
      v[o + 5] = r[9] * c[k + 13];
      v[o + 6] = r[10] * c[k + 14];
      return;
    }
    final scale = c[k + 15];
    r[8] = r[8] * scale;
    r[9] = r[9] * scale;
    r[10] = r[10] * scale;
    if (c[k + 16] == 0) {
      v[o + 4] = r[8];
      v[o + 5] = r[9];
      v[o + 6] = r[10];
      return;
    }
    PoseMixer.rotate(r, 12, c[k + 17], c[k + 18], c[k + 19], c[k + 20], r, 8);
    v[o + 4] = r[12];
    v[o + 5] = r[13];
    v[o + 6] = r[14];
  }

  static double _div(double x, double s) => s == 0 ? 0 : x / s;
  final _mr = Float32List(16);

  /// Adds the identity entries of [opCover], which carry a nested chore's
  /// mask on the joints that the noted layers leave out.
  void _cover(Float64List ops, int o, int n) {
    final a = assets, m = _m;
    final layer = ops[o + 1].toInt(), mask = ops[o + 2].toInt();
    final clock = ops[o + 6].toInt() - 1;
    final am = clock < 0 ? ops[o + 3] : t.weight.a(clock);
    final w = clock < 0 ? ops[o + 4] : t.weight.w(clock);
    final pri = ops[o + 5].toInt();
    final at = mask < 0 ? 0 : a.maskWeightAt[mask];
    for (var j = 0; j < n; j++) {
      var covered = false;
      for (var c = 0; c < _nCovered && !covered; c++) {
        covered = m.has(_covered[c], j);
      }
      if (covered) continue;
      final mw = mask < 0 ? 1.0 : a.maskWeight[at + j];
      if (mw < 1e-5) continue;
      final s = m.slot();
      _identity(m.v, s * 8);
      m.addEntry(layer, j, s, pri, mw, am, true, mw * w);
    }
    _nCovered = 0;
  }

  void _blendBegin(Float64List ops, int o, int n) {
    if (_sums.length < n * 8) {
      // alloc: a larger skeleton than any before
      _sums = Float64List(n * 8);
      // alloc: a larger skeleton than any before
      _seen = Int32List(n);
      // alloc: a larger skeleton than any before
      _order = Int32List(n);
    }
    if (++_blendStamp == 0x40000000) {
      _seen.fillRange(0, _seen.length, 0);
      _blendStamp = 1;
    }
    _nOrder = 0;
    _blendLayer = ops[o + 1].toInt();
    _blendWeight = ops[o + 4];
    _blendPriority = ops[o + 5].toInt();
  }

  /// Adds the sample in slot [s] to joint [j]'s sums at [ew], its rotation
  /// flipped to the hemisphere of the first.
  void _blendAdd(int j, int s, double ew) {
    final acc = _sums, v = _m.v, o = s * 8, a = j * 8;
    if (_seen[j] != _blendStamp) {
      _seen[j] = _blendStamp;
      for (var k = 0; k < 8; k++) {
        acc[a + k] = 0;
      }
      _order[_nOrder++] = j;
    }
    final dot = acc[a + 7] == 0
        ? 1.0
        : acc[a] * v[o] +
              acc[a + 1] * v[o + 1] +
              acc[a + 2] * v[o + 2] +
              acc[a + 3] * v[o + 3];
    final sq = dot < 0 ? -ew : ew;
    for (var k = 0; k < 4; k++) {
      acc[a + k] += sq * v[o + k];
    }
    for (var k = 4; k < 7; k++) {
      acc[a + k] += ew * v[o + k];
    }
    acc[a + 7] += ew;
  }

  void _blendEnd() {
    final m = _m, acc = _sums, w = _blendWeight;
    for (var i = 0; i < _nOrder; i++) {
      final j = _order[i], a = j * 8;
      final sw = acc[a + 7];
      if (sw <= 0) continue;
      final len = math.sqrt(
        acc[a] * acc[a] +
            acc[a + 1] * acc[a + 1] +
            acc[a + 2] * acc[a + 2] +
            acc[a + 3] * acc[a + 3],
      );
      final s = m.slot(), o = s * 8, v = m.v;
      for (var k = 0; k < 4; k++) {
        v[o + k] = len > 0 ? acc[a + k] / len : (k == 3 ? 1 : 0);
      }
      for (var k = 4; k < 7; k++) {
        v[o + k] = acc[a + k] / sw;
      }
      m.addEntry(_blendLayer, j, s, _blendPriority, w, 1, false, w);
    }
    _nOrder = 0;
  }

  /// Runs [opFinish], SklNode::Update of each joint from its held value
  /// (formats/telltale/visual/animation.md, "Blending").
  void _finish(int r, Float64List ops, int o, int sk, int n) {
    final flags = ops[o + 6].toInt();
    if (flags & finishSkip != 0) return;
    final a = assets, m = _m;
    final layer = ops[o + 1].toInt();
    final rp = ops[o + 2].toInt(), ra = ops[o + 3].toInt();
    final lp = ops[o + 4].toInt(), la = ops[o + 5].toInt();
    final hold = flags & finishHold != 0;
    final holdsRoot = flags & finishHoldsRoot != 0;
    final mesh = (flags >> 3) - 1;
    final looks = ops[o + 7].toInt();
    final kept = hold && lp >= 0 && la >= 0;
    final unique = a.skUnique[sk] != 0;
    final slots = a.skNames[sk];
    final lt = t.poseLocal, at = t.poseAbsolute, wt = t.poseWorld;
    final local = lt.jointsData, lo = lt.jointsOffsetAt(r);
    final abs = at.jointsData, ao = at.jointsOffsetAt(r);
    final world = wt.jointsData, wo = wt.jointsOffsetAt(r);
    final restAt = a.skRestAt[sk], rest = a.skRest;
    final keepAt = mesh < 0 ? 0 : a.maskKeepAt[mesh];
    final slotAt = a.skSlotAt[sk];
    final scaleAt = a.skScaleAt[sk], adjustAt = a.skAdjustAt[sk];
    final hasAt = a.skHasAdjustAt[sk];
    for (var j = 0; j < n; j++) {
      final s = unique ? j : a.skSlot[slotAt + j];
      final excluded = mesh >= 0 && a.maskKeep[keepAt + j] == 0;
      final l = lo + s * 8;
      final base = excluded || local[l + 7] == 0
          ? m.loadFrom(rest, restAt + j * 7)
          : m.loadFrom(local, l);
      if (hold && (j > 0 || holdsRoot)) {
        _put(
          wt,
          r,
          world,
          _worldBits,
          _worldAt,
          wo + (rp * slots + s) * 7,
          kept ? m.loadFrom(world, wo + (lp * slots + s) * 7) : base,
          7,
        );
        _put(
          at,
          r,
          abs,
          _absoluteBits,
          _absoluteAt,
          ao + (ra * slots + s) * 7,
          kept ? m.loadFrom(abs, ao + (la * slots + s) * 7) : base,
          7,
        );
        continue;
      }
      if (layer < 0 || !m.has(layer, j) || excluded) {
        _put(
          wt,
          r,
          world,
          _worldBits,
          _worldAt,
          wo + (rp * slots + s) * 7,
          base,
          7,
        );
        _put(
          at,
          r,
          abs,
          _absoluteBits,
          _absoluteAt,
          ao + (ra * slots + s) * 7,
          base,
          7,
        );
        _put(lt, r, local, _localBits, _localAt, l, base, 8);
        continue;
      }
      m.mix(layer, j);
      var main = -1;
      if (m.hasMain) {
        main = m.coverage >= 1 - 1e-5
            ? m.main
            : m.lerp(base, m.main, m.coverage);
      }
      final keptMain = main < 0 ? base : main;
      var posed = keptMain;
      if (m.hasAdditive) {
        final q = adjustAt + j * 4;
        posed = m.applyAdditive(
          main < 0 ? base : main,
          m.additive,
          a.skScale[scaleAt + j],
          a.skHasAdjust[hasAt + j] != 0,
          a.skAdjust[q],
          a.skAdjust[q + 1],
          a.skAdjust[q + 2],
          a.skAdjust[q + 3],
        );
      }
      _put(
        wt,
        r,
        world,
        _worldBits,
        _worldAt,
        wo + (rp * slots + s) * 7,
        posed,
        7,
      );
      _put(
        at,
        r,
        abs,
        _absoluteBits,
        _absoluteAt,
        ao + (ra * slots + s) * 7,
        keptMain,
        7,
      );
      _put(lt, r, local, _localBits, _localAt, l, keptMain, 8);
    }
    final range = wo + rp * slots * 7;
    if (looks & 0xFFFF != 0) _looks(r, looks, unique, slotAt, range);
    _out(r, range, rp, slots, sk);
  }

  /// Composes the private look nodes onto their hosts' pose, in the
  /// control's order, into the range of [r]'s pose from [range].
  void _looks(int r, int looks, bool unique, int slotAt, int range) {
    final a = assets, m = _m;
    final wt = t.poseWorld, world = wt.jointsData;
    final values = t.binding.valuesData;
    final v0 = t.binding.valuesOffsetAt(r) + (looks >> 16) * 8;
    for (var k = 0; k < (looks & 0xFFFF); k++) {
      final vo = v0 + k * 8;
      final j = values[vo + 7].toInt();
      final s = unique ? j : a.skSlot[slotAt + j];
      final w = range + s * 7;
      final p = m.loadFrom(values, vo);
      _put(
        wt,
        r,
        world,
        _worldBits,
        _worldAt,
        w,
        m.compose(p, m.loadFrom(world, w)),
        7,
      );
    }
  }

  /// Writes [slots] joints of [r]'s pose from [from], which is the pose
  /// range [range], into the target's open slot at the row's place. A place
  /// for another skeleton or another count of slots takes no write.
  void _out(int r, int from, int range, int slots, int sk) {
    final target = this.target, slot = t.poseRun.outSlot;
    if (target == null || slot < 0) return;
    final o = t.poseOut, at = o.atAt(r);
    if (at < 0 || o.slotsAt(r) != slots || o.skeletonAt(r) != sk) return;
    final dst = target.bits[slot], src = _worldBits[t.binding.store.slot];
    final n = slots * 7;
    if (at + n > dst.length) return;
    var moved = false;
    for (var k = 0; k < n; k++) {
      final b = src[from + k];
      if (dst[at + k] == b) continue;
      dst[at + k] = b;
      moved = true;
    }
    final frame = t.poseRun.outFrame;
    o
      ..setWroteAt(r, frame)
      ..setRangeAt(r, range);
    if (moved) o.setMovedAt(r, frame);
  }

  /// Writes slot [s] into [data] at [at], seven floats and with [width] 8 a
  /// last 1 that marks the value written. Marks the row and the pages of the
  /// record changed where bits differ.
  void _put(
    Table table,
    int r,
    Float32List data,
    List<Uint32List> bits,
    int poolAt,
    int at,
    int s,
    int width,
  ) {
    final v = _m.v, o = s * 8;
    final u = bits[t.binding.store.slot];
    final vb = _vBits;
    var changed = false;
    for (var k = 0; k < 7; k++) {
      _vf[0] = v[o + k];
      if (u[at + k] != vb[0]) {
        changed = true;
        data[at + k] = v[o + k];
      }
    }
    if (width == 8 && data[at + 7] != 1) {
      changed = true;
      data[at + 7] = 1;
    }
    if (!changed) return;
    table
      ..poolChangedRow(r, poolAt + at * 4)
      ..poolChangedRow(r, poolAt + (at + width - 1) * 4);
  }

  final _vf = Float32List(1);
  late final _vBits = Uint32List.view(_vf.buffer);
}
