// The callbacks of a root chore's removal, reactivation and stop.
part of 'engine.dart';

extension ChoreEngineRoots on ChoreEngine {
  /// A root chore's removal ([Controller.onRemoved]): it leaves [playing].
  /// A `ControllerStop`'d chore stays (inactive, contribution 0: its held
  /// transient keys mirror R) until it is killed, and `ControllerPlay`
  /// resumes it [ORACLE harness ControllerStop held keys].
  void Function() _rootRemovedFn(ChoreInst inst) => () {
    if (rules.linesEndWithChore) _endLinesOf(inst);
    if (_roots.remove(inst)) {
      _unrouteTree(inst);
      _unbindRoot(inst);
      if (!_advancing) removedSincePass.add(inst);
      _playingVersion++;
      for (final f in [...rootRemoved]) {
        f(inst);
      }
    }
  };

  /// Minecraft2.exe's Subtitle hangs on its controller's end callbacks
  /// (+0xc0, which Kill and the end fire), so the lines of a chore that goes
  /// end in that frame, not at the next frame's resource update
  /// (formats/s2/chores.md, "A line ends with its chore").
  void _endLinesOf(ChoreInst root) {
    final gone = [
      for (final MapEntry(:key, :value) in _active.entries)
        if (identical(value.$1, root)) key,
    ];
    for (final b in gone) {
      _active.remove(b);
      _end(b, root);
    }
  }

  /// A root chore's reactivation: each chore agent's attachment is written
  /// again, as at the play, so a Lua-detached prop goes back on it
  /// [ORACLE ep101 TownFair skM1_idle_otisHoldsAxe resume]; then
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

  /// A root chore's deactivation: its agents attached without "leave
  /// attached" detach.
  void Function() _rootStopped(ChoreInst inst, List<ChoreAgentInst> attached) =>
      () {
        // Inactive with !mbLeaveAttachedWhenComplete: the exe detaches keeping
        // the world pose. The world pose isn't known here; D1 never detaches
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
