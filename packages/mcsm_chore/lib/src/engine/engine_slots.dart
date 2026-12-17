// Each agent name's tables in the engine, found once per name.
part of 'engine.dart';

/// One spelling of an agent name in the engine. Two spellings of one agent
/// have a slot each, with their own latest and kept states, and share the
/// agent's [_Current].
final class _AgentSlot {
  _AgentSlot(this.name) : lower = lowerName(name);

  final String name, lower;

  /// The latest state with a pose. Null before the first and after the
  /// agent was forgotten. The engine's latest states in their order are the
  /// slots of [ChoreEngine._lastOrder].
  AgentState? last;

  /// The two states the values pass writes into.
  AgentState? keptA, keptB;

  /// The agent's [_Current] as found at the engine's [ChoreEngine._currentGen]
  /// of [currentAt].
  _Current? current;
  int currentAt = -1;

  /// The skeleton and the mesh joints that the slice gave the name at the
  /// slice's agent epoch [epoch] and snapshot reads [reads].
  int epoch = -1, reads = -1;
  SkeletonData? skeleton;
  List<bool>? meshJoints;
  bool skeletonMade = false, meshJointsMade = false;

  /// The value records of the name's last values pass, and the entity of
  /// [valueStore] that mixes them, -1 for none.
  ValueOps? values;
  int valueId = -1;
  ChorePoses? valueStore;
}

extension ChoreEngineSlots on ChoreEngine {
  /// The slot of [name], made on the first ask.
  _AgentSlot _slotOf(String name) => _slots[name] ?? _newSlot(name);

  // alloc-cold: once per agent name
  _AgentSlot _newSlot(String name) => _slots[name] = _AgentSlot(name);

  /// The agent's [_Current], null when it has none.
  _Current? _currentOf(_AgentSlot s) {
    if (s.currentAt != _currentGen) {
      s
        ..current = _current[s.lower]
        ..currentAt = _currentGen;
    }
    return s.current;
  }

  /// The agent's [_Current], made when it has none.
  _Current _currentFor(_AgentSlot s) => _currentOf(s) ?? _newCurrent(s);

  // alloc-cold: once per agent
  _Current _newCurrent(_AgentSlot s) {
    final c = _current[s.lower] = _Current();
    _currentGen++;
    return c;
  }

  /// Sets the slot's latest state, which joins [ChoreEngine._lastOrder]
  /// when the slot had none.
  void _setLast(_AgentSlot s, AgentState state) {
    if (s.last == null) _lastOrder[s.name] = s;
    s.last = state;
  }

  /// Takes the slot's lookups of the slice again when the slice's names may
  /// resolve differently.
  void _slotLookups(_AgentSlot s) {
    final sl = slice;
    final epoch = sl.namesCacheable ? sl.agentEpoch : -1;
    if (epoch < 0 || s.epoch != epoch || s.reads != sl.snapReads) {
      s
        ..epoch = epoch
        ..reads = sl.snapReads
        ..skeletonMade = false
        ..meshJointsMade = false;
    }
  }

  /// [_skeleton] of the slot's name.
  SkeletonData? _skeletonOf(_AgentSlot s) {
    _slotLookups(s);
    if (!s.skeletonMade) {
      s
        ..skeleton = _skeleton(s.name)
        ..skeletonMade = true;
    }
    return s.skeleton;
  }

  /// [_meshJointsOf] of the slot's name over [sk].
  List<bool>? _slotMeshJoints(_AgentSlot s, SkeletonData sk) {
    if (!rules.skeletonsKeepMeshJoints) return null;
    // Only the mesh joints over the name's own skeleton are kept.
    if (!identical(_skeletonOf(s), sk)) return _meshJointsOf(s.name, sk);
    if (!s.meshJointsMade) {
      s
        ..meshJoints = _meshJointsOf(s.name, sk)
        ..meshJointsMade = true;
    }
    return s.meshJoints;
  }

  // alloc-cold: once per destroyed agent
  /// Drops the latest and kept states of every spelling of [lower].
  void _forgetSlots(String lower) {
    _lastOrder.removeWhere((_, s) => s.lower == lower);
    for (final s in _slots.values) {
      if (s.lower != lower) continue;
      s
        ..last = null
        ..keptA = null
        ..keptB = null;
    }
  }

  /// The slots after a snapshot read [_lastOrder]'s latest states.
  void _slotsRead(Map<String, AgentState> last) {
    _route.changes++;
    for (final s in _slots.values) {
      if (s.valueId >= 0 && identical(s.valueStore, _posesOrNull)) {
        poses.despawnClock(s.valueId);
      }
    }
    _slots.clear();
    _lastOrder.clear();
    _currentGen++;
    last.forEach((name, state) => _setLast(_slotOf(name), state));
  }
}
