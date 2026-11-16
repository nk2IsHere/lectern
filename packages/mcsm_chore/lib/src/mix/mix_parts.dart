// The value mixer: priority groups, coverage and additive layers.
part of 'mixer.dart';

/// A mixer's output before it meets a base value: the shown layers' value
/// normalised to [coverage] (= 1 − what's left for the layers below), and the
/// accumulated additive delta. A nested mixer enters its parent as [entries]
/// (nested per-name mixers are entries of the parent's mixers under the
/// resource controller).
class MixParts<T> {
  MixParts._(
    this.hasMain,
    this._main,
    this.coverage,
    this.hasAdditive,
    this._additive, [
    this.additiveMix = 1,
  ]);
  static MixParts<T> none<T>() => MixParts<T>._(false, null, 0, false, null);

  bool hasMain, hasAdditive;
  T? _main, _additive;
  double coverage;

  /// What this mixer leaves of the additive layers below it, the product of
  /// its groups' masks (out.additiveMix = grpAddMin · remAdd): as an outer
  /// entry it masks the outer mixer's lower additive layers too.
  double additiveMix;

  T? get main => _main;
  T? get additive => _additive;

  /// As entries of an outer mixer at [priority]: the main at weight
  /// coverage × [mask], the additive delta at weight [mask]; both mask lower
  /// additive layers by this mixer's [additiveMix] times the outer
  /// resource's [additiveMix] (r.additiveMix · ctrl.additiveMix).
  List<MixEntry<T>> entries({
    required int priority,
    double mask = 1,
    double additiveMix = 1,
    double maskScale = 1,
  }) => addEntriesTo(
    <MixEntry<T>>[],
    priority: priority,
    mask: mask,
    additiveMix: additiveMix,
    maskScale: maskScale,
  );

  /// Appends [entries] to [out] (perf: no list per call); returns [out].
  List<MixEntry<T>> addEntriesTo(
    List<MixEntry<T>> out, {
    required int priority,
    double mask = 1,
    double additiveMix = 1,
    double maskScale = 1,
  }) {
    if (hasMain && coverage * mask >= 1e-5) {
      out.add(
        MixEntry(
          _main as T,
          priority: priority,
          weight: coverage * mask,
          additiveMix: additiveMix * this.additiveMix,
          maskWeight: mask * maskScale,
        ),
      );
    }
    if (hasAdditive && mask >= 1e-5) {
      out.add(
        MixEntry(
          _additive as T,
          priority: priority,
          weight: mask,
          additiveMix: additiveMix * this.additiveMix,
          additive: true,
          maskWeight: mask * maskScale,
        ),
      );
    }
    return out;
  }
}

/// Mixes one value's entries (traced for floats, [INF] for other types; see
/// formats/telltale/chore-mixing.md, "Priority mixers and bone groups"):
/// - entries under 1e-5 weight are dropped; the rest group by priority, highest
///   first, ties in insertion order;
/// - a group is Σ(wᵢ/Σw)·vᵢ with weight W = min(1, max wᵢ); groups are taken
///   highest first until the running maximum weight exceeds 0.99999, then
///   combined bottom-up: the lowest group is the base and each higher group
///   lerps in by W / maxW; the output weight (coverage) is maxW. A chore
///   faded to w scales its output, not its groups' relative weights;
/// - additive entries add aᵢ·wᵢ·remA, where each group scales remA for the
///   groups below it by min(1 − (1 − additiveMixᵢ)·wᵢ).
MixParts<T> mixParts<T>(List<MixEntry<T>> entries, MixOps<T> ops) {
  // One live entry (most joints and keys): the general path's arithmetic
  // without its lists, sort and groups (perf, episode).
  if (entries.length == 1 && entries[0].weight >= 1e-5) {
    final e = entries[0];
    if (ops is LocationOps) {
      return _locationParts(entries as List<MixEntry<Object?>>) as MixParts<T>;
    }
    if (ops.stepped) return _stepParts(entries, ops);
    final mask = math.min(1.0, 1 - (1 - e.additiveMix) * e.maskWeight);
    if (e.additive) {
      return _madeParts(
        false,
        null,
        0.0,
        true,
        ops.combineAdditive(
          ops.additiveIdentity,
          ops.scaleAdditive(e.value, e.weight * 1.0),
        ),
        1.0 * mask,
      );
    }
    final sum = 0.0 + e.weight;
    final w = math.min(1.0, math.max(0.0, e.weight));
    final coverage = 0.0 + 1.0 * w;
    // Both weights are 1 for a live entry (x / x): the value itself where
    // the ops can give it (perf: a boxed weight pair and a new value per
    // mixed key a frame).
    final w1 = e.weight / sum, w2 = (1.0 * w) / coverage;
    return _madeParts(
      true,
      w1 == 1.0 && w2 == 1.0
          ? ops.weightedWhole(e.value)
          : ops.weighted1Twice(e.value, w1, w2),
      coverage,
      false,
      null,
      1.0 * mask,
    );
  }
  return mixPartsGeneral(entries, ops);
}

