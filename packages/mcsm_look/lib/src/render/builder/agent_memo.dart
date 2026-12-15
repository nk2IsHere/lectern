import '../frame_source.dart';

/// An agent memo's value for an agent and the keys' version and set it
/// was made under, changed in place when it is made again (perf: a record
/// per animated agent and slot a frame).
final class AgentMemoEntry {
  AgentMemoEntry(this.version, this.value, this.keysSet);
  int version;
  Object? value;
  Object? keysSet;
}

/// One slot of agent memos with an entry per agent name. The entry is found
/// by the agent's number ([SceneAgent.id]) once the name's entry was found
/// for that agent object. An agent without a number is looked up by its
/// name.
final class AgentMemo {
  // alloc: once per slot
  final _byName = <String, AgentMemoEntry>{};

  /// Per number the agent object whose name's entry [_byId] holds.
  // alloc: once per slot
  final _ids = <SceneAgent?>[];
  // alloc: once per slot
  final _byId = <AgentMemoEntry?>[];

  /// [a]'s name's entry, or null when it has none.
  AgentMemoEntry? operator [](SceneAgent a) {
    final id = a.id;
    if (id >= 0 && id < _ids.length && identical(_ids[id], a)) {
      return _byId[id];
    }
    final e = _byName[a.name];
    if (e != null && id >= 0) _remember(id, a, e);
    return e;
  }

  /// The gathers of draws over this memo that keep no state for the next
  /// frame, such as a warm-up's. Such a gather may change the kept draws of
  /// the agents whose entries it shares.
  int unkeptGathers = 0;

  /// The entries that took the value of an agent of another property set
  /// than the one before, such as two agents of one name in two views.
  int replaced = 0;

  /// Keeps [value] for [a] under keys' version [v], in [a]'s name's entry.
  void set(SceneAgent a, int v, Object? value) {
    final had = this[a];
    if (had != null) {
      if (!identical(had.keysSet, a.keysSet)) replaced++;
      had
        ..version = v
        ..value = value
        ..keysSet = a.keysSet;
      return;
    }
    // alloc: an agent name's first entry
    final e = _byName[a.name] = AgentMemoEntry(v, value, a.keysSet);
    if (a.id >= 0) _remember(a.id, a, e);
  }

  void _remember(int id, SceneAgent a, AgentMemoEntry e) {
    if (id >= _ids.length) _grow(id);
    _ids[id] = a;
    _byId[id] = e;
  }

  // alloc-cold: a number past the lists' length
  void _grow(int id) {
    final n = id + 1 > _ids.length * 2 ? id + 1 : _ids.length * 2;
    _ids.length = n;
    _byId.length = n;
  }

  /// The number of names with an entry.
  int get length => _byName.length;

  // alloc-cold: once per scene close.
  /// Drops the entries of the names that [gone] holds.
  void removeWhere(bool Function(String name) gone) {
    _byName.removeWhere((name, _) => gone(name));
    _ids.fillRange(0, _ids.length, null);
    _byId.fillRange(0, _byId.length, null);
  }
}

/// [agentMemoIn]'s answer when nothing is kept.
const agentMemoMiss = Object();

/// [make]'s value for agent [a] in a slot's [memo], computed again only when
/// the agent's keys may have changed (SceneAgent.keysVersion) or the source
/// can't tell; [make] must read nothing but [a]'s keys and data that never
/// change.
T agentMemoIn<T>(AgentMemo memo, SceneAgent a, T Function() make) {
  final v = a.keysVersion;
  if (v == null) return make();
  final had = memo[a];
  if (had != null && had.version == v && identical(had.keysSet, a.keysSet)) {
    return had.value as T;
  }
  final value = make();
  memo.set(a, v, value);
  return value;
}

/// [agentMemoIn]'s kept value for [a] in [memo], or [agentMemoMiss] when it
/// must be made ([agentMemoPut]): a walk over every agent passes no closure,
/// which would allocate one (and its context) per agent a frame.
Object? agentMemoGet(AgentMemo memo, SceneAgent a) {
  final v = a.keysVersion;
  if (v == null) return agentMemoMiss;
  final had = memo[a];
  if (had != null && had.version == v && identical(had.keysSet, a.keysSet)) {
    return had.value;
  }
  return agentMemoMiss;
}

/// Keeps [value], made for [a] after [agentMemoGet] missed.
T agentMemoPut<T>(AgentMemo memo, SceneAgent a, T value) {
  if (a.keysVersion case final v?) memo.set(a, v, value);
  return value;
}
