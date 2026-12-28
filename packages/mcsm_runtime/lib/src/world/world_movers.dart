// Mover::UpdateAll's arithmetic for one agent, in kept values.
part of 'world.dart';

/// A Mover's anchor (Mover+0x50) and last written transform (Mover+0x10),
/// the record's own values, written in place.
final class _MoverState {
  _MoverState(this.agent, this.anchor, this.written);
  String agent;
  final JointValue anchor, written;
}

/// The node's transform, the next anchor, the frame's output and the scratch
/// of their products.
final _nodeQ = Quaternion(0, 0, 0, 1), _nextQ = Quaternion(0, 0, 0, 1);
final _outQ = Quaternion(0, 0, 0, 1), _mulQ = Quaternion(0, 0, 0, 1);
final _nodeT = Vector3.zero(), _nextT = Vector3.zero(), _outT = Vector3.zero();
final _relT = Vector3.zero(), _relD = Vector3.zero(), _lerpT = Vector3.zero();
final _addD = Vector3.zero(), _addD2 = Vector3.zero();

extension _WorldMovers on AgentWorld {
  /// This frame's Mover of [agent] over its state [s] ([AgentWorld.update]),
  /// the same products as [AgentWorld.blend] and [JointOps.applyAdditive]
  /// computed into kept values.
  void _move(_WorldAgent r, String agent, AgentState? s, double dt) {
    final add = s?.moverAdditive;
    final rel = s?.relative;
    final tr = s?.moverTransient;
    final trAdd = s?.moverTransientAdditive;
    final held = r.mover;
    final before = r.moverWeight;
    if (slice.fixes) r.moverWeight = s?.mover == null ? 0 : s!.moverWeight;
    if (s?.mover == null &&
        add == null &&
        rel == null &&
        tr == null &&
        trAdd == null &&
        held == null) {
      return;
    }
    final nq = _nodeQ, nt = _nodeT, xq = _nextQ, xt = _nextT;
    if (!_anchorInto(agent, nq, nt)) _sceneLocalInto(agent, nq, nt);
    // Step 2: the anchor is re-based on the node when something else moved
    // it since the Mover last wrote it (exact rotation, |Δt|² ≥ 1e-8).
    if (held != null && _sameParts(nq, nt, held.written)) {
      xq.setFrom(held.anchor.rotation);
      xt.setFrom(held.anchor.translation);
    } else {
      xq.setFrom(nq);
      xt.setFrom(nt);
    }
    // Step 1: anchor.t += node.q · lerp(0, rel.t, w) · dtS, the velocity's
    // rotation dropped; dtS = frame dt × scene time scale.
    if (rel != null && dt > 0) {
      final dtS = dt * timeScaleOf(agent);
      if (dtS != 0 && s!.relativeWeight > 0) {
        _relT
          ..setFrom(rel.translation)
          ..scale(s.relativeWeight * dtS);
        xt.add(JointOps.rotateInto(_relD, nq, _relT));
      }
    }
    // Step 3: the absolute mix (+0x70) and its additive part, persisted.
    if (s?.mover case final m?) {
      final w = s!.moverWeight;
      final whole = w >= 0.99999;
      final far =
          !whole &&
          w > 0 &&
          _glides(xt, m.translation) &&
          slice.agent(agent)?.kind != 'camera';
      final placeless = far && _isOrigin(m.translation);
      final fadesIn = w > before || far && _glides(r.moverPlace, m.translation);
      if (slice.fixes) r.moverPlace.setFrom(m.translation);
      if (whole || far && fadesIn && !placeless) {
        xq.setFrom(m.rotation);
        xt.setFrom(m.translation);
      } else if (!placeless) {
        _blendInto(xq, xt, m, w);
      }
    }
    if (add != null) _addInto(xq, xt, add);
    // Step 4: the transient mix (+0x74) on top, this frame only.
    final oq = _outQ..setFrom(xq), ot = _outT..setFrom(xt);
    if (tr != null) {
      final w = s!.moverTransientWeight;
      if (w >= 0.99999) {
        oq.setFrom(tr.rotation);
        ot.setFrom(tr.translation);
      } else {
        _blendInto(oq, ot, tr, w);
      }
    }
    if (trAdd != null) _addInto(oq, ot, trAdd);
    _setAnchorParts(agent, oq, ot);
    if (tr == null && trAdd == null) {
      _setMover(r, null);
      return;
    }
    // As the node holds it (the session's nodes round to f32).
    final m = r.keptMover ??= _newMoverState(agent);
    m
      ..agent = agent
      ..anchor.rotation.setFrom(xq)
      ..anchor.translation.setFrom(xt);
    if (!_anchorInto(agent, m.written.rotation, m.written.translation)) {
      m.written.rotation.setFrom(oq);
      m.written.translation.setFrom(ot);
    }
    _setMover(r, m);
  }

