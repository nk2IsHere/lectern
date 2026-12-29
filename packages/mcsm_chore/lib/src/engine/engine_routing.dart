// The poses pass's routing. An agent's pose records are written again only
// when an input of its walk changed, and kept from frame to frame otherwise.
part of 'engine.dart';

/// The inputs of the routing version as the last poses pass saw them.
final class _PoseRouting {
  /// The version that kept records must have been written for.
  int version = 0;

  /// Changes of the engine's clip layers and agents that no other input
  /// counts.
  int changes = 0;

  int epoch = -2, reads = -1, close = -1, priority = -1;
  int seenChanges = -1;

  /// The clip layers as the last poses pass saw them. The session's own code
  /// adds blend layers to the list without the engine.
  // alloc: once per engine
  final clips = KeptList<ClipLayer>();

  /// Gathers of look-at axis chores under way, whose bindings have no
  /// contribution in the store.
  int axisGathers = 0;

  /// The poses passes so far, which only grow, for the look-ats' solve once
  /// in a pass.
  int passes = 0;
}

// The kinds of a record's patch ([PoseOps.patchKind]), a word of its
// controller's time, contribution times the factor, own contribution or
// additive mix, or a condition that the records hold under, of a clip layer,
// a blend entry or a held `SkeletonPoseValue`'s place.
const _patchTime = 0, _patchWeight = 1, _patchOwn = 2, _patchAdditive = 3;
const _patchLayer = 4, _patchEntry = 5, _patchPlace = 6;
// A look-at axis clip's time, its solution's fraction of the clip's length,
// the look-at's solve with its axis chores' step, and the routing bits of an
// axis chore's binding.
const _patchLookX = 7, _patchLookY = 8, _patchSolve = 9, _patchRouting = 10;
// A moving `SkeletonPoseValue` bone's value sampled again, after the
// skeleton that the following bones are of.
const _patchSkeleton = 11, _patchBone = 12;
// The rotation of a joint of a [JointTurn].
const _patchTurn = 13;
// The rotation of a joint of a [JointPose], by its number.
const _patchPose = 14;

extension ChoreEngineRouting on ChoreEngine {
  int get _axisGathers => _route.axisGathers;
  set _axisGathers(int v) => _route.axisGathers = v;

  /// The clock entity whose `Weight` a record of [b] reads, -1 for a record
  /// with literal values.
  @pragma('vm:prefer-inline')
  int _clockOf(ResourceBinding b) =>
      _route.axisGathers > 0 ? -1 : b.controller.clock;

  /// Sets every binding's contribution and routing bits from the clocks as
  /// the walk would read them now, moves the routing version when a global
  /// input changed and lets the records of the agents whose bindings' bits
  /// changed go.
  void _routePoses() {
    _route.passes++;
    final p = poses;
    var rows = 0;
    for (var d = 0; d < _clockRows.length; d++) {
      rows += _clockRows[d];
    }
    p.runRouting(rows);
    final r = _route, s = slice;
    final epoch = s.namesCacheable ? s.agentEpoch : -1;
    final cl = clipLayers, seen = r.clips;
    var sameClips = cl.length == seen.length;
    for (var i = 0; sameClips && i < cl.length; i++) {
      sameClips = identical(cl[i], seen[i]);
    }
    if (!sameClips) {
      seen.clear();
      for (var i = 0; i < cl.length; i++) {
        seen.add(cl[i]);
      }
      r.changes++;
    }
    if (epoch < 0 ||
        r.epoch != epoch ||
        r.reads != s.snapReads ||
        r.close != s.closeCount ||
        r.priority != Controller.priorityVersion ||
        r.seenChanges != r.changes) {
      r
        ..version += 1
        ..epoch = epoch
        ..reads = s.snapReads
        ..close = s.closeCount
        ..priority = Controller.priorityVersion
        ..seenChanges = r.changes;
    }
    final bindings = _bindingOf;
    for (var id = p.firstRouted(); id >= 0; id = p.nextRouted()) {
      final b = id < bindings.length ? bindings[id] : null;
      if (b != null) _unroute(b.agentInst.sceneAgent, unroutedByBinding);
    }
  }

  /// Lets the kept records of every agent that [inst] and its nested chores
  /// drive go, as a root that plays, binds, unbinds or leaves changes them.
  void _unrouteTree(ChoreInst inst) {
    final agents = inst.agents;
    for (var i = 0; i < agents.length; i++) {
      _unroute(agents[i].sceneAgent, unroutedByTree);
      final bs = agents[i].bindings;
      for (var k = 0; k < bs.length; k++) {
        if (bs[k].nested case final n?) _unrouteTree(n);
      }
    }
  }

