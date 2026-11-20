// The frame's chore values and poses, and their property output.
part of 'runtime.dart';

extension RuntimeChoreValues on Runtime {
  /// The game's step 15: every chore's property and Mover values, the
  /// poses still last frame's ([ChoreEngine.evaluateValues]); [updatePoses]
  /// mixes the poses later in the frame.
  void updateChoreValues() {
    _goneSinceValues.clear();
    states = engine.evaluateValues();
  }

  /// The frame's poses, mixed after the Movers as the exe's lazy
  /// SkeletonInstance update does at their first use in the frame: look-ats
  /// aim from the world as it now stands.
  void updatePoses() {
    states = engine.evaluatePoses(states);
    world.recordPoses(states);
  }

  /// The render step's mix of the skeletons [updatePoses] held
  /// ([ChoreEngine.mixesFirst]) that the frame's view test [inView] now
  /// takes.
  void mixHeldPoses(bool Function(String agent) inView) {
    engine.mixHeld(states, inView);
    final mixed = engine.heldMixed;
    for (var i = 0; i < mixed.length; i++) {
      world.recordPose(mixed[i], states[mixed[i]]!);
    }
  }

  /// A played chore's transient values (AddAnimation, per found chore agent in
  /// chore order, nested chores too): each agent's keys become E's own
  /// ([PropertyView.holdAtPlay]).
  void _holdTransient(ChoreInst inst) {
    for (final ai in inst.agents) {
      final keys = engine.transientKeysOf(ai);
      if (keys.isNotEmpty) {
        final a = slice.agent(ai.sceneAgent);
        if (a != null || _viewByName.containsKey(lowerName(ai.sceneAgent))) {
          properties(ai.sceneAgent, entry: a).holdAtPlay(keys);
        }
      }
      for (final rb in ai.bindings) {
        if (rb.nested case final n?) _holdTransient(n);
      }
    }
  }

  /// Frame step 16 (AnimationManager): the mixed property values are
  /// written into the agents' sets (equality-guarded). With [order] (the
  /// agent's creation rank) the agents go in that order, as the exe walks
  /// its AnimationManagers: one per agent, kept in a global list in creation
  /// order. The order decides which key callbacks the next flush runs first
  /// (see formats/telltale/engine-api/properties.md, "Order of the agents")
  /// [ORACLE ep102 adv_theNetherTransition].
  void applyChoreProperties({int Function(String agent)? order}) {
    if (order == null) {
      for (final MapEntry(:key, :value) in states.entries) {
        properties(key).applyChoreOutput(
          value.properties,
          value.transientProperties,
          engine.transientHeldOf(key),
        );
      }
      return;
    }
    // Stable: equal ranks keep the chores' order. The agents and their
    // ranks rarely change between frames, so last frame's order is kept
    // while both are the same (perf: the sort was ~2 ms a frame with ~800
    // agents).
    // The states as parallel key/value lists, refilled in place (perf: no
    // list of MapEntry objects per frame).
    final n = states.length;
    if (_applyKeys.length < n) {
      _applyKeys = List<String>.filled(n * 2, '');
      _applyValues = List<AgentState?>.filled(n * 2, null);
    }
    final keys = _applyKeys, values = _applyValues;
    var fill = 0;
    states.forEach((k, v) {
      keys[fill] = k;
      values[fill++] = v;
    });
    var same = n == _orderKeys.length;
    var ranks = _applyRanks;
    if (ranks.length < n) ranks = _applyRanks = Int64List(n * 2);
    for (var i = 0; i < n; i++) {
      final key = keys[i];
      final r = ranks[i] = order(key);
      if (same && (_orderKeys[i] != key || _orderRanks[i] != r)) same = false;
    }
    if (!same) {
      _orderKeys = keys.sublist(0, n);
      _orderRanks = Int64List.fromList(ranks.sublist(0, n));
      _orderPerm = Int32List(n);
      for (var i = 0; i < n; i++) {
        _orderPerm[i] = i;
      }
      final sortRanks = _orderRanks;
      _orderPerm.sort((a, b) {
        final ra = sortRanks[a], rb = sortRanks[b];
        return ra != rb ? ra.compareTo(rb) : a - b;
      });
    }
    final perm = _orderPerm;
    for (var k = 0; k < perm.length; k++) {
      final i = perm[k];
      final value = values[i]!;
      properties(keys[i]).applyChoreOutput(
        value.properties,
        value.transientProperties,
        engine.transientHeldOf(keys[i]),
      );
    }
    // The frame's states aren't kept past it from here.
    if (n > 0) values.fillRange(0, n, null);
  }
}
