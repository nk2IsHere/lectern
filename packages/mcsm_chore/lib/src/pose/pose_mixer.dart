import 'dart:math' as math;
import 'dart:typed_data';

import 'package:vector_math/vector_math.dart';

import '../mix/mixer.dart' show JointOps, JointValue;

/// One agent's joint values and joint mix entries as struct-of-arrays, the
/// scratch of the pose system on one isolate.
///
/// A value is a slot of 8 float32s in [v] (rotation x, y, z, w, translation
/// x, y, z, one unused). An entry is an index into the e* lists. A layer
/// chains each joint's entries in order. Layers are numbers from 0, each over
/// the [joints] of the agent's skeleton. A layer is empty until its first
/// entry after [begin]. The kernels are [JointOps]' arithmetic operation for
/// operation with its exact slerp, rounding to float32 where it does, so
/// results are bit-identical.
final class PoseMixer {
  /// The value slots, 8 floats each.
  Float32List v = Float32List(8 * 1024);
  int _nv = _first;

  /// Slot 0 always holds the identity.
  static const identity = 0;

  // Slot 1: the intermediate of [_w1Twice].
  static const _tmp = 1;
  static const _first = 2;

  int _eCap = 1024;
  int _ne = 0;
  Int32List eSlot = Int32List(1024), ePri = Int32List(1024);
  Int32List eNext = Int32List(1024);
  Float64List eW = Float64List(1024), eMaskW = Float64List(1024);
  Float64List eAddMix = Float64List(1024);
  Uint8List eAdd = Uint8List(1024);

  /// The joints of each layer.
  int joints = 0;

  /// The first and last entry per layer and joint. The joints of each layer
  /// in the order of their first entries.
  Int32List _head = Int32List(0), _tail = Int32List(0);
  Int32List _touched = Int32List(0);
  Int32List _nTouched = Int32List(0), _stamps = Int32List(0);
  int _stamp = 0;

  int get usedValues => _nv;
  int get usedEntries => _ne;

  /// Starts an agent with [joints] joints a layer. Every slot, entry and
  /// layer is free after.
  void begin(int joints) {
    this.joints = joints;
    _nv = _first;
    _ne = 0;
    if (++_stamp == 0x40000000) {
      _stamps.fillRange(0, _stamps.length, 0);
      _stamp = 1;
    }
    final v = this.v;
    v.fillRange(0, 8, 0);
    v[3] = 1;
  }

  /// A new value slot, its contents undefined.
  @pragma('vm:prefer-inline')
  int slot() {
    final s = _nv;
    if ((s + 1) * 8 > v.length) _growValues();
    _nv = s + 1;
    return s;
  }

  // alloc: an agent with more values than any before
  void _growValues() {
    v = Float32List(v.length * 2)..setAll(0, v);
  }

  /// A slot holding the seven floats of [src] from [o].
  @pragma('vm:prefer-inline')
  int loadFrom(Float32List src, int o) {
    final s = slot();
    final v = this.v, d = s * 8;
    v[d] = src[o];
    v[d + 1] = src[o + 1];
    v[d + 2] = src[o + 2];
    v[d + 3] = src[o + 3];
    v[d + 4] = src[o + 4];
    v[d + 5] = src[o + 5];
    v[d + 6] = src[o + 6];
    return s;
  }

  // alloc-cold: tests
  /// A slot holding [j]'s values.
  int load(JointValue j) {
    final s = slot();
    final v = this.v, o = s * 8;
    v.setRange(o, o + 4, j.rotation.storage);
    v.setRange(o + 4, o + 7, j.translation.storage);
    return s;
  }

  // alloc-cold: tests
  /// Slot [s] as a new value.
  JointValue toValue(int s) {
    final o = s * 8;
    return JointValue(
      Quaternion(v[o], v[o + 1], v[o + 2], v[o + 3]),
      Vector3(v[o + 4], v[o + 5], v[o + 6]),
    );
  }

  // --- Layers --------------------------------------------------------------

  /// Makes layer [l] empty for this agent at its first use.
  @pragma('vm:prefer-inline')
  void _open(int l) {
    if (l >= _stamps.length) _growLayers(l + 1);
    if (_stamps[l] == _stamp) return;
    _stamps[l] = _stamp;
    _nTouched[l] = 0;
    final n = joints, b = l * n;
    if (b + n > _head.length) _growJoints(b + n);
    _head.fillRange(b, b + n, -1);
  }

