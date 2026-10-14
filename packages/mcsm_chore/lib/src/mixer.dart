import 'dart:math' as math;

import 'package:vector_math/vector_math.dart';

/// One input of a value mixer: a resource's value under its controller
/// (research/2026-10-10/sp3/REPORT-chores.md §5–6).
class MixEntry<T> {
  MixEntry(
    this.value, {
    this.priority = 0,
    this.weight = 1,
    this.additiveMix = 1,
    this.additive = false,
    double? maskWeight,
  }) : maskWeight = maskWeight ?? weight;
  final T value;
  final int priority;

  /// The controller's effective contribution.
  final double weight;

  /// The weight its mask applies with: the entry's own (mask · contribution
  /// · parent), which for a nested mixer's main is its bone mask, not the
  /// covered weight (REPORT-transform-values: `1 + (r.additiveMix ·
  /// ctrl.additiveMix − 1) · w`).
  final double maskWeight;

  /// The controller's 1 − `additive(t)`: an entry masks lower additive layers
  /// by 1 − (1 − additiveMix)·weight.
  final double additiveMix;

  /// The value is a delta (value flag 0x10000), applied after the pose.
  final bool additive;
}

/// How a value type blends. Additive deltas are scaled, accumulated, then
/// applied once to the mixed value (SklNode::Update takes pose and additive
/// pose separately, 0x68c960).
abstract class MixOps<T> {
  const MixOps();

  /// Σ wᵢ·vᵢ for weights that sum to 1.
  T weightedSum(List<(T, double)> items);
  T lerp(T a, T b, double t);
  T get additiveIdentity;
  T scaleAdditive(T delta, double w);
  T combineAdditive(T acc, T delta);
  T applyAdditive(T base, T acc);

  /// Non-numeric values don't blend: the top entry wins.
  bool get stepped => false;
}

class FloatOps extends MixOps<double> {
  const FloatOps();
  @override
  double weightedSum(List<(double, double)> items) =>
      items.fold(0.0, (s, i) => s + i.$1 * i.$2);
  @override
  double lerp(double a, double b, double t) => a + (b - a) * t;
  @override
  double get additiveIdentity => 0;
  @override
  double scaleAdditive(double delta, double w) => delta * w;
  @override
  double combineAdditive(double acc, double delta) => acc + delta;
  @override
  double applyAdditive(double base, double acc) => base + acc;
}

/// Strings, bools, symbols, handles: the highest-priority entry with weight
/// wins (INFERRED §12).
class StepOps<T> extends MixOps<T> {
  const StepOps();
  @override
  bool get stepped => true;
  @override
  T weightedSum(List<(T, double)> items) => items.first.$1;
  @override
  T lerp(T a, T b, double t) => t < 0.5 ? a : b;
  @override
  T get additiveIdentity => throw UnsupportedError('stepped values');
  @override
  T scaleAdditive(T delta, double w) => delta;
  @override
  T combineAdditive(T acc, T delta) => delta;
  @override
  T applyAdditive(T base, T acc) => base;
}

/// A joint's rotation and translation in the skeleton's stored space.
class JointValue {
  JointValue(this.rotation, this.translation);
  JointValue.identity()
    : rotation = Quaternion.identity(),
      translation = Vector3.zero();
  final Quaternion rotation;
  final Vector3 translation;
}

class JointOps extends MixOps<JointValue> {
  /// [scale] and [adjust] are the bone's S and R (visual.md "Animation → bone
  /// transforms"); they carry a stored-space additive delta onto a local pose.
  const JointOps({this.scale = 1, this.adjust});

  final double scale;
  final Quaternion? adjust;

