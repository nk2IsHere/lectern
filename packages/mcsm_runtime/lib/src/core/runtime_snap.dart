// The runtime's snapshot state.
part of 'runtime.dart';

extension RuntimeSnap on Runtime {
  /// A snapshot of the runtime's own state (the chore engine, the store,
  /// the world, the idle manager and the camera are written by their own
  /// codecs, from the session's).
  void snapWrite(SnapWriter w) {
    if (!scheduler.idle) throw SnapError('the runtime has waiting tasks');
    w
      ..boolean(scene.hidden)
      ..f64(time)
      ..map(_views, w.str, w.ref)
      ..list(_handles, w.ref)
      ..iter(activeLines, w.int_)
      ..list(footsteps, (f) {
        w
          ..str(f.agent)
          ..str(f.scene)
          ..str(f.event)
          ..doubles(f.position)
          ..f64(f.volume);
      })
      ..list(luaSounds, (l) {
        w
          ..str(l.event)
          ..f64(l.volume)
          ..strOrNull(l.agent)
          ..value(l.position);
      })
      ..map(states, w.str, w.ref)
      ..strs(propertyAgentList)
      ..map(_viewOf.map, w.ref, w.ref)
      ..map(_viewByName, w.str, w.ref)
      ..strs(_layered)
      ..map(_xOf.map, w.ref, w.ref)
      ..map(_xByName, w.str, w.ref)
      ..map(_eOf.map, w.ref, w.ref)
      ..map(_eByName, w.str, w.ref)
      ..boolean(generateLookAtTargets)
      ..map(_setAgents, w.ref, w.strs);
  }

  void snapRead(SnapReader r) {
    scene.hidden = r.boolean();
    time = r.f64();
    r.mapInto(_views, r.str, r.ref<PropertyView>);
    r.listInto(_handles, r.ref<ChoreHandle>);
    r.setInto(activeLines, r.int_);
    r.listInto(
      footsteps,
      () => FootstepSound(r.str(), r.str(), r.str(), r.doubles(), r.f64()),
    );
    r.listInto(
      luaSounds,
      () => LuaSound(
        r.str(),
        r.f64(),
        agent: r.strOrNull(),
        position: r.value() as List<double>?,
      ),
    );
    states = r.map(r.str, r.ref<AgentState>);
    r.listInto(propertyAgentList, r.str);
    r.mapInto(_viewOf.map, r.ref<SliceAgent>, r.ref<PropertyView>);
    _viewOf.mapRead();
    r.mapInto(_viewByName, r.str, r.ref<PropertyView>);
    r.setInto(_layered, r.str);
    r.mapInto(_xOf.map, r.ref<SliceAgent>, r.ref<PropSet>);
    _xOf.mapRead();
    r.mapInto(_xByName, r.str, r.ref<PropSet>);
    r.mapInto(_eOf.map, r.ref<SliceAgent>, r.ref<PropSet>);
    _eOf.mapRead();
    r.mapInto(_eByName, r.str, r.ref<PropSet>);
    generateLookAtTargets = r.boolean();
    r.mapInto(_setAgents, r.ref<PropSet>, r.strs);
    for (final by in [_rOf, _sOf]) {
      by
        ..map.clear()
        ..mapRead();
    }
    _xByExact.clear();
    _xEpoch = -1;
    _orderKeys = const [];
    _viewing = false;
  }

  /// A property view a snapshot's restore makes, reporting to this runtime.
  PropertyView snapView(String agent, PropSet set, PropSet? transient) =>
      PropertyView(agent, set, _onProperty, transient: transient);
}
