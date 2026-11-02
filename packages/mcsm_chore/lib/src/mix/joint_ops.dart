// Joint values, their per-frame arena, and how they blend.
part of 'mixer.dart';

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