  // alloc: more layers than any agent before
  void _growLayers(int n) {
    final c = math.max(n, _stamps.length * 2);
    _stamps = Int32List(c)..setRange(0, _stamps.length, _stamps);
    _nTouched = Int32List(c)..setRange(0, _nTouched.length, _nTouched);
  }

  // alloc: more layer joints than any agent before
  void _growJoints(int n) {
    final c = math.max(n, _head.length * 2);
    _head = Int32List(c)..setRange(0, _head.length, _head);
    _tail = Int32List(c)..setRange(0, _tail.length, _tail);
    _touched = Int32List(c)..setRange(0, _touched.length, _touched);
  }

  /// Whether joint [j] of layer [l] has entries.
  @pragma('vm:prefer-inline')
  bool has(int l, int j) =>
      l < _stamps.length && _stamps[l] == _stamp && _head[l * joints + j] >= 0;

  /// The first entry of joint [j] of layer [l], -1 for none.
  int headOf(int l, int j) => has(l, j) ? _head[l * joints + j] : -1;

  /// Appends an entry for joint [j] to layer [l].
  void addEntry(
    int l,
    int j,
    int slot,
    int priority,
    double weight,
    double additiveMix,
    bool additive,
    double maskWeight,
  ) {
    _open(l);
    final e = _ne;
    if (e == _eCap) _growEntries();
    _ne = e + 1;
    eSlot[e] = slot;
    ePri[e] = priority;
    eW[e] = weight;
    eMaskW[e] = maskWeight;
    eAddMix[e] = additiveMix;
    eAdd[e] = additive ? 1 : 0;
    eNext[e] = -1;
    final i = l * joints + j;
    if (_head[i] < 0) {
      _head[i] = e;
      _tail[i] = e;
      _touched[l * joints + _nTouched[l]++] = j;
    } else {
      eNext[_tail[i]] = e;
      _tail[i] = e;
    }
  }

  // alloc: an agent with more entries than any before
  void _growEntries() {
    final n = _eCap * 2;
    eSlot = Int32List(n)..setAll(0, eSlot);
    ePri = Int32List(n)..setAll(0, ePri);
    eNext = Int32List(n)..setAll(0, eNext);
    eW = Float64List(n)..setAll(0, eW);
    eMaskW = Float64List(n)..setAll(0, eMaskW);
    eAddMix = Float64List(n)..setAll(0, eAddMix);
    eAdd = Uint8List(n)..setAll(0, eAdd);
    _eCap = n;
  }

  // --- Mixing (mixJointParts) ----------------------------------------------

  // The last [mix]'s parts (a MixParts' fields).
  bool hasMain = false, hasAdditive = false;
  int main = 0, additive = 0;
  double coverage = 0, additiveMix = 1;

  var _sorted = Int32List(16);
  var _shownSlot = Int32List(16);
  var _shownW = Float64List(16);

  /// [mixJointParts] of joint [j]'s entries in layer [l], into [hasMain],
  /// [main], [coverage], [hasAdditive], [additive], [additiveMix].
  void mix(int l, int j) {
    final first = headOf(l, j);
    if (first < 0) {
      // No entries: an empty list's general mix.
      _parts(false, 0, 0.0, false, 0, 1.0);
      return;
    }
    // One live entry (most joints): the general path's arithmetic without
    // its sort and groups.
    if (eNext[first] < 0 && eW[first] >= 1e-5) {
      final w = eW[first];
      final mask = math.min(1.0, 1 - (1 - eAddMix[first]) * eMaskW[first]);
      if (eAdd[first] != 0) {
        _parts(
          false,
          0,
          0.0,
          true,
          _combineAdd(identity, _scaleAdd(eSlot[first], w * 1.0)),
          1.0 * mask,
        );
        return;
      }
      final sum = 0.0 + w;
      final cw = math.min(1.0, math.max(0.0, w));
      final cov = 0.0 + 1.0 * cw;
      _parts(
        true,
        _w1Twice(eSlot[first], w / sum, (1.0 * cw) / cov),
        cov,
        false,
        0,
        1.0 * mask,
      );
      return;
    }
    _general(first);
  }

