// The callbacks of a root chore's removal, reactivation and stop.
part of 'engine.dart';

extension ChoreEngineRoots on ChoreEngine {
  /// A root chore's removal ([Controller.onRemoved]): it leaves [playing].
  /// A `ControllerStop`'d chore stays (inactive, contribution 0: its held
  /// transient keys mirror R) until it is killed, and `ControllerPlay`
  /// resumes it [ORACLE 2026-10-30].
  void Function() _rootRemovedFn(ChoreInst inst) => () {
    if (_roots.remove(inst)) {
      _playingVersion++;
      for (final f in [...rootRemoved]) {
        f(inst);
      }
    }
  };

  /// A root chore's reactivation (+0x94 with the controller active,
  /// 0x7deb10): each chore agent's attachment is written again, as at the
  /// play [ORACLE 2026-10-30: the exe puts a Lua-detached prop back on its
  /// ChoreAgent attachment when the stopped chore is played again]; then
  /// [rootResumed].
  void Function() _rootActivated(
    ChoreInst inst,
    List<ChoreAgentInst> attached,
  ) => () {
    for (final ai in attached) {
      _locations[lowerName(ai.sceneAgent)] = ai.attach!;
      _attachments.add(AttachmentEvent(ai.sceneAgent, ai.attach!));
    }
    for (final f in [...rootResumed]) {
      f(inst);
    }
  };

  /// A root chore's deactivation (+0x94, 0x7deb10): its agents attached
  /// without "leave attached" detach.
  void Function() _rootStopped(ChoreInst inst, List<ChoreAgentInst> attached) =>
      () {
        // Inactive with !mbLeaveAttachedWhenComplete: detach keeping the world
        // pose (0x7df2fb). The world pose isn't known here; D1 never detaches
        // (every attachment leaves attached), so the local identity is written.
        for (final ai in attached) {
          if (ai.agent.attachment!.leaveAttached) continue;
          _attachments.add(
            AttachmentEvent(
              ai.sceneAgent,
              const LocationInfo(
                '',
                LocationInfo.rootNode,
                [0, 0, 0, 1],
                [0, 0, 0],
              ),
            ),
          );
        }
      };
}