  /// Lets the kept records of [agent] go, for [reason].
  void _unroute(String agent, int reason) {
    final e = _currentOf(_slotOf(agent))?.entity;
    if (e == null || e.id < 0 || !identical(e.store, _posesOrNull)) return;
    final o = poses.opsPeek(e.id);
    if (o.routed >= 0) o.routed = reason;
  }

  /// The records of [agent]'s entity in the pose store for this frame. They
  /// are the last frame's before its finish when they were written for the
  /// routing version, and empty otherwise.
  PoseOps _opsFor(String agent) {
    final c = _currentFor(_slotOf(agent)), p = poses;
    p.place(c.entity);
    final o = p.opsPeek(c.entity.id);
    if (o.frame != p.frame) {
      final routed =
          o.routed >= 0 &&
          o.routed == _route.version &&
          (routeCheck
              ? _patched(o, o.holdForCheck(), o.checkValues!)
              : _patched(o, o.ops, o.values));
      if (routed && !routeCheck) {
        o.keep(p.frame);
      } else {
        if (routeCheck) _countRoute(o, routed);
        if (!routed) o.checkCount = -1;
        o.reset(p.frame);
      }
    }
    return o;
  }

  /// Counts [o]'s records for the routing check, kept if [routed], else
  /// walked by the reason, as [o] stands before its reset.
  void _countRoute(PoseOps o, bool routed) {
    if (routed) {
      routeKept++;
      return;
    }
    routeWalked++;
    switch (o.routed) {
      case unroutedDynamic:
        routeByDynamic++;
      case unroutedByBinding:
        routeByBinding++;
      case unroutedByTree:
        routeByTree++;
      case final r when r >= 0 && r != _route.version:
        routeByVersion++;
      case final r when r >= 0:
        routeByPatch++;
      case unroutedNone when o.frame >= 0 && o.count == 0:
        routeByEmpty++;
    }
  }

  /// Writes the patched words of [o]'s routed records into [ops] from their
  /// sources as they stand now. False when a condition of the records no
  /// longer holds, and the walk writes them again.
  bool _patched(PoseOps o, Float64List ops, Float32List values) {
    final from = o.patchFrom, kind = o.patchKind, word = o.patchWord;
    final f = o.patchFactor;
    SkeletonData? sk;
    for (var i = 0; i < o.routedPatches; i++) {
      final at = word[i];
      switch (kind[i]) {
        case _patchTime:
          ops[at] = (from[i] as Controller).time;
        case _patchWeight:
          ops[at] = (from[i] as Controller).contribution * f[i];
        case _patchOwn:
          ops[at] = (from[i] as Controller).ownContribution;
        case _patchAdditive:
          ops[at] = (from[i] as Controller).additiveMix;
        case _patchLayer:
          final on = !((from[i] as Controller).contribution < 1e-5);
          if (on != (f[i] != 0)) return false;
        case _patchEntry:
          final c = from[i] as Controller;
          final on = !(c.contribution < 1e-5 || c.ownContribution <= 0);
          if (on != (f[i] != 0)) return false;
        case _patchPlace:
          final c = o.patchWith[i]! as Controller;
          if ((from[i] as SkeletonPoseControl).placeOf(c.time) != f[i]) {
            return false;
          }
        case _patchLookX:
          ops[at] = (from[i] as LookAtAxes).xFraction * f[i];
        case _patchLookY:
          ops[at] = (from[i] as LookAtAxes).yFraction * f[i];
        case _patchSolve:
          final ai = from[i] as ChoreAgentInst;
          final la = ai.bindings[at].lookAt!;
          _solveOnce(ai, o.patchWith[i] as SkeletonData?, la, la.spec!);
          if ((la.last != null) != (f[i] != 0)) return false;
          if (la.last != null) {
            if (la.x case (final x, _)?) _stepRows(x);
            if (la.y case (final y, _)?) _stepRows(y);
          }
        case _patchRouting:
          if (_bitsOf(from[i] as ResourceBinding) != f[i]) return false;
        case _patchSkeleton:
          sk = from[i] as SkeletonData;
        case _patchTurn:
          final v = ops[at + 3].toInt() >> 1, q = _poseQ;
          (from[i] as JointTurn).rotationInto(q, f[i]);
          values
            ..[v * 8] = q.x
            ..[v * 8 + 1] = q.y
            ..[v * 8 + 2] = q.z
            ..[v * 8 + 3] = q.w;
        case _patchPose:
          final v = ops[at + 3].toInt() >> 1, q = _poseQ;
          (from[i] as JointPose).rotationInto(q, f[i].toInt());
          values
            ..[v * 8] = q.x
            ..[v * 8 + 1] = q.y
            ..[v * 8 + 2] = q.z
            ..[v * 8 + 3] = q.w;
        case _patchBone:
          final p = from[i] as SkeletonPoseControl;
          final c = o.patchWith[i]! as Controller, k = f[i].toInt();
          final t = _boneValue(
            p,
            p.sample(c.time)![k & 0xFFFF],
            k & _boneMirror != 0,
            k & _boneHomogeneous != 0,
            sk!,
            (k >> 16) & 0xFFFF,
          );
          // The record's value slot, as [PoseOps.writeEntry] wrote it.
          final v = ops[at + 3].toInt() >> 1, q = _poseQ.storage;
          final ts = t.storage;
          values
            ..[v * 8] = q[0]
            ..[v * 8 + 1] = q[1]
            ..[v * 8 + 2] = q[2]
            ..[v * 8 + 3] = q[3]
            ..[v * 8 + 4] = ts[0]
            ..[v * 8 + 5] = ts[1]
            ..[v * 8 + 6] = ts[2];
      }
    }
    return true;
  }