  void _parts(
    bool hasMain,
    int main,
    double coverage,
    bool hasAdditive,
    int additive,
    double additiveMix,
  ) {
    this.hasMain = hasMain;
    this.main = main;
    this.coverage = coverage;
    this.hasAdditive = hasAdditive;
    this.additive = additive;
    this.additiveMix = additiveMix;
  }

  /// The live entries (weight ≥ 1e-5) of the chain from [first] by priority,
  /// highest first, ties in insertion order, into [_sorted]. Returns their
  /// count.
  int _sortLive(int first) {
    var n = 0;
    final pri = ePri, w = eW;
    for (var e = first; e >= 0; e = eNext[e]) {
      // Negated so that a NaN weight counts as dead, as the reference's
      // filter does.
      if (!(w[e] >= 1e-5)) continue;
      if (n == _sorted.length) {
        // alloc: a joint with more entries than any before
        _sorted = Int32List(n * 2)..setAll(0, _sorted);
      }
      final s = _sorted;
      // A stable insertion sort: an entry moves only past lower priorities.
      var i = n++;
      final p = pri[e];
      while (i > 0 && pri[s[i - 1]] < p) {
        s[i] = s[i - 1];
        i--;
      }
      s[i] = e;
    }
    return n;
  }

  /// [_mixJointGeneral] over the chain from [first].
  void _general(int first) {
    final n = _sortLive(first);
    final sorted = _sorted;
    final pri = ePri, w = eW, add = eAdd;
    var shownN = 0;
    var maxW = 0.0;
    for (var start = 0, end = 0; start < n; start = end) {
      final p = pri[sorted[start]];
      end = start + 1;
      while (end < n && pri[sorted[end]] == p) {
        end++;
      }
      var count = 0;
      var sum = 0.0, top = 0.0;
      var only = -1;
      for (var i = start; i < end; i++) {
        final e = sorted[i];
        if (add[e] != 0) continue;
        count++;
        only = e;
        sum = sum + w[e];
        top = math.max(top, w[e]);
      }
      if (count == 0) continue;
      final gw = math.min(1.0, top);
      final value = count == 1
          ? _w1(eSlot[only], w[only] / sum)
          : _weightedSumOf(start, end, sum);
      if (shownN == _shownSlot.length) {
        // alloc: a joint with more groups than any before
        _shownSlot = Int32List(shownN * 2)..setAll(0, _shownSlot);
        // alloc: a joint with more groups than any before
        _shownW = Float64List(shownN * 2)..setAll(0, _shownW);
      }
      _shownSlot[shownN] = value;
      _shownW[shownN++] = gw;
      maxW = math.max(maxW, gw);
      if (maxW > 0.99999) break;
    }
    var mixed = 0;
    if (shownN > 0) {
      var out = _w1(_shownSlot[shownN - 1], 1.0);
      for (var k = shownN - 2; k >= 0; k--) {
        final a = _shownW[k] / math.max(maxW, 1e-6);
        out = _w2(out, 1 - a, _shownSlot[k], a);
      }
      mixed = out;
    }
    final cov = maxW;
    var acc = identity;
    var any = false;
    var remA = 1.0;
    var mask = 1.0;
    for (var i = 0; i < n; i++) {
      final e = sorted[i];
      if (i > 0 && pri[sorted[i - 1]] != pri[e]) {
        remA *= mask;
        mask = 1.0;
      }
      if (add[e] != 0) {
        acc = _combineAdd(acc, _scaleAdd(eSlot[e], w[e] * remA));
        any = true;
      }
      mask = math.min(mask, 1 - (1 - eAddMix[e]) * eMaskW[e]);
    }
    if (n > 0) remA *= mask;
    _parts(shownN > 0, mixed, cov, any, any ? acc : 0, remA);
  }

  /// Mixes each joint of layer [from] and adds its parts to layer [to] as
  /// entries at [priority], the main at coverage × mask and the additive
  /// delta at mask. The mask of joint j is [mask] at [maskAt] + j, or 1 without a
  /// mask. [outerAdditiveMix] is the outer resource's and [maskScale] scales
  /// the entries' mask weights. Joints that the mask zeroes are not mixed.
  void addMixed(
    int from,
    int to,
    int priority,
    Float64List? mask,
    int maskAt,
    double outerAdditiveMix,
    double maskScale,
  ) {
    if (from >= _stamps.length || _stamps[from] != _stamp) return;
    final base = from * joints;
    for (var k = 0; k < _nTouched[from]; k++) {
      final j = _touched[base + k];
      final m = mask == null ? 1.0 : mask[maskAt + j];
      if (m <= 0) continue;
      mix(from, j);
      final am = outerAdditiveMix * additiveMix;
      if (hasMain && coverage * m >= 1e-5) {
        addEntry(to, j, main, priority, coverage * m, am, false, m * maskScale);
      }
      if (hasAdditive && m >= 1e-5) {
        addEntry(to, j, additive, priority, m, am, true, m * maskScale);
      }
    }
  }

