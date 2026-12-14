// The joint mixer, specialised for JointValue.
part of 'mixer.dart';

// --- Joint mixing, specialised (perf) --------------------------------------
// The chore engine mixes tens of thousands of joint values a frame. These are
// mixParts/addEntriesTo for JointValue with JointOps: the same arithmetic in
// the same order, without the generic version's dispatch-table calls, type
// checks, boxed doubles, records and per-call lists, and (while a pool is
// active, inside ChoreEngine.evaluate) without allocating entries or parts.

/// One frame's joint mix entries and parts, recycled by [reset].
final class JointMixPool {
  final _entries = <MixEntry<JointValue>>[];
  int _e = 0;
  final _parts = <MixParts<JointValue>>[];
  int _p = 0;

  MixEntry<JointValue> entry(
    JointValue value,
    int priority,
    double weight,
    double additiveMix,
    bool additive,
    double maskWeight,
  ) {
    if (_e < _entries.length) {
      return _entries[_e++]
        ..value = value
        ..priority = priority
        ..weight = weight
        ..additiveMix = additiveMix
        ..additive = additive
        ..maskWeight = maskWeight;
    }
    final m = MixEntry<JointValue>(
      value,
      priority: priority,
      weight: weight,
      additiveMix: additiveMix,
      additive: additive,
      maskWeight: maskWeight,
    );
    _entries.add(m);
    _e++;
    return m;
  }

  MixParts<JointValue> parts(
    bool hasMain,
    JointValue? main,
    double coverage,
    bool hasAdditive,
    JointValue? additive,
    double additiveMix,
  ) {
    if (_p < _parts.length) {
      return _parts[_p++]
        ..hasMain = hasMain
        .._main = main
        ..coverage = coverage
        ..hasAdditive = hasAdditive
        .._additive = additive
        ..additiveMix = additiveMix;
    }
    final m = MixParts<JointValue>._(
      hasMain,
      main,
      coverage,
      hasAdditive,
      additive,
      additiveMix,
    );
    _parts.add(m);
    _p++;
    return m;
  }

  /// Debug: [reset] overwrites the recycled entries and parts with NaN
  /// weights, so a read of one shows in the output.
  bool poison = false;

  void reset() {
    if (poison) {
      for (var i = 0; i < _e; i++) {
        _entries[i]
          ..weight = double.nan
          ..maskWeight = double.nan
          ..additiveMix = double.nan;
      }
      for (var i = 0; i < _p; i++) {
        _parts[i]
          ..coverage = double.nan
          ..additiveMix = double.nan;
      }
    }
    _e = 0;
    _p = 0;
  }
}

/// The pool joint entries and parts come from (null: new ones).
JointMixPool? jointMixPool;

/// `MixEntry<JointValue>(...)` (from the pool when one is active).
@pragma('vm:prefer-inline')
MixEntry<JointValue> jointEntry(
  JointValue value, {
  int priority = 0,
  double weight = 1,
  double additiveMix = 1,
  bool additive = false,
  double? maskWeight,
}) {
  final pool = jointMixPool;
  if (pool != null) {
    return pool.entry(
      value,
      priority,
      weight,
      additiveMix,
      additive,
      maskWeight ?? weight,
    );
  }
  return MixEntry<JointValue>(
    value,
    priority: priority,
    weight: weight,
    additiveMix: additiveMix,
    additive: additive,
    maskWeight: maskWeight,
  );
}

@pragma('vm:prefer-inline')
MixParts<JointValue> _jointParts(
  bool hasMain,
  JointValue? main,
  double coverage,
  bool hasAdditive,
  JointValue? additive,
  double additiveMix,
) =>
    jointMixPool?.parts(
      hasMain,
      main,
      coverage,
      hasAdditive,
      additive,
      additiveMix,
    ) ??
    MixParts<JointValue>._(
      hasMain,
      main,
      coverage,
      hasAdditive,
      additive,
      additiveMix,
    );

/// [MixParts.addEntriesTo] for joint parts (entries from the pool).
void addJointEntriesTo(
  MixParts<JointValue> p,
  List<MixEntry<JointValue>> out, {
  required int priority,
  double mask = 1,
  double additiveMix = 1,
  double maskScale = 1,
}) {
  if (p.hasMain && p.coverage * mask >= 1e-5) {
    out.add(
      jointEntry(
        p._main!,
        priority: priority,
        weight: p.coverage * mask,
        additiveMix: additiveMix * p.additiveMix,
        maskWeight: mask * maskScale,
      ),
    );
  }
  if (p.hasAdditive && mask >= 1e-5) {
    out.add(
      jointEntry(
        p._additive!,
        priority: priority,
        weight: mask,
        additiveMix: additiveMix * p.additiveMix,
        additive: true,
        maskWeight: mask * maskScale,
      ),
    );
  }
}