/// The live entries (weight ≥ 1e-5) by priority, highest first, ties in
/// insertion order: [entries] itself when it already is that list.
List<MixEntry<T>> _sortedLive<T>(List<MixEntry<T>> entries) {
  var ordered = true;
  for (var i = 0; i < entries.length; i++) {
    final e = entries[i];
    // (Negated so a NaN weight counts as dead, as the reference's filter.)
    if (!(e.weight >= 1e-5) ||
        (i > 0 && entries[i - 1].priority < e.priority)) {
      ordered = false;
      break;
    }
  }
  if (ordered) return entries;
  // A stable insertion sort (an entry moves only past lower priorities):
  // the one order (priority, then index) the reference's sort gives.
  // In kept scratch for the property mixers (their T is Object?; read
  // within the mix; perf: a list per mixed key with several entries).
  final Object scratch = _sortScratch;
  final List<MixEntry<T>> out = scratch is List<MixEntry<T>>
      ? (scratch..clear())
      : <MixEntry<T>>[];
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

final _sortScratch = KeptList<MixEntry<Object?>>();

/// [mixPartsGeneral]'s shown groups: each one's value and weight (perf: a
/// list of records per mixed key).
final _mixShownValues = KeptList<Object?>();
var _mixShownWeights = Float64List(16);

/// [mixParts] for any entries (the reference its fast path matches).
MixParts<T> mixPartsGeneral<T>(List<MixEntry<T>> entries, MixOps<T> ops) {
  if (ops is LocationOps) {
    return _locationParts(entries as List<MixEntry<Object?>>) as MixParts<T>;
  }
  final sorted = _sortedLive(entries);
  if (ops.stepped) return _stepParts(sorted, ops);
  // The priority groups as [start, end) runs of [sorted].
  final n = sorted.length;
  // The groups, highest first, until the running maximum weight is full
  // (the AnimationMixer's stop test); each a normalised weighted sum at its
  // largest weight (blendGroup).
  final shownV = _mixShownValues..clear();
  var shownW = _mixShownWeights;
  var maxW = 0.0;
  for (var start = 0, end = 0; start < n; start = end) {
    final p = sorted[start].priority;
    end = start + 1;
    while (end < n && sorted[end].priority == p) {
      end++;
    }
    var count = 0;
    var sum = 0.0, top = 0.0;
    MixEntry<T>? only;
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
    if (shownV.length == shownW.length) {
      shownW = _mixShownWeights = Float64List(shownW.length * 2)
        ..setAll(0, shownW);
    }
    shownW[shownV.length] = w;
    shownV.add(
      count == 1
          ? ops.weighted1(only!.value, only.weight / sum)
          : ops.weightedSum([
              for (var i = start; i < end; i++)
                if (!sorted[i].additive)
                  (sorted[i].value, sorted[i].weight / sum),
            ]),
    );
    maxW = math.max(maxW, w);
    if (maxW > 0.99999) break;
  }
  // combine: the lowest group is the base; each higher group
  // lerps in by its weight / the maximum; the output weight is the maximum.
  T? mixed;
  final shownN = shownV.length;
  if (shownN != 0) {
    var out = ops.weighted1(shownV[shownN - 1] as T, 1.0);
    for (var k = shownN - 2; k >= 0; k--) {
      final a = shownW[k] / math.max(maxW, 1e-6);
      out = ops.weighted2(out, 1 - a, shownV[k] as T, a);
    }
    mixed = out;
  }
  shownV.clear();
  final coverage = maxW;
  var acc = ops.additiveIdentity;
  var any = false;
  var remA = 1.0;
  var mask = 1.0;
  for (var i = 0; i < n; i++) {
    final e = sorted[i];
    // A new priority group: the last group's mask scales what's left.
    if (i > 0 && sorted[i - 1].priority != e.priority) {
      remA *= mask;
      mask = 1.0;
    }
    if (e.additive) {
      acc = ops.combineAdditive(
        acc,
        ops.scaleAdditive(e.value, e.weight * remA),
      );
      any = true;
    }
    mask = math.min(mask, 1 - (1 - e.additiveMix) * e.maskWeight);
  }
  if (n > 0) remA *= mask;
  return _madeParts(shownN != 0, mixed, coverage, any, any ? acc : null, remA);
}

/// The String/bool mixer: per priority group the last
/// kept entry's value at the group's largest weight; additive values never
/// show; a group above 0.99999 stops the walk. The pick is the highest group
/// whose weight is at least half the largest, else the lowest group walked.
MixParts<T> _stepParts<T>(List<MixEntry<T>> sorted, MixOps<T> ops) {
  final top = ops is StepOps<T> && ops.topGroup;
  // The groups (value, weight) in scratch arrays, and no closure or
  // iterator (perf: this runs per stepped key per layer each frame).
  var gv = _stepValues, gw = _stepWeights;
  var n = 0;
  T? value;
  var weight = 0.0;
  var has = false;
  // (Not a nullable int: comparing with one boxed every entry's priority.)
  var priority = 0, first = true;
  for (var i = 0; i < sorted.length; i++) {
    final e = sorted[i];
    if (first || e.priority != priority) {
      first = false;
      // close
      if (has) {
        if (n == gw.length) {
          gv = _stepValues = [...gv, ...List<Object?>.filled(n, null)];
          gw = _stepWeights = Float64List(n * 2)..setAll(0, gw);
        }
        gv[n] = value;
        gw[n] = weight;
        n++;
      }
      has = false;
      weight = 0;
      if (n > 0 && gw[n - 1] > 0.99999) break;
      priority = e.priority;
    }
    if (e.additive) continue;
    value = e.value;
    weight = math.max(weight, e.weight);
    has = true;
  }
  if (n == 0 || gw[n - 1] <= 0.99999) {
    // close
    if (has) {
      if (n == gw.length) {
        gv = _stepValues = [...gv, ...List<Object?>.filled(n, null)];
        gw = _stepWeights = Float64List(n * 2)..setAll(0, gw);
      }
      gv[n] = value;
      gw[n] = weight;
      n++;
    }
  }
  var maxW = 0.0;
  for (var k = 0; k < n; k++) {
    maxW = math.max(maxW, gw[k]);
  }
  if (n == 0 || maxW <= 0) {
    gv.fillRange(0, n, null);
    return _madeParts<T>(false, null, 0, false, null, 1);
  }
  var pick = gv[n - 1] as T;
  for (var k = n - 2; k >= 0; k--) {
    if (top || gw[k] / math.max(maxW, 1e-6) >= 0.5) pick = gv[k] as T;
  }
  gv.fillRange(0, n, null);
  return _madeParts(true, pick, maxW, false, null, 1);
}

/// The object the next [mixParts] result is written into (a property
/// slot's own, for one call; null: a new one): its readers take the result
/// within the frame (perf: a MixParts per mixed key a frame).
MixParts<Object?>? mixPartsInto;

/// `MixParts._(...)`, into [mixPartsInto] when one of this type is set.
MixParts<T> _madeParts<T>(
  bool hasMain,
  T? main,
  double coverage,
  bool hasAdditive,
  T? additive,
  double additiveMix,
) {
  final into = mixPartsInto;
  if (into is MixParts<T>) {
    mixPartsInto = null;
    return into
      ..hasMain = hasMain
      .._main = main
      ..coverage = coverage
      ..hasAdditive = hasAdditive
      .._additive = additive
      ..additiveMix = additiveMix;
  }
  return MixParts<T>._(
    hasMain,
    main,
    coverage,
    hasAdditive,
    additive,
    additiveMix,
  );
}

/// [_stepParts]' scratch groups (one isolate runs it at a time; it doesn't
/// recurse).
List<Object?> _stepValues = List<Object?>.filled(16, null);
Float64List _stepWeights = Float64List(16);

/// [parts] over [base]: the main lerps from the base by its coverage (a full
/// cover replaces it, as SklNode::Update does above 0.999999), then the
/// additive delta applies.
T finishMix<T>(MixParts<T> parts, T base, MixOps<T> ops) {
  // A String/bool mixer's value stands whenever anything is live.
  if (ops.stepped) return parts.hasMain ? parts._main as T : base;
  var r = base;
  if (parts.hasMain) {
    r = parts.coverage >= 1 - 1e-5
        ? parts._main as T
        : ops.lerp(base, parts._main as T, parts.coverage);
  }
  return parts.hasAdditive ? ops.applyAdditive(r, parts._additive as T) : r;
}

/// [finishMix] without the additive part: the blended absolute value (what
/// SklNode::Update stores as "current" before the additive layer; the
/// look-at's stage 0 reads it).
T finishMain<T>(MixParts<T> parts, T base, MixOps<T> ops) {
  if (ops.stepped) return parts.hasMain ? parts._main as T : base;
  if (!parts.hasMain) return base;
  return parts.coverage >= 1 - 1e-5
      ? parts._main as T
      : ops.lerp(base, parts._main as T, parts.coverage);
}

/// Mixes one value from its entries over [base] ([mixParts], [finishMix]).
T mixValues<T>(List<MixEntry<T>> entries, T base, MixOps<T> ops) =>
    finishMix(mixParts(entries, ops), base, ops);