  // --- Kernels (JointOps) --------------------------------------------------

  /// JointOps._accumulate into the value at [o] (an offset) from the value
  /// at [src] with weight [w], sign-aligned to the rotation at [first].
  @pragma('vm:prefer-inline')
  static void _acc(Float32List v, int o, int first, int src, double w) {
    final rx = v[src], ry = v[src + 1], rz = v[src + 2], rw = v[src + 3];
    final s =
        rx * v[first] +
                ry * v[first + 1] +
                rz * v[first + 2] +
                rw * v[first + 3] <
            0
        ? -w
        : w;
    final qx = v[o] + rx * s, qy = v[o + 1] + ry * s;
    final qz = v[o + 2] + rz * s, qw = v[o + 3] + rw * s;
    v[o] = qx;
    v[o + 1] = qy;
    v[o + 2] = qz;
    v[o + 3] = qw;
    // Vector3.addScaled.
    v[o + 6] = v[o + 6] + v[src + 6] * w;
    v[o + 5] = v[o + 5] + v[src + 5] * w;
    v[o + 4] = v[o + 4] + v[src + 4] * w;
  }

  @pragma('vm:prefer-inline')
  static void _zero(Float32List v, int o) {
    v[o] = 0;
    v[o + 1] = 0;
    v[o + 2] = 0;
    v[o + 3] = 0;
    v[o + 4] = 0;
    v[o + 5] = 0;
    v[o + 6] = 0;
  }

  /// JointOps._unit: a zero rotation is the identity, else Quaternion
  /// .normalize.
  @pragma('vm:prefer-inline')
  static void _unit(Float32List v, int o) {
    if (v[o] == 0 && v[o + 1] == 0 && v[o + 2] == 0 && v[o + 3] == 0) {
      v[o + 3] = 1;
      return;
    }
    normalize(v, o);
  }

  /// Quaternion.normalize of the rotation at [o] of [v].
  @pragma('vm:prefer-inline')
  static void normalize(Float32List v, int o) {
    final x = v[o], y = v[o + 1], z = v[o + 2], w = v[o + 3];
    final l = math.sqrt((x * x) + (y * y) + (z * z) + (w * w));
    if (l == 0.0) return;
    final d = 1.0 / l;
    v[o] = v[o] * d;
    v[o + 1] = v[o + 1] * d;
    v[o + 2] = v[o + 2] * d;
    v[o + 3] = v[o + 3] * d;
  }

  /// JointOps._w1.
  int _w1(int src, double w) {
    final s = slot();
    final v = this.v, o = s * 8, a = src * 8;
    _zero(v, o);
    _acc(v, o, a, a, w);
    _unit(v, o);
    return s;
  }

  /// JointOps._w1Twice.
  int _w1Twice(int src, double w1, double w2) {
    final v = this.v, t = _tmp * 8, a = src * 8;
    _zero(v, t);
    _acc(v, t, a, a, w1);
    _unit(v, t);
    return _w1(_tmp, w2);
  }

  /// JointOps._w2.
  int _w2(int a, double wa, int b, double wb) {
    final s = slot();
    final v = this.v, o = s * 8, ao = a * 8;
    _zero(v, o);
    _acc(v, o, ao, ao, wa);
    _acc(v, o, ao, b * 8, wb);
    _unit(v, o);
    return s;
  }

  /// JointOps.weightedSumOf over [_sorted][start, end) at wᵢ / [sum].
  int _weightedSumOf(int start, int end, double sum) {
    final s = slot();
    final v = this.v, o = s * 8;
    _zero(v, o);
    var first = -1;
    for (var i = start; i < end; i++) {
      final e = _sorted[i];
      if (eAdd[e] != 0) continue;
      final src = eSlot[e] * 8;
      if (first < 0) first = src;
      _acc(v, o, first, src, eW[e] / sum);
    }
    _unit(v, o);
    return s;
  }

