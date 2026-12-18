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
}

// The kinds of a record's patch ([PoseOps.patchKind]): a word of its
// controller's time, contribution times the factor or own contribution, or
// a condition that the records hold under, of a clip layer, a blend entry or
// a held `SkeletonPoseValue`'s place.
const _patchTime = 0, _patchWeight = 1, _patchOwn = 2, _patchAdditive = 3;
const _patchLayer = 4, _patchEntry = 5, _patchPlace = 6;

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
      if (b != null) _unroute(b.agentInst.sceneAgent);
    }
  }

  /// Lets the kept records of every agent that [inst] and its nested chores
  /// drive go, as a root that plays, binds, unbinds or leaves changes them.
  void _unrouteTree(ChoreInst inst) {
    final agents = inst.agents;
    for (var i = 0; i < agents.length; i++) {
      _unroute(agents[i].sceneAgent);
      final bs = agents[i].bindings;
      for (var k = 0; k < bs.length; k++) {
        if (bs[k].nested case final n?) _unrouteTree(n);
      }
    }
  }

  /// Lets the kept records of [agent] go.
  void _unroute(String agent) {
    final e = _currentOf(_slotOf(agent))?.entity;
    if (e == null || e.id < 0 || !identical(e.store, _posesOrNull)) return;
    poses.opsPeek(e.id).routed = -1;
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
          _patched(o, routeCheck ? o.holdForCheck() : o.ops);
      if (routed && !routeCheck) {
        o.keep(p.frame);
      } else {
        if (routeCheck && routed) routeKept++;
        if (routeCheck && !routed) routeWalked++;
        if (!routed) o.checkCount = -1;
        o.reset(p.frame);
      }
    }
    return o;
  }

  /// Writes the patched words of [o]'s routed records into [ops] from their
  /// sources as they stand now. False when a condition of the records no
  /// longer holds, and the walk writes them again.
  bool _patched(PoseOps o, Float64List ops) {
    final from = o.patchFrom, kind = o.patchKind, word = o.patchWord;
    final f = o.patchFactor;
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
          final on = (from[i] as Controller).contribution >= 1e-5;
          if (on != (f[i] != 0)) return false;
        case _patchEntry:
          final c = from[i] as Controller;
          final on = c.contribution >= 1e-5 && c.ownContribution > 0;
          if (on != (f[i] != 0)) return false;
        case _patchPlace:
          final c = o.patchWith[i]! as Controller;
          if ((from[i] as SkeletonPoseControl).placeOf(c.time) != f[i]) {
            return false;
          }
      }
    }
    return true;
  }

  /// Notes a condition of [kind] on [c] in [o] as it stands now, and returns
  /// whether it is on: a clip layer's controller or a blend entry's with
  /// contribution enough to add anything.
  bool _patchOn(PoseOps? o, Controller c, int kind) {
    final on = kind == _patchLayer
        ? c.contribution >= 1e-5
        : c.contribution >= 1e-5 && c.ownContribution > 0;
    o?.addPatch(c, null, -1, kind, on ? 1 : 0);
    return on;
  }

  /// Notes the time and weight words of the sample or blend entry that [o]
  /// wrote last as [c]'s, its weight of [weightKind].
  void _patchSample(PoseOps? o, Controller c, int weightKind) {
    if (o == null) return;
    final at = o.lastRecord;
    o
      ..addPatch(c, null, at + 3, _patchTime, 0)
      ..addPatch(c, null, at + 4, weightKind, 1);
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