  @override
  JointValue weightedSum(List<(JointValue, double)> items) {
    final first = items.first.$1.rotation;
    final q = Quaternion(0, 0, 0, 0);
    final t = Vector3.zero();
    for (final (v, w) in items) {
      // Sign-align to the first so q and −q don't cancel.
      final r = v.rotation;
      final s = _dot(r, first) < 0 ? -w : w;
      q.setValues(q.x + r.x * s, q.y + r.y * s, q.z + r.z * s, q.w + r.w * s);
      t.addScaled(v.translation, w);
    }
    return JointValue(q..normalize(), t);
  }

  @override
  JointValue lerp(JointValue a, JointValue b, double t) => JointValue(
    _nlerp(a.rotation, b.rotation, t),
    a.translation + (b.translation - a.translation) * t,
  );

  @override
  JointValue get additiveIdentity => JointValue.identity();

  /// Qa ← slerp(identity, Qa, w), Ta ← w·Ta (0x83c310).
  @override
  JointValue scaleAdditive(JointValue d, double w) =>
      JointValue(_slerpFromIdentity(d.rotation, w), d.translation * w);

  /// INFERRED: deltas stack in priority order.
  @override
  JointValue combineAdditive(JointValue acc, JointValue d) => JointValue(
    mul(acc.rotation, d.rotation),
    acc.translation + d.translation,
  );

  /// T' = T + Q·Ta, Q' = Q ⊗ Qa in stored space (0x68c960); on a local pose
  /// the delta is scaled into it: T' = T + R·(S·(Q·Ta)) (INFERRED order).
  @override
  JointValue applyAdditive(JointValue base, JointValue acc) {
    final d = rotate(base.rotation, acc.translation)..scale(scale);
    return JointValue(
      mul(base.rotation, acc.rotation),
      base.translation + (adjust == null ? d : rotate(adjust!, d)),
    );
  }

  /// The Hamilton product a ⊗ b.
  static Quaternion mul(Quaternion a, Quaternion b) => Quaternion(
    a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y,
    a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x,
    a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w,
    a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z,
  );

  /// The active rotation q·v·q⁻¹ (vector_math's `rotated` applies the
  /// conjugate).
  static Vector3 rotate(Quaternion q, Vector3 v) {
    final u = Vector3(q.x, q.y, q.z);
    final t = u.cross(v)..scale(2);
    return v + t * q.w + u.cross(t);
  }

  static double _dot(Quaternion a, Quaternion b) =>
      a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w;

  static Quaternion _nlerp(Quaternion a, Quaternion b, double t) {
    final s = _dot(a, b) < 0 ? -t : t;
    return Quaternion(
      a.x * (1 - t) + b.x * s,
      a.y * (1 - t) + b.y * s,
      a.z * (1 - t) + b.z * s,
      a.w * (1 - t) + b.w * s,
    )..normalize();
  }

  static Quaternion _slerpFromIdentity(Quaternion q, double w) {
    final r = q.w < 0 ? -q : q.clone();
    final angle = 2 * math.acos(r.w.clamp(-1.0, 1.0));
    final sinHalf = math.sqrt(math.max(0, 1 - r.w * r.w));
    if (sinHalf < 1e-7) return Quaternion.identity();
    final axis = Vector3(r.x, r.y, r.z) / sinHalf;
    return Quaternion.axisAngle(axis, angle * w);
  }
}

/// A mixer's output before it meets a base value: the shown layers' value
/// normalised to [coverage] (= 1 − what's left for the layers below), and the
/// accumulated additive delta. A nested mixer enters its parent as [entries]
/// (REPORT-chore-nesting.md §1: nested per-name mixers are entries of the
/// parent's mixers under the resource controller).
class MixParts<T> {
  const MixParts._(
    this.hasMain,
    this._main,
    this.coverage,
    this.hasAdditive,
    this._additive, [
    this.additiveMix = 1,
  ]);
  static MixParts<T> none<T>() => MixParts<T>._(false, null, 0, false, null);

  final bool hasMain, hasAdditive;
  final T? _main, _additive;
  final double coverage;

