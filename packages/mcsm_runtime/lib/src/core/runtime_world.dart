// Agent placement after the chores: movers, attachments and the camera.
part of 'runtime.dart';

extension RuntimeWorld on Runtime {
  /// Agent placement and the camera (render side).
  /// The world after the chores: movers (their relativeNode velocities
  /// integrated over [dt]), attachments, then the camera.
  void updateWorld({double dt = 0}) {
    updateMovers(dt: dt);
    camera.update();
  }

  /// Frame step 17, `Mover::UpdateAll` (called by the frame right after
  /// `NavCam::UpdateAll` and before the triggers, the Periodics, the dialogs,
  /// the WalkAnimators and `EnginePostUpdate`; see
  /// formats/telltale/engine-api/frame.md, "The frame"): every agent's Mover
  /// writes its node from this frame's chore values, then the attachments. So
  /// Lua later in the frame (CameraCutDetector's `AgentGetWorldPos` of the
  /// camera in `EnginePostUpdate`) reads this frame's placement.
  void updateMovers({double dt = 0}) {
    var moving = states;
    if (_goneSinceValues.isNotEmpty) {
      final bound = <String>{};
      void visit(ChoreInst i) {
        for (final ai in i.agents) {
          bound.add(ai.sceneAgent);
          for (final rb in ai.bindings) {
            if (rb.nested case final n?) visit(n);
          }
        }
      }

      for (final r in engine.playing) {
        visit(r);
      }
      for (final a in _goneSinceValues) {
        final st = moving[a];
        if (st == null || bound.contains(a)) continue;
        if (st.mover == null &&
            st.moverAdditive == null &&
            st.relative == null &&
            st.moverTransient == null &&
            st.moverTransientAdditive == null) {
          continue;
        }
        if (identical(moving, states)) moving = {...states};
        moving[a] = AgentState(
          st.pose,
          st.properties,
          null,
          0,
          null,
          st.absolutePose,
          st.transientProperties,
        );
      }
    }
    world.update(
      moving,
      (a, k) => properties(a)[k],
      propertyAgents: propertyAgentList,
      dt: dt,
      scanStamp: _scanStamp,
      written: _locationWritten,
    );
  }

  /// The render side after [updateMovers]: `Scene: Location Info` written
  /// since (its key callback re-parents the node at the flush that follows
  /// the write: flush #6 for the dialogs' chores and
  /// `EnginePostUpdate`), then the camera.
  void finishWorld() {
    world.update(
      states,
      (a, k) => properties(a)[k],
      propertyAgents: propertyAgentList,
      scanStamp: _scanStamp,
      written: _locationWritten,
      movers: false,
    );
    camera.update();
  }
}