  /// Notes a condition of [kind] on [c] in [o] as it stands now, and returns
  /// whether it is on, a clip layer's controller or a blend entry's with
  /// contribution enough to add anything.
  bool _patchOn(PoseOps? o, Controller c, int kind) {
    // The walk's own tests, negated, which agree with them for NaN too.
    final on = kind == _patchLayer
        ? !(c.contribution < 1e-5)
        : !(c.contribution < 1e-5 || c.ownContribution <= 0);
    o?.addPatch(c, null, -1, kind, on ? 1 : 0);
    return on;
  }

  /// Notes the time and weight words of the sample or blend entry that [o]
  /// wrote last as [c]'s, its weight of [weightKind], and with [additive] its
  /// additive mix.
  void _patchSample(
    PoseOps? o,
    Controller c,
    int weightKind, [
    bool additive = false,
  ]) {
    if (o == null) return;
    final at = o.lastRecord;
    o
      ..addPatch(c, null, at + 3, _patchTime, 0)
      ..addPatch(c, null, at + 4, weightKind, 1);
    if (additive) o.addPatch(c, null, at + 6, _patchAdditive, 0);
  }

  /// Notes the additive mix and weight words of the merge that [o] wrote
  /// from record [at] on, if any, as [c]'s.
  void _patchMerge(PoseOps? o, int at, Controller c) {
    if (o == null || o.count <= at) return;
    final w = at * opWords;
    if (o.ops[w] != opMerge) return;
    o
      ..addPatch(c, null, w + 4, _patchAdditive, 0)
      ..addPatch(c, null, w + 6, _patchWeight, 1);
  }

  /// Notes the routing bits of [b] as a condition of [o]'s records.
  void _patchBits(PoseOps? o, ResourceBinding b) =>
      o?.addPatch(b, null, -1, _patchRouting, _bitsOf(b) + 0.0);

  /// The routing bits that the walk reads of [b], as the routing step writes
  /// them for a binding with a clock. It contributes, its own contribution
  /// is at 1e-5 or more, and its additive mix is under 1 and under 1 less
  /// 1e-6.
  int _bitsOf(ResourceBinding b) {
    final c = b.controller, a = c.additiveMix;
    return (b.updated && !(c.contribution < 1e-5) ? 1 : 0) |
        (c.ownContribution >= 1e-5 ? 2 : 0) |
        (a < 1 ? 4 : 0) |
        (a < 1 - 1e-6 ? 8 : 0);
  }

  /// [_solveLookAt] once in a poses pass. A frame that keeps the records of
  /// [ai]'s agent solves ahead of the walk, which takes that solution.
  bool _solveOnce(
    ChoreAgentInst ai,
    SkeletonData? sk,
    LookAtAxes la,
    LookAtSpec spec,
  ) {
    final frame = _route.passes;
    if (la.solvedFrame == frame) return la.solved;
    la.solvedFrame = frame;
    return la.solved = _solveLookAt(ai, sk, la, spec);
  }

  /// With [routeCheck], compares the records that [o]'s walk wrote in this
  /// frame with those that it would have kept and counts a difference in
  /// [routeMismatches], naming the first in [firstRouteMismatch].
  void _checkRouted(PoseOps o, String agent) {
    if (o.checkCount < 0) return;
    if (!o.matchesCheck()) {
      routeMismatches++;
      // alloc: the routing check's first difference
      firstRouteMismatch ??= '$agent at pose frame ${o.frame}';
    }
    o.checkCount = -1;
  }

  /// Whether [o], the records of an agent, are this frame's kept ones.
  bool _kept(PoseOps? o) => o != null && o.reused && o.frame == poses.frame;
}