  /// What this mixer leaves of the additive layers below it, the product of
  /// its groups' masks (out.additiveMix = grpAddMin · remAdd,
  /// REPORT-transform-values): as an outer entry it masks the outer mixer's
  /// lower additive layers too.
  final double additiveMix;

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
  }) => [
    if (hasMain && coverage * mask >= 1e-5)
      MixEntry(
        _main as T,
        priority: priority,
        weight: coverage * mask,
        additiveMix: additiveMix * this.additiveMix,
        maskWeight: mask,
      ),
    if (hasAdditive && mask >= 1e-5)
      MixEntry(
        _additive as T,
        priority: priority,
        weight: mask,
        additiveMix: additiveMix * this.additiveMix,
        additive: true,
      ),
  ];
}

/// Mixes one value's entries (§6, PROVEN for floats at 0x926aa0; INFERRED for
/// other types):
/// - entries under 1e-5 weight are dropped; the rest group by priority, highest
///   first, ties in insertion order (0x6b3680);
/// - a group is Σ(wᵢ/Σw)·vᵢ with weight W = min(1, max wᵢ); groups are taken
///   highest first until the running maximum weight exceeds 0.99999, then
///   combined bottom-up: the lowest group is the base and each higher group
///   lerps in by W / maxW; the output weight (coverage) is maxW (combine
///   0x9ed2d0, REPORT-transform-values §3). A chore faded to w scales its
///   output, not its groups' relative weights;
/// - additive entries add aᵢ·wᵢ·remA, where each group scales remA for the
///   groups below it by min(1 − (1 − additiveMixᵢ)·wᵢ).
MixParts<T> mixParts<T>(List<MixEntry<T>> entries, MixOps<T> ops) {
  // One live entry (most joints and keys): the general path's arithmetic
  // without its lists, sort and groups (perf, episode).
  if (entries.length == 1 && entries[0].weight >= 1e-5) {
    final e = entries[0];
    if (ops.stepped) return _stepParts(entries);
    final mask = math.min(1.0, 1 - (1 - e.additiveMix) * e.maskWeight);
    if (e.additive) {
      return MixParts._(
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
    final g = ops.weightedSum([(e.value, e.weight / sum)]);
    final coverage = 0.0 + 1.0 * w;
    return MixParts._(
      true,
      ops.weightedSum([(g, (1.0 * w) / coverage)]),
      coverage,
      false,
      null,
      1.0 * mask,
    );
  }
  return mixPartsGeneral(entries, ops);
}

/// [mixParts] for any entries (the reference its fast path matches).
MixParts<T> mixPartsGeneral<T>(List<MixEntry<T>> entries, MixOps<T> ops) {
  final live =
      [
        for (final (i, e) in entries.indexed)
          if (e.weight >= 1e-5) (i, e),
      ]..sort((a, b) {
        final c = b.$2.priority.compareTo(a.$2.priority);
        return c != 0 ? c : a.$1.compareTo(b.$1);
      });
  final sorted = [for (final (_, e) in live) e];
  if (ops.stepped) return _stepParts(sorted);
  final groups = <List<MixEntry<T>>>[];
  for (final e in sorted) {
    if (groups.isEmpty || groups.last.first.priority != e.priority) {
      groups.add([e]);
    } else {
      groups.last.add(e);
    }
  }
  // The groups, highest first, until the running maximum weight is full
  // (AnimationMixer 0x9ed610's stop test); each a normalised weighted sum
  // at its largest weight (blendGroup 0x9ecb30).
  final shown = <(T, double)>[];
  var maxW = 0.0;
  for (final g in groups) {
    final main = [
      for (final e in g)
        if (!e.additive) e,
    ];
    if (main.isEmpty) continue;
    final sum = main.fold(0.0, (s, e) => s + e.weight);
    final w = math.min(1.0, main.fold(0.0, (m, e) => math.max(m, e.weight)));
    shown.add((
      ops.weightedSum([for (final e in main) (e.value, e.weight / sum)]),
      w,
    ));
    maxW = math.max(maxW, w);
    if (maxW > 0.99999) break;
  }
  // combine (0x9ed2d0): the lowest group is the base; each higher group
  // lerps in by its weight / the maximum; the output weight is the maximum.
  T? mixed;
  if (shown.isNotEmpty) {
    var out = ops.weightedSum([(shown.last.$1, 1.0)]);
    for (var k = shown.length - 2; k >= 0; k--) {
      final a = shown[k].$2 / math.max(maxW, 1e-6);
      out = ops.weightedSum([(out, 1 - a), (shown[k].$1, a)]);
    }
    mixed = out;
  }
  final coverage = maxW;
  var acc = ops.additiveIdentity;
  var any = false;
  var remA = 1.0;
  for (final g in groups) {
    var mask = 1.0;
    for (final e in g) {
      if (e.additive) {
        acc = ops.combineAdditive(
          acc,
          ops.scaleAdditive(e.value, e.weight * remA),
        );
        any = true;
      }
      mask = math.min(mask, 1 - (1 - e.additiveMix) * e.maskWeight);
    }
    remA *= mask;
  }
  return MixParts._(
    shown.isNotEmpty,
    mixed,
    coverage,
    any,
    any ? acc : null,
    remA,
  );
}

/// The String/bool mixer (0x92c5d0 / 0x9253d0): per priority group the last
/// kept entry's value at the group's largest weight; additive values never
/// show; a group above 0.99999 stops the walk. The pick is the highest group
/// whose weight is at least half the largest, else the lowest group walked.
MixParts<T> _stepParts<T>(List<MixEntry<T>> sorted) {
  final groups = <(T, double)>[];
  T? value;
  var weight = 0.0;
  var has = false;
  int? priority;
  void close() {
    if (has) groups.add((value as T, weight));
    has = false;
    weight = 0;
  }

  for (final e in sorted) {
    if (e.priority != priority) {
      close();
      if (groups.isNotEmpty && groups.last.$2 > 0.99999) break;
      priority = e.priority;
    }
    if (e.additive) continue;
    value = e.value;
    weight = math.max(weight, e.weight);
    has = true;
  }
  if (groups.isEmpty || groups.last.$2 <= 0.99999) close();
  final maxW = groups.fold(0.0, (m, g) => math.max(m, g.$2));
  if (groups.isEmpty || maxW <= 0) return MixParts.none();
  var pick = groups.last.$1;
  for (var k = groups.length - 2; k >= 0; k--) {
    if (groups[k].$2 / math.max(maxW, 1e-6) >= 0.5) pick = groups[k].$1;
  }
  return MixParts._(true, pick, maxW, false, null);
}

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
/// SklNode::Update stores as "current" before the additive layer, 0x68cd07;
/// the look-at's stage 0 reads it).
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

/// One skeleton pose input: a value per joint (null where the entry has none)
/// and an optional per-bone weight mask (resource groups, §7).
class PoseEntry {
  PoseEntry(
    this.pose, {
    this.priority = 0,
    this.weight = 1,
    this.additiveMix = 1,
    this.additive = false,
    this.boneMask,
  });
  final List<JointValue?> pose;
  final int priority;
  final double weight, additiveMix;
  final bool additive;
  final List<double>? boneMask;
}

/// Mixes a pose joint by joint with weight × mask[j] (INFERRED to follow the
/// float mixer, §6).
List<JointValue> mixPose(List<PoseEntry> entries, List<JointValue> rest) => [
  for (var j = 0; j < rest.length; j++)
    mixValues(
      [
        for (final e in entries)
          if (j < e.pose.length && e.pose[j] != null)
            MixEntry(
              e.pose[j]!,
              priority: e.priority,
              weight: e.weight * (e.boneMask?[j] ?? 1),
              additiveMix: e.additiveMix,
              additive: e.additive,
            ),
      ],
      rest[j],
      const JointOps(),
    ),
];
