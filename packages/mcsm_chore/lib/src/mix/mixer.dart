import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_math/libm.dart' as libm;
import 'package:mcsm_snap/mcsm_snap.dart';
import 'package:vector_math/vector_math.dart';

import '../slice/slice_index.dart' show SkeletonData, skeletonRestOrigin;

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
  T value;
  int priority;

  /// The controller's effective contribution.
  double weight;

  /// The weight its mask applies with: the entry's own (mask · contribution
  /// · parent), which for a nested mixer's main is its bone mask, not the
  /// covered weight (REPORT-transform-values: `1 + (r.additiveMix ·
  /// ctrl.additiveMix − 1) · w`).
  double maskWeight;

  /// The controller's 1 − `additive(t)`: an entry masks lower additive layers
  /// by 1 − (1 − additiveMix)·weight.
  double additiveMix;

  /// The value is a delta (value flag 0x10000), applied after the pose.
  bool additive;
}

/// How a value type blends. Additive deltas are scaled, accumulated, then
/// applied once to the mixed value (SklNode::Update takes pose and additive
/// pose separately, 0x68c960).
abstract class MixOps<T> {
  const MixOps();

  /// Σ wᵢ·vᵢ for weights that sum to 1.
  T weightedSum(List<(T, double)> items);

  /// `weightedSum([(v, w)])`; an override must give the same result (perf:
  /// without the list).
  T weighted1(T v, double w) => weightedSum([(v, w)]);

  /// `weightedSum([(a, wa), (b, wb)])`, likewise.
  T weighted2(T a, double wa, T b, double wb) =>
      weightedSum([(a, wa), (b, wb)]);

  /// `weighted1(weighted1(v, w1), w2)`; an override must give the same
  /// result (perf: without the intermediate value).
  T weighted1Twice(T v, double w1, double w2) =>
      weighted1(weighted1(v, w1), w2);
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
  double weighted1(double v, double w) => 0.0 + v * w;
  @override
  double weighted2(double a, double wa, double b, double wb) =>
      0.0 + a * wa + b * wb;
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

/// Strings, bools, symbols, handles: values that don't blend. [topGroup]
/// picks the mixer: false is the String/bool one (the half rule,
/// [_stepParts]); true the `Handle<T>` one, where the highest live priority
/// group wins at any weight.
class StepOps<T> extends MixOps<T> {
  const StepOps({this.topGroup = false});

  /// `AnimationMixer<Handle<T>>::ComputeValue` (the template family at
  /// 0x8f0cb0–0x90ca51, e.g. 0x8f16b0): per priority group the last live
  /// entry (weight > 1e-5) at the group's largest weight, a group above
  /// 0.99999 ends the walk, and the result is the highest group's value
  /// (0x8f1c43–0x8f1d05 overwrites from the lowest group up), with no
  /// weight test; the output weight is the largest group weight. [EXE;
  /// ORACLE 2026-11-01, Wine oracle: Ep106 clues `cs_outroInvestigation_1`'s
  /// master, the nested `cs_portraits_1_toEMBED` (priority 1000) brings
  /// its "Lens - Current Lens" lens_100mm over the outer chore's lens_70mm
  /// (priority 10, weight 1) at master 6.90127, weight 0.1, three
  /// hundredths of a millisecond into its contribution ramp.]
  final bool topGroup;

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
  JointValue(this.rotation, this.translation) : scratch = false;
  JointValue.identity()
    : rotation = Quaternion.identity(),
      translation = Vector3.zero(),
      scratch = false;
  JointValue._scratch()
    : rotation = Quaternion(0, 0, 0, 0),
      translation = Vector3.zero(),
      scratch = true;
  final Quaternion rotation;
  final Vector3 translation;

  /// A [JointArena] value: valid until the arena's next reset (the chore
  /// engine's next frame); [kept] copies it out.
  final bool scratch;

  /// This value, or an owned copy of it when it is a [scratch] one (the same
  /// float32 bits).
  JointValue get kept => scratch
      ? JointValue(Quaternion.copy(rotation), Vector3.copy(translation))
      : this;
}

/// One frame's intermediate joint values (perf: the chore engine made
/// ~43,000 a frame in TownFairHall, each a JointValue, a Quaternion and a
/// Vector3 with their Float32Lists, nearly all dead by the frame's end).
/// While an arena is [jointArena], [JointOps] and clip sampling write their
/// results into its values instead of new ones; [reset] recycles them all,
/// so a value must be [JointValue.kept] where it outlives the frame.
final class JointArena {
  final _values = <JointValue>[];
  int _next = 0;

