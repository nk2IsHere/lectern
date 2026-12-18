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
      if (o.routed >= 0 && o.routed == _route.version && !routeCheck) {
        o.keep(p.frame);
      } else {
        if (routeCheck && o.routed >= 0 && o.routed == _route.version) {
          o.holdForCheck();
        }
        o.reset(p.frame);
      }
    }
    return o;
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