  /// JointOps._scaleAdd: Qa ← slerp(identity, Qa, w), Ta ← w·Ta.
  int _scaleAdd(int d, double w) {
    final s = slot();
    final v = this.v, o = s * 8, i = d * 8;
    _slerpFromIdentity(v, o, i, w);
    v[o + 6] = v[i + 6];
    v[o + 5] = v[i + 5];
    v[o + 4] = v[i + 4];
    v[o + 6] = v[o + 6] * w;
    v[o + 5] = v[o + 5] * w;
    v[o + 4] = v[o + 4] * w;
    return s;
  }

  /// JointOps._slerpFromIdentityInto with the exact slerp: the rotation at
  /// [i] into [o].
  static void _slerpFromIdentity(Float32List v, int o, int i, double w) {
    final qw = v[i + 3];
    final neg = qw < 0;
    final rx = neg ? -v[i] : v[i], ry = neg ? -v[i + 1] : v[i + 1];
    final rz = neg ? -v[i + 2] : v[i + 2], rw = neg ? -qw : qw;
    // JointOps' zero and vector-less rotations: the identity.
    if (rx * rx + ry * ry + rz * rz < 1e-20) {
      v[o] = 0;
      v[o + 1] = 0;
      v[o + 2] = 0;
      v[o + 3] = 1;
      return;
    }
    JointOps.slerpScales(rw, w);
    final a = JointOps.slerpScale[0], b = JointOps.slerpScale[1];
    v[o] = rx * b;
    v[o + 1] = ry * b;
    v[o + 2] = rz * b;
    v[o + 3] = a + rw * b;
  }

  /// JointOps._combineAdd: (acc.q ⊗ d.q, acc.t + d.t).
  int _combineAdd(int acc, int d) {
    final s = slot();
    final v = this.v, o = s * 8, a = acc * 8, b = d * 8;
    mul(v, o, a, b);
    v[o + 6] = v[a + 6];
    v[o + 5] = v[a + 5];
    v[o + 4] = v[a + 4];
    v[o + 6] = v[o + 6] + v[b + 6];
    v[o + 5] = v[o + 5] + v[b + 5];
    v[o + 4] = v[o + 4] + v[b + 4];
    return s;
  }

  /// JointOps._mulInto: the Hamilton product of the rotations at [a] and
  /// [b] into [o], which is neither.
  @pragma('vm:prefer-inline')
  static void mul(Float32List v, int o, int a, int b) {
    final ax = v[a], ay = v[a + 1], az = v[a + 2], aw = v[a + 3];
    final bx = v[b], by = v[b + 1], bz = v[b + 2], bw = v[b + 3];
    v[o] = aw * bx + ax * bw + ay * bz - az * by;
    v[o + 1] = aw * by - ax * bz + ay * bw + az * bx;
    v[o + 2] = aw * bz + ax * by - ay * bx + az * bw;
    v[o + 3] = aw * bw - ax * bx - ay * by - az * bz;
  }

  /// JointOps.lerp: nlerp of the rotations, a.T + (b.T − a.T)·t.
  int lerp(int a, int b, double t) {
    final s = slot();
    final v = this.v, o = s * 8, ao = a * 8, bo = b * 8;
    final ax = v[ao], ay = v[ao + 1], az = v[ao + 2], aw = v[ao + 3];
    final bx = v[bo], by = v[bo + 1], bz = v[bo + 2], bw = v[bo + 3];
    final g = ax * bx + ay * by + az * bz + aw * bw < 0 ? -t : t;
    v[o] = ax * (1 - t) + bx * g;
    v[o + 1] = ay * (1 - t) + by * g;
    v[o + 2] = az * (1 - t) + bz * g;
    v[o + 3] = aw * (1 - t) + bw * g;
    normalize(v, o);
    // _d = (b.T − a.T)·t as a float32 Vector3, then a.T + _d.
    for (var k = 6; k >= 4; k--) {
      v[o + k] = v[bo + k];
      v[o + k] = v[o + k] - v[ao + k];
      v[o + k] = v[o + k] * t;
      v[o + k] = v[ao + k] + v[o + k];
    }
    return s;
  }