  /// Debug: [reset] overwrites every handed-out value with NaN, so a read
  /// of a recycled value shows in the output (fingerprints).
  bool poison = false;

  JointValue take() {
    if (_next < _values.length) return _values[_next++];
    final v = JointValue._scratch();
    _values.add(v);
    _next++;
    return v;
  }

  /// Every value handed out since the last reset is free again.
  void reset() {
    if (poison) {
      for (var i = 0; i < _next; i++) {
        _values[i].rotation.setValues(
          double.nan,
          double.nan,
          double.nan,
          double.nan,
        );
        _values[i].translation.setValues(double.nan, double.nan, double.nan);
      }
    }
    _next = 0;
  }

  int get used => _next;
}

/// The arena [JointOps] and clip sampling write into (null: new values).
JointArena? jointArena;

/// A value to write a result into: the arena's when one is active, else new.
@pragma('vm:prefer-inline')
JointValue freshJoint() =>
    jointArena?.take() ?? JointValue(Quaternion(0, 0, 0, 0), Vector3.zero());

class JointOps extends MixOps<JointValue> {
  /// [scale] and [adjust] are the bone's S and R (visual.md "Animation → bone
  /// transforms"); they carry a stored-space additive delta onto a local pose.
  const JointOps({this.scale = 1, this.adjust});

  final double scale;
  final Quaternion? adjust;

  @override
  JointValue weightedSum(List<(JointValue, double)> items) {
    final first = items.first.$1.rotation;
    final out = freshJoint();
    final q = out.rotation..setValues(0, 0, 0, 0);
    final t = out.translation..setZero();
    for (final (v, w) in items) {
      _accumulate(q, t, first, v, w);
    }
    _unit(q);
    return out;
  }

  /// [weightedSum] over the non-additive entries of [sorted][start, end)
  /// at weights wᵢ / [sum] (perf: no list of records).
  JointValue weightedSumOf(
    List<MixEntry<JointValue>> sorted,
    int start,
    int end,
    double sum,
  ) {
    Quaternion? first;
    final out = freshJoint();
    final q = out.rotation..setValues(0, 0, 0, 0);
    final t = out.translation..setZero();
    for (var i = start; i < end; i++) {
      final e = sorted[i];
      if (e.additive) continue;
      first ??= e.value.rotation;
      _accumulate(q, t, first, e.value, e.weight / sum);
    }
    _unit(q);
    return out;
  }

  /// One item of [weightedSum].
  @pragma('vm:prefer-inline')
  static void _accumulate(
    Quaternion q,
    Vector3 t,
    Quaternion first,
    JointValue v,
    double w,
  ) {
    // Sign-align to the first so q and −q don't cancel.
    final r = v.rotation;
    final s = _dot(r, first) < 0 ? -w : w;
    q.setValues(q.x + r.x * s, q.y + r.y * s, q.z + r.z * s, q.w + r.w * s);
    t.addScaled(v.translation, w);
  }

  @override
  JointValue weighted1(JointValue v, double w) => _w1(v, w);

  // The overrides' bodies as non-overriding members (perf: a call through
  // these takes no generic covariance check; the specialised joint mixer
  // calls them).
  static JointValue _w1(JointValue v, double w) {
    final out = freshJoint();
    final q = out.rotation..setValues(0, 0, 0, 0);
    final t = out.translation..setZero();
    _accumulate(q, t, v.rotation, v, w);
    _unit(q);
    return out;
  }

  // The intermediate of [weighted1Twice]: float32 storage like any
  // Quaternion and Vector3, so it rounds as a fresh one does.
  static final _q1 = Quaternion(0, 0, 0, 0);
  static final _t1 = Vector3.zero();
  static final _v1 = JointValue(_q1, _t1);
  static final _d = Vector3.zero();

  @override
  JointValue weighted1Twice(JointValue v, double w1, double w2) =>
      _w1Twice(v, w1, w2);

  static JointValue _w1Twice(JointValue v, double w1, double w2) {
    _q1.setValues(0, 0, 0, 0);
    _t1.setZero();
    _accumulate(_q1, _t1, v.rotation, v, w1);
    _unit(_q1);
    return _w1(_v1, w2);
  }