  /// Whether the way from [from] to [to] is so long that an agent which a
  /// chore fades in there would glide through the shot. With the mod Original
  /// Game Fixes it stands there at once
  /// (docs/quirks/Q-ep107-townsperson-mover-glide.md). A fade out keeps its
  /// own way, which follows a place that moves fast. Its weight falls and its
  /// place does not jump. A camera keeps its way too, as the weights of its
  /// chores blend the places from which it follows the player.
  bool _glides(Vector3 from, Vector3 to) {
    if (!slice.fixes) return false;
    final x = to.x - from.x, y = to.y - from.y, z = to.z - from.z;
    return x * x + y * y + z * z > 9;
  }

  /// Whether [t] is the origin, the place of a clip that has none of its own.
  /// Such a clip pulls an agent away while it fades out. With the mod the agent
  /// stays where it is.
  static bool _isOrigin(Vector3 t) => t.x == 0 && t.y == 0 && t.z == 0;

  // alloc-cold: a snapshot
  /// The weights and the places by which [_move] tells a fade in from a fade
  /// out. A session refuses the snapshot of one with other mods, so that only
  /// a session with the mod reads them.
  void _writeFades(SnapWriter w) {
    final kept = [
      for (final r in _byLower.values)
        if (r.moverWeight != 0 || !_isOrigin(r.moverPlace)) r,
    ];
    w.list(kept, (r) {
      w
        ..str(r.key)
        ..f64(r.moverWeight)
        ..f64(r.moverPlace.x)
        ..f64(r.moverPlace.y)
        ..f64(r.moverPlace.z);
    });
  }

  // alloc-cold: a snapshot
  void _readFades(SnapReader r) {
    for (var n = r.uint(); n > 0; n--) {
      final a = _recLower(r.str())..moverWeight = r.f64();
      a.moverPlace.setValues(r.f64(), r.f64(), r.f64());
    }
  }

  // alloc-cold: once per agent record
  static _MoverState _newMoverState(String agent) => _MoverState(
    agent,
    JointValue(Quaternion(0, 0, 0, 1), Vector3.zero()),
    JointValue(Quaternion(0, 0, 0, 1), Vector3.zero()),
  );

  /// The node's anchor into [q] and [t]; false when it has none.
  bool _anchorInto(String agent, Quaternion q, Vector3 t) {
    final n = nodes;
    if (n is AgentNodesInPlace) return n.anchorInto(agent, q, t);
    final v = n.anchor(agent);
    if (v == null) return false;
    q.setFrom(v.rotation);
    t.setFrom(v.translation);
    return true;
  }

  void _setAnchorParts(String agent, Quaternion q, Vector3 t) {
    final n = nodes;
    if (n is AgentNodesInPlace) return n.setAnchorParts(agent, q, t);
    n.setAnchor(agent, JointValue(Quaternion.copy(q), Vector3.copy(t)));
  }

  /// [AgentWorld.sceneLocal] into [q] and [t].
  void _sceneLocalInto(String agent, Quaternion q, Vector3 t) {
    final v = sceneLocal(agent);
    q.setFrom(v.rotation);
    t.setFrom(v.translation);
  }

  /// Mover+0x10 against the node (the Mover's step 2): rotations exactly,
  /// translations within |Δt|² < 1e-8.
  static bool _sameParts(Quaternion p, Vector3 t, JointValue b) {
    final q = b.rotation;
    if (p.x != q.x || p.y != q.y || p.z != q.z || p.w != q.w) return false;
    return (_lerpT
              ..setFrom(t)
              ..sub(b.translation))
            .length2 <
        1e-8;
  }

  /// [AgentWorld.blend] of ([q], [t]) toward [b] by [w], into [q] and [t].
  static void _blendInto(Quaternion q, Vector3 t, JointValue b, double w) {
    final qb = b.rotation;
    var c = q.x * qb.x + q.y * qb.y + q.z * qb.z + q.w * qb.w;
    final sign = c < 0 ? -1.0 : 1.0;
    c = c.abs();
    double s0, s1;
    if (1 - c > 1e-6) {
      final o = libm.acos(c.clamp(-1.0, 1.0));
      s0 = libm.sin((1 - w) * o) / libm.sin(o);
      s1 = libm.sin(w * o) / libm.sin(o);
    } else {
      s0 = 1 - w;
      s1 = w;
    }
    s1 *= sign;
    q.setValues(
      s0 * q.x + s1 * qb.x,
      s0 * q.y + s1 * qb.y,
      s0 * q.z + s1 * qb.z,
      s0 * q.w + s1 * qb.w,
    );
    t.add(
      _lerpT
        ..setFrom(b.translation)
        ..sub(t)
        ..scale(w),
    );
  }

  /// `const JointOps().applyAdditive` of ([q], [t]) and [acc], into [q] and
  /// [t].
  static void _addInto(Quaternion q, Vector3 t, JointValue acc) {
    const ops = JointOps();
    final d = JointOps.rotateInto(_addD, q, acc.translation)..scale(ops.scale);
    q.setFrom(JointOps.mulInto(_mulQ, q, acc.rotation));
    t.add(switch (ops.adjust) {
      final a? => JointOps.rotateInto(_addD2, a, d),
      null => d,
    });
  }
}
