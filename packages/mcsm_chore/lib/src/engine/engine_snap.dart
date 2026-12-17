// The engine's snapshot state.
part of 'engine.dart';

extension ChoreEngineSnap on ChoreEngine {
  /// A snapshot of the engine's state between frames: the playing chores,
  /// clip layers, every agent's held joint values and last states, the
  /// Mover rotations, look-at solutions, attachments, sound blocks, the
  /// names it has met and the problems it has reported. (Caches of the
  /// slice's data and the frame's scratch are left out.)
  void snapWrite(SnapWriter w) {
    w
      ..list(_roots, w.ref)
      ..map(_names, w.str, w.str)
      ..strs(_driven)
      ..map(_active, w.ref, (v) {
        w.ref(v.$1);
        w.f64(v.$2);
      })
      ..strs(problems)
      ..strOrNull(lastCut)
      ..f64(_dt)
      ..f64(_pathDt)
      ..map(_moverRotation, w.str, w.doubles)
      ..map(lookAtSolutions, w.str, (m) => w.map(m, w.int_, w.ref))
      ..int_(_playingVersion)
      ..map(_privateHeld, w.str, (m) => w.map(m, w.int_, w.ref))
      ..map(_locations, w.str, w.ref)
      ..map(_gateRead, w.str, w.str)
      ..map(_gateMoverRotation, w.str, (v) => w.value(v.$1))
      ..list(clipLayers, w.ref)
      ..map(_current, w.str, w.ref)
      ..map(_lastOrder, w.str, (s) => w.ref(s.last))
      ..map(_heldByAgent, w.str, w.strs)
      ..map(_triggered, w.ref, (v) => w.ints(v.toList()));
  }

  /// Puts the joint values of the agents that the last [snapRead] read into
  /// the pose store, once the reader has read every object.
  // alloc-cold: a snapshot
  void snapRestored() {
    final live = HashSet<_Current>.identity()..addAll(_current.values);
    for (final c in _readCurrents) {
      c.restore(poses);
      if (!live.contains(c)) _forgotten.add(c);
    }
    _readCurrents.clear();
  }

  void snapRead(SnapReader r) {
    for (var i = 0; i < _roots.length; i++) {
      _unbindRoot(_roots[i]);
    }
    r.listInto(_roots, r.ref<ChoreInst>);
    r.mapInto(_names, r.str, r.str);
    r.setInto(_driven, r.str);
    r.mapInto(
      _active,
      r.ref<ResourceBinding>,
      () => (r.ref<ChoreInst>(), r.f64()),
    );
    problems.clear();
    for (final p in r.strs()) {
      problems.restore(p);
    }
    lastCut = r.strOrNull();
    _dt = r.f64();
    _pathDt = r.f64();
    r.mapInto(_moverRotation, r.str, r.doubles);
    r.mapInto(
      lookAtSolutions,
      r.str,
      () => r.map(r.int_, r.ref<LookAtSolution>),
    );
    _playingVersion = r.int_();
    r.mapInto(_privateHeld, r.str, () => r.map(r.int_, r.ref<JointValue>));
    r.mapInto(_locations, r.str, r.ref<LocationInfo>);
    r.mapInto(_gateRead, r.str, r.str);
    r.mapInto(
      _gateMoverRotation,
      r.str,
      () => ((r.value() as List?)?.cast<double>().toList(),),
    );
    r.listInto(clipLayers, r.ref<ClipLayer>);
    for (final c in _current.values) {
      _despawn(c);
    }
    _despawnForgotten();
    r.mapInto(_current, r.str, r.ref<_Current>);
    _slotsRead(r.map(r.str, r.ref<AgentState>));
    r.mapInto(_heldByAgent, r.str, () => KeptSet<String>()..addAll(r.strs()));
    r.mapInto(_triggered, r.ref<ResourceBinding>, () => r.ints().toSet());
    _seen.clear();
    _ended.clear();
    _gateOverride.clear();
  }
}