  @override
  JointValue weighted2(JointValue a, double wa, JointValue b, double wb) =>
      _w2(a, wa, b, wb);

  static JointValue _w2(JointValue a, double wa, JointValue b, double wb) {
    final out = freshJoint();
    final q = out.rotation..setValues(0, 0, 0, 0);
    final t = out.translation..setZero();
    _accumulate(q, t, a.rotation, a, wa);
    _accumulate(q, t, a.rotation, b, wb);
    _unit(q);
    return out;
  }

  /// The mixer's output rotation, normalised (0x9ed610). A zero rotation
  /// (a zero-rotation targeted-blocking T over an absolute clip mover)
  /// comes out as exactly identity, never a degenerate matrix; vector_math's
  /// normalize leaves it at zero [ORACLE 2026-10-18, narrative.md].
  static Quaternion _unit(Quaternion q) {
    if (q.x == 0 && q.y == 0 && q.z == 0 && q.w == 0) {
      return q..setValues(0, 0, 0, 1);
    }
    return q..normalize();
  }

  /// a.T + (b.T − a.T)·t, each step rounded to float32 as Vector3's
  /// operators do, without their temporaries.
  @override
  JointValue lerp(JointValue a, JointValue b, double t) {
    final out = freshJoint();
    _nlerpInto(out.rotation, a.rotation, b.rotation, t);
    out.translation
      ..setFrom(a.translation)
      ..add(
        _d
          ..setFrom(b.translation)
          ..sub(a.translation)
          ..scale(t),
      );
    return out;
  }

  /// One shared identity: the mixer only reads it (combineAdditive makes a
  /// new value), so it needs no copy per mix.
  @override
  JointValue get additiveIdentity => _identity;
  static final _identity = JointValue.identity();

  /// Qa ← slerp(identity, Qa, w), Ta ← w·Ta (0x83c310).
  @override
  JointValue scaleAdditive(JointValue d, double w) => _scaleAdd(d, w);

  static JointValue _scaleAdd(JointValue d, double w) {
    final out = freshJoint();
    _slerpFromIdentityInto(out.rotation, d.rotation, w);
    out.translation
      ..setFrom(d.translation)
      ..scale(w);
    return out;
  }

  /// INFERRED: deltas stack in priority order.
  @override
  JointValue combineAdditive(JointValue acc, JointValue d) =>
      _combineAdd(acc, d);

  static JointValue _combineAdd(JointValue acc, JointValue d) {
    final out = freshJoint();
    _mulInto(out.rotation, acc.rotation, d.rotation);
    out.translation
      ..setFrom(acc.translation)
      ..add(d.translation);
    return out;
  }

  /// T' = T + Q·Ta, Q' = Q ⊗ Qa in stored space (0x68c960); on a local pose
  /// the delta is scaled into it: T' = T + R·(S·(Q·Ta)) (INFERRED order).
  @override
  JointValue applyAdditive(JointValue base, JointValue acc) =>
      applyAdditiveTo(base, acc);

  /// [applyAdditive] without the override's covariance check.
  JointValue applyAdditiveTo(JointValue base, JointValue acc) {
    final d = _rotateInto(_ad, base.rotation, acc.translation)..scale(scale);
    final out = freshJoint();
    _mulInto(out.rotation, base.rotation, acc.rotation);
    out.translation
      ..setFrom(base.translation)
      ..add(adjust == null ? d : _rotateInto(_ad2, adjust!, d));
    return out;
  }

  static final _ad = Vector3.zero(), _ad2 = Vector3.zero();

  /// The Hamilton product a ⊗ b.
  static Quaternion mul(Quaternion a, Quaternion b) =>
      _mulInto(Quaternion(0, 0, 0, 0), a, b);

  /// [mul] into [out] ([out] must be neither [a] nor [b]).
  static Quaternion _mulInto(Quaternion out, Quaternion a, Quaternion b) =>
      out..setValues(
        a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y,
        a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x,
        a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w,
        a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z,
      );

  /// The active rotation q·v·q⁻¹ (vector_math's `rotated` applies the
  /// conjugate).
  ///
  /// v + t·w + u × t with t = 2·(u × v), each step rounded to float32 as
  /// Vector3's operators do; only the result is a new vector.
  static Vector3 rotate(Quaternion q, Vector3 v) =>
      _rotateInto(Vector3.zero(), q, v);

