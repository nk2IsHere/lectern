// The resource bindings' clocks in the engine's store.
part of 'engine.dart';

extension ChoreEngineClocks on ChoreEngine {
  /// Sets every playing chore's bindings from its time through their curves
  /// (`ChoreAgentInst::Update`). Each live root writes its time into its
  /// entity. The clock step then runs over the bindings one depth at a time.
  void _stepClocks() {
    final p = poses, run = p.newClockRun();
    final roots = _roots;
    var deepest = -1;
    for (var i = 0; i < roots.length; i++) {
      final r = roots[i];
      if (r.clockEntity < 0) _bindRoot(r);
      // The tables after the bind, which may have made the store again.
      p.tables.choreTimeA
        ..setT(r.clockEntity, r.controller.time)
        ..setRun(r.clockEntity, run);
      if (r.clockDepth > deepest) deepest = r.clockDepth;
    }
    for (var d = 0; d <= deepest; d++) {
      p.runClocks(run, d, _clockRows[d]);
    }
  }

  /// Gives [root] and every binding of its tree an entity of the store.
  // alloc-cold: a chore's first frame
  void _bindRoot(ChoreInst root) {
    // The records that name the clocks of the tree are written again.
    _unrouteTree(root);
    final id = root.clockEntity = poses.spawnRoot();
    root.controller.bindRoot(poses, id);
    root.clockDepth = _bindInst(root, id, 0);
  }

  /// Binds the bindings of [inst], whose time is in entity [chore], at
  /// [depth] and those of its nested chores below, as clocks of a look-at's
  /// axis chore with [axis]. A look-at's axis chores get an entity of their
  /// own that the values pass does not mark. The poses pass steps their
  /// clocks once the solve has set their time ([_stepRows]). Returns the
  /// deepest depth of a binding, -1 for none.
  int _bindInst(ChoreInst inst, int chore, int depth, {bool axis = false}) {
    var deepest = -1;
    final agents = inst.agents;
    for (var i = 0; i < agents.length; i++) {
      final bs = agents[i].bindings;
      for (var k = 0; k < bs.length; k++) {
        final b = bs[k];
        final id = b.bindClock(poses, chore, depth, axis: axis);
        while (_bindingOf.length <= id) {
          // alloc: a higher clock entity than any before
          _bindingOf.add(null);
        }
        _bindingOf[id] = b;
        _clockRows[depth]++;
        if (depth > deepest) deepest = depth;
        if (b.nested case final n?) {
          final d = _bindInst(n, id, depth + 1, axis: axis);
          if (d > deepest) deepest = d;
        }
        // The walk visits a nested chore's resources before the resource
        // that holds it.
        final sound = poses.tables.soundClock;
        if (sound.has(id)) sound.setOrder(id, _soundOrder++);
        if (b.lookAt case final la?) {
          for (var ax = 0; ax < 2; ax++) {
            final a = (ax == 0 ? la.x : la.y)?.$1;
            if (a == null) continue;
            a.clockEntity = poses.spawnChore();
            final d = a.clockDepth = _bindInst(a, a.clockEntity, 0, axis: true);
            if (d > deepest) deepest = d;
          }
        }
      }
    }
    return deepest;
  }

  /// Sets the bindings of [inst] from its controller's time and those of
  /// its nested chores from their bindings' times, as `ChoreInst.update`
  /// does. A bound binding's clock takes the clock step's kernel and an
  /// unbound one `ResourceBinding.update`. The poses pass sets a look-at's
  /// axis chores so once the solve has set their time.
  void _stepRows(ChoreInst inst) {
    final t = inst.controller.time;
    final agents = inst.agents;
    for (var i = 0; i < agents.length; i++) {
      final bs = agents[i].bindings;
      for (var k = 0; k < bs.length; k++) {
        final b = bs[k], id = b.controller.clock;
        if (id < 0) {
          b.update(t);
          continue;
        }
        poses.stepClockRow(id, t);
        if (b.nested case final n?) _stepRows(n);
      }
    }
  }

  /// One controller pass over [roots] by [dt], in float with [float]. The
  /// root step advances every bound root's controller in the store. The
  /// roots take its result in their order until a root's step needs Dart, a
  /// step whose end, kill or fade's end runs callbacks. That root and every
  /// root after it advance in Dart from their state, as the callbacks may
  /// change a later root before its step.
  void _advanceRoots(List<ChoreInst> roots, double dt, bool float) {
    final p = _posesOrNull;
    var bound = false;
    if (p != null) {
      final t = p.tables.rootClock;
      for (var i = 0; i < roots.length; i++) {
        final c = roots[i].controller, id = c.rootRow;
        if (id < 0) continue;
        t.setScene(id, c.sceneScale);
        bound = true;
      }
      if (bound) p.runRoots(dt, float);
    }
    final fired = Controller.fired;
    for (var i = 0; i < roots.length; i++) {
      final c = roots[i].controller;
      if (bound &&
          Controller.fired == fired &&
          c.rootRow >= 0 &&
          identical(c.rootStore, p) &&
          p!.takeRoot(c.rootRow)) {
        continue;
      }
      c.advance(dt, float);
    }
  }

  /// Takes the values of [root]'s tree back into its objects and lets its
  /// entities go.
  void _unbindRoot(ChoreInst root) {
    if (root.clockEntity < 0) return;
    _unrouteTree(root);
    root.controller.unbindRoot();
    _unbindInst(root, 0);
    _posesOrNull?.despawnClock(root.clockEntity);
    root
      ..clockEntity = -1
      ..clockDepth = -1;
  }

  void _unbindInst(ChoreInst inst, int depth) {
    final agents = inst.agents;
    for (var i = 0; i < agents.length; i++) {
      final bs = agents[i].bindings;
      for (var k = 0; k < bs.length; k++) {
        final b = bs[k];
        if (b.controller.clock >= 0) {
          final id = b.controller.clock, sound = b.controller.clocks!.tables;
          if (sound.soundClock.has(id)) {
            _noteLetGo(b, sound.soundClock.order(id));
          }
          _bindingOf[id] = null;
          b.unbindClock();
          _clockRows[depth]--;
        }
        if (b.nested case final n?) _unbindInst(n, depth + 1);
        if (b.lookAt case final la?) {
          for (var ax = 0; ax < 2; ax++) {
            final axis = (ax == 0 ? la.x : la.y)?.$1;
            if (axis == null || axis.clockEntity < 0) continue;
            _unbindInst(axis, 0);
            _posesOrNull?.despawnClock(axis.clockEntity);
            axis
              ..clockEntity = -1
              ..clockDepth = -1;
          }
        }
      }
    }
  }
}