  // [rotate]'s scratch: u, t, the cross product, d.
  final _r = Float32List(16);

  /// JointOps.applyAdditiveTo with the bone's S [scale] and, with [adjusts],
  /// its R ([ax], [ay], [az], [aw]): T' = T + R·(S·(Q·Ta)), Q' = Q ⊗ Qa.
  int applyAdditive(
    int base,
    int acc,
    double scale,
    bool adjusts,
    double ax,
    double ay,
    double az,
    double aw,
  ) {
    final s = slot();
    final v = this.v, o = s * 8, b = base * 8, a = acc * 8;
    final r = _r;
    // d = rotate(base.q, acc.t)·scale, in r[12..14].
    rotate(r, 12, v[b], v[b + 1], v[b + 2], v[b + 3], v, a + 4);
    r[14] = r[14] * scale;
    r[13] = r[13] * scale;
    r[12] = r[12] * scale;
    mul(v, o, b, a);
    if (adjusts) {
      // _ad2 = rotate(adjust, d), in r[12..14] (d copied out first).
      r[8] = r[12];
      r[9] = r[13];
      r[10] = r[14];
      rotate(r, 12, ax, ay, az, aw, r, 8);
    }
    v[o + 6] = v[b + 6];
    v[o + 5] = v[b + 5];
    v[o + 4] = v[b + 4];
    v[o + 6] = v[o + 6] + r[14];
    v[o + 5] = v[o + 5] + r[13];
    v[o + 4] = v[o + 4] + r[12];
    return s;
  }

  /// [JointOps.applyAdditive] with the ops of a bone as a value, for tests.
  int applyAdditiveOps(int base, int acc, double scale, Quaternion? adjust) =>
      applyAdditive(
        base,
        acc,
        scale,
        adjust != null,
        adjust?.x ?? 0,
        adjust?.y ?? 0,
        adjust?.z ?? 0,
        adjust?.w ?? 1,
      );

  /// The composition (p.q ⊗ v.q, rotate(p.q, v.t) + p.t) of the value at
  /// slot [p] onto slot [v] into a new slot, as a private look node turns
  /// its host.
  int compose(int p, int vs) {
    final s = slot();
    final v = this.v, o = s * 8, a = p * 8, b = vs * 8;
    mul(v, o, a, b);
    final r = _r;
    rotate(r, 12, v[a], v[a + 1], v[a + 2], v[a + 3], v, b + 4);
    // Vector3's + makes a new vector of the sums.
    v[o + 4] = r[12] + v[a + 4];
    v[o + 5] = r[13] + v[a + 5];
    v[o + 6] = r[14] + v[a + 6];
    return s;
  }

  /// JointOps._rotateInto: q·(vx, vy, vz)·q⁻¹ (the vector at [vi] of [vs])
  /// into [r][o..o+2], each step rounded as Vector3's operators do. Uses
  /// [r][0..7] as scratch.
  static void rotate(
    Float32List r,
    int o,
    double qx,
    double qy,
    double qz,
    double qw,
    Float32List vs,
    int vi,
  ) {
    // u = (q.x, q.y, q.z) (float32 already); t = (u × v)·2 in r[0..2].
    final vx = vs[vi], vy = vs[vi + 1], vz = vs[vi + 2];
    r[2] = qx * vy - qy * vx;
    r[1] = qz * vx - qx * vz;
    r[0] = qy * vz - qz * vy;
    r[2] = r[2] * 2;
    r[1] = r[1] * 2;
    r[0] = r[0] * 2;
    final tx = r[0], ty = r[1], tz = r[2];
    // out = v + t·w.
    r[6] = tz;
    r[5] = ty;
    r[4] = tx;
    r[6] = r[6] * qw;
    r[5] = r[5] * qw;
    r[4] = r[4] * qw;
    r[o + 2] = vz;
    r[o + 1] = vy;
    r[o] = vx;
    r[o + 2] = r[o + 2] + r[6];
    r[o + 1] = r[o + 1] + r[5];
    r[o] = r[o] + r[4];
    // out += u × t.
    r[6] = qx * ty - qy * tx;
    r[5] = qz * tx - qx * tz;
    r[4] = qy * tz - qz * ty;
    r[o + 2] = r[o + 2] + r[6];
    r[o + 1] = r[o + 1] + r[5];
    r[o] = r[o] + r[4];
  }
}