  /// [rotate] into [out] ([out] must not be [v]).
  static Vector3 _rotateInto(Vector3 out, Quaternion q, Vector3 v) {
    final u = _ru..setValues(q.x, q.y, q.z);
    final t = u.crossInto(v, _rt)..scale(2);
    out
      ..setFrom(v)
      ..add(
        _rs
          ..setFrom(t)
          ..scale(q.w),
      );
    return out..add(u.crossInto(t, _rs));
  }

  static final _ru = Vector3.zero(), _rt = Vector3.zero();
  static final _rs = Vector3.zero();

  @pragma('vm:prefer-inline')
  static double _dot(Quaternion a, Quaternion b) =>
      a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w;

  static Quaternion _nlerpInto(
    Quaternion out,
    Quaternion a,
    Quaternion b,
    double t,
  ) {
    final s = _dot(a, b) < 0 ? -t : t;
    return out
      ..setValues(
        a.x * (1 - t) + b.x * s,
        a.y * (1 - t) + b.y * s,
        a.z * (1 - t) + b.z * s,
        a.w * (1 - t) + b.w * s,
      )
      ..normalize();
  }

  /// slerp(identity, q, w) into [out] ([out] must not be [q]): r = q in the
  /// w ≥ 0 hemisphere (negation is exact), the axis r.xyz / sin(half) as
  /// float32, then [quatAxisAngle]'s arithmetic.
  static Quaternion _slerpFromIdentityInto(
    Quaternion out,
    Quaternion q,
    double w,
  ) {
    // A rotation of (near) zero length is the identity: 0x83c310 tests
    // |q|² − 1e-20 ≥ 0 before its slerp (0x675830) and uses (0, 0, 0, 1)
    // otherwise [EXE]. S1's cam_camCutscene_driveSlow_add.anm keys
    // (0, 0, 0, 0) rotations; the exe's camera keeps its own rotation under
    // it (Ep106 Basement cs_outroBasement_2 [ORACLE 2026-11-01, ep106c]),
    // where a zero axis here gave (0, 0, 0, cos(πw/2)) and, at weight 1, a
    // zero camera rotation. Unit inputs are left as they are.
    if (q.x * q.x + q.y * q.y + q.z * q.z + q.w * q.w < 1e-20) {
      return out..setValues(0, 0, 0, 1);
    }
    // A rotation with no vector part is no rotation: the exe's slerp from
    // the identity of (0, 0, 0, w) (0x675830) stays on the w axis whatever
    // |w|. Such a w comes from a key segment between a zero key and the
    // identity, e.g. cam_camCutscene_driveSlow_add's 1.4667 → 1.5 →
    // 1.5333 → 1.5667 s (linear segments slerp (0, 0, 0, 0) to the identity
    // unnormalised, 0x5bdde0). The axis below divided a zero vector by
    // sin(half) and the angle 2·acos(w) gave (0, 0, 0, cos(…)), a scaled
    // quaternion that turned the camera ~2° for the frames in those
    // windows: Ep108 palace cs_collateralPrisoners_7 shook at 20.18–20.21
    // and 20.25–20.28 s where the exe's camera stays smooth [ORACLE
    // 2026-11-02, Wine, ep108a] (run 20261101-195923 dump 14).
    if (q.x * q.x + q.y * q.y + q.z * q.z < 1e-20) {
      return out..setValues(0, 0, 0, 1);
    }
    final neg = q.w < 0;
    final rx = neg ? -q.x : q.x, ry = neg ? -q.y : q.y;
    final rz = neg ? -q.z : q.z, rw = neg ? -q.w : q.w;
    // rw.clamp(-1.0, 1.0) without the call: double.clamp compares through
    // compareTo, so NaN (greater than everything there) gives the upper bound.
    final c = rw.isNaN ? 1.0 : (rw < -1.0 ? -1.0 : (rw > 1.0 ? 1.0 : rw));
    final angle = 2 * libm.acos(c);
    // math.max(0, h) without the int/double compare (int 0 only when h < 0,
    // and sqrt of 0 and 0.0 agree; NaN passes through either way).
    final h = 1 - rw * rw;
    final sinHalf = math.sqrt(h < 0 ? 0.0 : h);
    if (sinHalf < 1e-7) return out..setValues(0, 0, 0, 1);
    final axis = _axis
      ..setValues(rx, ry, rz)
      ..scale(1.0 / sinHalf);
    return _axisAngleInto(out, axis, angle * w);
  }