/// [mixParts] for joints with [ops].
MixParts<JointValue> mixJointParts(
  List<MixEntry<JointValue>> entries,
  JointOps ops,
) {
  if (entries.length == 1 && entries[0].weight >= 1e-5) {
    final e = entries[0];
    final mask = math.min(1.0, 1 - (1 - e.additiveMix) * e.maskWeight);
    if (e.additive) {
      return _jointParts(
        false,
        null,
        0.0,
        true,
        JointOps._combineAdd(
          JointOps._identity,
          JointOps._scaleAdd(e.value, e.weight * 1.0),
        ),
        1.0 * mask,
      );
    }
    final sum = 0.0 + e.weight;
    final w = math.min(1.0, math.max(0.0, e.weight));
    final coverage = 0.0 + 1.0 * w;
    return _jointParts(
      true,
      JointOps._w1Twice(e.value, e.weight / sum, (1.0 * w) / coverage),
      coverage,
      false,
      null,
      1.0 * mask,
    );
  }
  return _mixJointGeneral(entries, ops);
}

// Scratch for [_mixJointGeneral] (not re-entered: JointOps never mixes).
final _sortedScratch = KeptList<MixEntry<JointValue>>();
final _shownValues = KeptList<JointValue>();
var _shownWeights = Float64List(16);

/// [_sortedLive] for joints, into a scratch list when it must sort.
List<MixEntry<JointValue>> _sortedLiveJoints(
  List<MixEntry<JointValue>> entries,
) {
  var ordered = true;
  for (var i = 0; i < entries.length; i++) {
    final e = entries[i];
    if (!(e.weight >= 1e-5) ||
        (i > 0 && entries[i - 1].priority < e.priority)) {
      ordered = false;
      break;
    }
  }
  if (ordered) return entries;
  final out = _sortedScratch..clear();
  for (var k = 0; k < entries.length; k++) {
    final e = entries[k];
    if (!(e.weight >= 1e-5)) continue;
    var i = out.length;
    out.add(e);
    while (i > 0 && out[i - 1].priority < e.priority) {
      out[i] = out[i - 1];
      i--;
    }
    out[i] = e;
  }
  return out;
}

/// [mixPartsGeneral] for joints with [ops].
MixParts<JointValue> _mixJointGeneral(
  List<MixEntry<JointValue>> entries,
  JointOps ops,
) {
  final sorted = _sortedLiveJoints(entries);
  final n = sorted.length;
  final shownV = _shownValues..clear();
  var shownN = 0;
  var maxW = 0.0;
  for (var start = 0, end = 0; start < n; start = end) {
    final p = sorted[start].priority;
    end = start + 1;
    while (end < n && sorted[end].priority == p) {
      end++;
    }
    var count = 0;
    var sum = 0.0, top = 0.0;
    MixEntry<JointValue>? only;
    for (var i = start; i < end; i++) {
      final e = sorted[i];
      if (e.additive) continue;
      count++;
      only = e;
      sum = sum + e.weight;
      top = math.max(top, e.weight);
    }
    if (count == 0) continue;
    final w = math.min(1.0, top);
    shownV.add(
      count == 1
          ? JointOps._w1(only!.value, only.weight / sum)
          : ops.weightedSumOf(sorted, start, end, sum),
    );
    if (shownN == _shownWeights.length) {
      _shownWeights = Float64List(shownN * 2)..setAll(0, _shownWeights);
    }
    _shownWeights[shownN++] = w;
    maxW = math.max(maxW, w);
    if (maxW > 0.99999) break;
  }
  JointValue? mixed;
  if (shownN > 0) {
    var out = JointOps._w1(shownV[shownN - 1], 1.0);
    for (var k = shownN - 2; k >= 0; k--) {
      final a = _shownWeights[k] / math.max(maxW, 1e-6);
      out = JointOps._w2(out, 1 - a, shownV[k], a);
    }
    mixed = out;
  }
  final coverage = maxW;
  var acc = JointOps._identity;
  var any = false;
  var remA = 1.0;
  var mask = 1.0;
  for (var i = 0; i < n; i++) {
    final e = sorted[i];
    if (i > 0 && sorted[i - 1].priority != e.priority) {
      remA *= mask;
      mask = 1.0;
    }
    if (e.additive) {
      acc = JointOps._combineAdd(
        acc,
        JointOps._scaleAdd(e.value, e.weight * remA),
      );
      any = true;
    }
    mask = math.min(mask, 1 - (1 - e.additiveMix) * e.maskWeight);
  }
  if (n > 0) remA *= mask;
  return _jointParts(shownN > 0, mixed, coverage, any, any ? acc : null, remA);
}