  static final _axis = Vector3.zero();
}

/// A mixer's output before it meets a base value: the shown layers' value
/// normalised to [coverage] (= 1 − what's left for the layers below), and the
/// accumulated additive delta. A nested mixer enters its parent as [entries]
/// (REPORT-chore-nesting.md §1: nested per-name mixers are entries of the
/// parent's mixers under the resource controller).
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
  /// its groups' masks (out.additiveMix = grpAddMin · remAdd,
  /// REPORT-transform-values): as an outer entry it masks the outer mixer's
  /// lower additive layers too.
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
    if (ops is LocationOps) {
      return _locationParts(entries as List<MixEntry<Object?>>) as MixParts<T>;
    }
    if (ops.stepped) return _stepParts(entries, ops);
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
    final coverage = 0.0 + 1.0 * w;
    return MixParts._(
      true,
      ops.weighted1Twice(e.value, e.weight / sum, (1.0 * w) / coverage),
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
  final out = <MixEntry<T>>[];
  for (final e in entries) {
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
  // (AnimationMixer 0x9ed610's stop test); each a normalised weighted sum
  // at its largest weight (blendGroup 0x9ecb30).
  final shown = <(T, double)>[];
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
    shown.add((
      count == 1
          ? ops.weighted1(only!.value, only.weight / sum)
          : ops.weightedSum([
              for (var i = start; i < end; i++)
                if (!sorted[i].additive)
                  (sorted[i].value, sorted[i].weight / sum),
            ]),
      w,
    ));
    maxW = math.max(maxW, w);
    if (maxW > 0.99999) break;
  }
  // combine (0x9ed2d0): the lowest group is the base; each higher group
  // lerps in by its weight / the maximum; the output weight is the maximum.
  T? mixed;
  if (shown.isNotEmpty) {
    var out = ops.weighted1(shown.last.$1, 1.0);
    for (var k = shown.length - 2; k >= 0; k--) {
      final a = shown[k].$2 / math.max(maxW, 1e-6);
      out = ops.weighted2(out, 1 - a, shown[k].$1, a);
    }
    mixed = out;
  }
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
MixParts<T> _stepParts<T>(List<MixEntry<T>> sorted, MixOps<T> ops) {
  final top = ops is StepOps<T> && ops.topGroup;
  // The groups (value, weight) in scratch arrays, and no closure or
  // iterator (perf4: this ran per stepped key per layer each frame).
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
    return MixParts.none();
  }
  var pick = gv[n - 1] as T;
  for (var k = n - 2; k >= 0; k--) {
    if (top || gw[k] / math.max(maxW, 1e-6) >= 0.5) pick = gv[k] as T;
  }
  gv.fillRange(0, n, null);
  return MixParts._(true, pick, maxW, false, null);
}

/// `Scene: Location Info` values (`AnimationMixer<LocationInfo>`, vtable
/// 0xc60e84, ComputeValue 0x92d470 through 0x931fb0). [EXE; ORACLE
/// 2026-11-02, Wine oracle, ep108a: Ep108 snowy village, obj_bookOpenable
/// under Slab's free walk and the gladiator journal idle]
class LocationOps extends StepOps<Object?> {
  const LocationOps();
}

/// The Location Info mixer (0x92d470) as the exe behaves [ORACLE]: the
/// live entries are walked by priority from the lowest up (ties in
/// insertion order; the walk order is INFERRED from the results below, the
/// code reading of the list order is open), grouped by priority; a group's value is its last entry's (0x402770 per entry), at
/// the group's largest weight. Each entry's mask, 1 − (1 − additiveMix) ·
/// weight (0x92db24), is min'd into its group's; closing a group multiplies
/// the remaining additive by it (0x92d5d8), and a group above 0.99999 ends
/// the walk once that remainder is under 1e-5 (0x92d894). The result is the
/// last full group (weight above 0.99999) walked, or the last group walked
/// when none is full (0x92de1e–0x92de4e copies it, attachment and all; the
/// others only blend their world placement into it, 0x92dec0–0x92e136, not
/// modelled: S1's props under two Location Info controllers have a mover
/// that sets the node's local transform anyway). A higher chore fading in
/// takes the attachment only at full weight: the gladiator idle at
/// priority 5 over the Slab book idle at 0 leaves the book on Slab at
/// contributions 0.1–0.9 (its placement moved by under 6 cm) and detaches
/// it at 1 [ORACLE 2026-11-02, data/evidence/ep108a/scripts/exe-bookexp6.txt].
/// So a dialog's crossfade into a clone of its chore keeps the old
/// instance's attachments until the clone is full (Ep106 swamp
/// skeletonArrowDodge's arrows, Ep105 jungle stopClosingDoors' sword).
///
/// So a lower-priority chore whose resource keys `additive` 1 (mask 0)
/// holds a prop's attachment against every chore above it: Ep108's free
/// walk keeps Lukas's journal in Slab's hands under the use_Slab blocker's
/// `skM1_idle_gladiatorHoldsLukasJournal`, whose clip attaches it to
/// "GladiatorMaleA" (no such agent; the port had detached it to the scene
/// origin, run 20261101-195923 dumps 8, 9). The exe: the idle played over
/// the free walk at priority −999, −500 or 0 (even with the free walk at
/// contribution 0.3, or a live GladiatorMaleA agent) leaves the book on
/// Slab; at −1000 (one group, the idle last) or alone it detaches it; over
/// a top-level Slab book idle (no additive) at 0 the higher one wins either
/// way round.
MixParts<Object?> _locationParts(List<MixEntry<Object?>> entries) {
  // Live entries by priority ascending, ties in insertion order.
  final sorted = <MixEntry<Object?>>[];
  for (final e in entries) {
    if (!(e.weight >= 1e-5) || e.additive) continue;
    var i = sorted.length;
    sorted.add(e);
    while (i > 0 && sorted[i - 1].priority > e.priority) {
      sorted[i] = sorted[i - 1];
      i--;
    }
    sorted[i] = e;
  }
  if (sorted.isEmpty) return MixParts.none();
  Object? value, full;
  var hasFull = false;
  var weight = 0.0, maxW = 0.0, remA = 1.0;
  for (var start = 0, end = 0; start < sorted.length; start = end) {
    final p = sorted[start].priority;
    end = start;
    var w = 0.0, mask = 1.0;
    Object? v;
    while (end < sorted.length && sorted[end].priority == p) {
      final e = sorted[end++];
      w = math.max(w, e.weight);
      mask = math.min(mask, 1 - (1 - e.additiveMix) * e.maskWeight);
      v = e.value;
    }
    value = v;
    weight = math.min(1.0, w);
    if (weight > 0.99999) {
      full = v;
      hasFull = true;
    }
    maxW = math.max(maxW, weight);
    remA *= mask;
    if (weight > 0.99999 && remA < 1e-5) break;
  }
  return MixParts._(true, hasFull ? full : value, maxW, false, null, remA);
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

/// vector_math's `Quaternion.axisAngle`, with sin and cos from mcsm_math (the
/// same bits on every platform).
Quaternion quatAxisAngle(Vector3 axis, double radians) =>
    _axisAngleInto(Quaternion(0, 0, 0, 0), axis, radians);

Quaternion _axisAngleInto(Quaternion out, Vector3 axis, double radians) {
  final len = axis.length;
  if (len == 0.0) return out..setValues(0, 0, 0, 0);
  final halfSin = libm.sin(radians * 0.5) / len;
  return out..setValues(
    axis.x * halfSin,
    axis.y * halfSin,
    axis.z * halfSin,
    libm.cos(radians * 0.5),
  );
}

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
final _sortedScratch = <MixEntry<JointValue>>[];
final _shownValues = <JointValue>[];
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
  for (final e in entries) {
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

/// Adds the joint value codec to [reg] (by identity: the engine's held
/// values are written in place, and which list holds which value matters).
void registerMixerSnap(SnapRegistry reg) {
  reg.codec<JointValue>(
    'chore.JointValue',
    writeNew: (w, o) {
      // A skeleton joint's rest value: by its skeleton and joint.
      if (skeletonRestOrigin(o) case (final sk, final i)) {
        w
          ..byte(2)
          ..ref(sk)
          ..uint(i);
        return;
      }
      w.byte(o.scratch ? 1 : 0);
      w.ref(o.rotation);
      w.ref(o.translation);
    },
    make: (r) {
      final kind = r.byte();
      if (kind == 2) return r.ref<SkeletonData>().joints[r.uint()].rest;
      final q = r.ref<Quaternion>(), t = r.ref<Vector3>();
      if (kind == 0) return JointValue(q, t);
      final v = JointValue._scratch();
      v.rotation.setFrom(q);
      v.translation.setFrom(t);
      return v;
    },
  );
}
