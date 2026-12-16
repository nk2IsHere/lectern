part of 'mesh_draws.dart';

/// The gather of a drawn view's draws of one kind as kept from frame to
/// frame, with its list, the agent runs that it holds and what it was made
/// under. A frame whose source lists its changed agents ([ChangedAgents])
/// visits only those ([_gatherChanges]).
final class _GatherState {
  /// The count of gathers, the source's walk of the last and the agent
  /// list, agent memo, frame memory and gathers of other frames that it was
  /// made under.
  int build = 0, walk = -1, others = -1, replaced = -1;
  List<SceneAgent>? agents;
  AgentMemo? memo;
  Object? memory;

  /// The gather's list as last given.
  List<MeshDraw> list = const [];

  /// The kept draws of each agent of [list] in order. [runOf] holds the
  /// place in [runs] of each agent by its number, −1 for an agent without
  /// draws.
  // alloc: once per kept gather
  final runs = KeptList<_Gathered>();
  // alloc: once per kept gather
  final runOf = KeptList<int>();

  /// The rigs of the agents of [list] with their rig agents.
  // alloc: once per kept gather
  final rigAgents = KeptList<SceneAgent>();
  // alloc: once per kept gather
  final rigs = KeptList<CinRig>();

  /// The runs with warnings, which every frame reports again.
  // alloc: once per kept gather
  final warned = KeptList<_Gathered>();

  /// The kept draws of the drawn agents that the last gather visited, all
  /// of them when it visited every agent ([all]).
  // alloc: once per kept gather
  final visited = KeptList<_Gathered>();
  bool all = true;

  /// Starts a gather of every agent of frame [f].
  void begin(BuildFrame f, AgentMemo memo) {
    build++;
    all = true;
    _clearRuns();
    visited.clear();
    this.memo = memo;
    memory = f.memory;
    others = memo.unkeptGathers;
    final s = f.source;
    agents = s.agents;
    walk = s is ChangedAgents ? (s as ChangedAgents).walks : -1;
  }

  void _clearRuns() {
    runs.clear();
    runOf.fillRange(0, runOf.length, -1);
    rigAgents.clear();
    rigs.clear();
    warned.clear();
  }

  /// Adds agent [a]'s draws [g] as the next run.
  void run(SceneAgent a, _Gathered g) {
    final id = a.id;
    if (id >= 0) {
      if (id >= runOf.length) _grow(id);
      runOf[id] = runs.length;
    }
    runs.add(g);
    visited.add(g);
    if (g.warnings.isNotEmpty) warned.add(g);
    if (g._rig case final CinRig r when !rigs.contains(r)) {
      rigs.add(r);
      rigAgents.add(g._keys._rigAgent!);
    }
  }

  // alloc-cold: an agent number past the list's length
  void _grow(int id) {
    final n = id + 1 > runOf.length * 2 ? id + 1 : runOf.length * 2;
    while (runOf.length < n) {
      runOf.add(-1);
    }
  }
}

/// The kept gathers by source and slot (meshDraws's `slot`).
final _gatherStates = Expando<List<_GatherState?>>('kept gathers');

/// [meshDraws] of frame [f]. A drawn view whose source lists its changed
/// agents takes its last frame's list with the runs of those agents made
/// again. Other frames gather every agent.
List<MeshDraw> _gatherKept(BuildFrame f, bool shadow) {
  final slot = (shadow ? 1 : 0) | (f.everyAgent ? 2 : 0);
  if (f.context.slots == null) {
    return _keptDraws(f, slot, _gather(f, f.source.agents, shadow));
  }
  // alloc: once per source
  final states = _gatherStates[f.source] ??= List.filled(4, null);
  // alloc: once per source and slot
  final st = states[slot] ??= _GatherState();
  if (_gatherChanges(f, st, shadow, slot) case final list?) {
    changeCounts[0]++;
    return changeCheck ? _checkGather(f, shadow, list) : list;
  }
  changeCounts[1]++;
  st.list = _keptDraws(f, slot, _gather(f, f.source.agents, shadow, st));
  st.replaced = st.memo!.replaced;
  return st.list;
}

/// The agents of a walk of the changed agents, in scratch.
final _changedScratch = KeptList<SceneAgent>();

/// Visits the agents that [f]'s source made again since [st]'s gather and
/// returns the kept list. Returns null when every agent must be gathered.
/// This is the case when the source does not list them, the agent list,
/// memo or memory is another, a rig of the list is another object, a gather
/// of another frame came between or an agent took another agent's memo.
List<MeshDraw>? _gatherChanges(
  BuildFrame f,
  _GatherState st,
  bool shadow,
  int slot,
) {
  final source = f.source;
  if (source is! ChangedAgents || f.everyAgent) return null;
  final agents = source.agents;
  final memo = f.memory.agentMemo[_meshDrawsSlot];
  if (memo == null ||
      !identical(agents, st.agents) ||
      !identical(memo, st.memo) ||
      !identical(f.memory, st.memory) ||
      st.others != memo.unkeptGathers ||
      st.replaced != memo.replaced) {
    return null;
  }
  final changes = source as ChangedAgents;
  final changed = _changedScratch..clear();
  if (!changes.changedSince(st.walk, changed)) return null;
  final rigs = _cachesOf(f).rigs;
  if (!identical(rigs._f, f)) rigs.begin(f);
  for (var i = 0; i < st.rigs.length; i++) {
    if (!identical(rigs._rigOfAgent(st.rigAgents[i]), st.rigs[i])) {
      return null;
    }
  }
  st
    ..build += 1
    ..all = false
    ..walk = changes.walks;
  final visited = st.visited..clear();
  var reshaped = false;
  for (var i = 0; i < changed.length; i++) {
    final a = changed[i];
    final id = a.id;
    final at = id >= 0 && id < st.runOf.length ? st.runOf[id] : -1;
    final g = _visit(f, a, shadow, memo, rigs, false, st);
    if (g == null) {
      if (at >= 0) reshaped = true;
      continue;
    }
    // An agent whose versions held keeps its rows and its last world.
    changeCounts[4]++;
    if (g._visitedAt == st.build) {
      changeCounts[5]++;
      visited.add(g);
    }
    if (id < 0 || at < 0 || !identical(st.runs[at], g) || g._changed) {
      reshaped = true;
    }
    // A new rig or warnings of the agent go into the runs' lists.
    if (g._rig case final CinRig r when !st.rigs.contains(r)) {
      reshaped = true;
    }
    if (g.warnings.isNotEmpty && g._warnedAt != st.build) {
      g._warnedAt = st.build;
      f.context.warnings.addAll(g.warnings);
      if (!st.warned.contains(g)) reshaped = true;
    }
  }
  st.replaced = memo.replaced;
  if (reshaped) {
    final list = _regather(f, st, shadow, agents, memo, rigs);
    if (list == null) return null;
    return st.list = _keptDraws(f, slot, list);
  }
  final warned = st.warned;
  for (var i = 0; i < warned.length; i++) {
    final g = warned[i];
    if (g._warnedAt != st.build) f.context.warnings.addAll(g.warnings);
  }
  return st.list;
}

/// The list of every drawn agent's kept draws in [agents]' order, with
/// [st]'s runs made again. Returns null when an agent's draws were not
/// kept for it.
List<MeshDraw>? _regather(
  BuildFrame f,
  _GatherState st,
  bool shadow,
  List<SceneAgent> agents,
  AgentMemo memo,
  _RigFinder rigs,
) {
  final out = _gathered..clear();
  st._clearRuns();
  for (var i = 0; i < agents.length; i++) {
    final a = agents[i];
    if (!a.visible || a.meshes.isEmpty) continue;
    final g = _agentKeysIn(memo, a)._gathers[shadow ? 1 : 0];
    if (!g._valid || !identical(g._agent, a) || g._every) return null;
    out.addAll(g.draws);
    if (g.warnings.isNotEmpty && g._warnedAt != st.build) {
      f.context.warnings.addAll(g.warnings);
    }
    final id = a.id;
    if (id >= 0) {
      if (id >= st.runOf.length) st._grow(id);
      st.runOf[id] = st.runs.length;
    }
    st.runs.add(g);
    if (g.warnings.isNotEmpty) st.warned.add(g);
    if (g._rig case final CinRig r when !st.rigs.contains(r)) {
      st.rigs.add(r);
      st.rigAgents.add(g._keys._rigAgent!);
    }
  }
  return out;
}

/// Keeps the world of every agent with draws in [f]'s default batches as its
/// last world, after the frame's draws. After a gather of the changed agents
/// only the agents that it visited are kept again. The others' worlds hold.
void keepDrawnWorlds(BuildFrame f) {
  final draws = meshDraws(f);
  final st = f.context.slots == null
      ? null
      : _gatherStates[f.source]?[f.everyAgent ? 2 : 0];
  if (st != null && !st.all && identical(st.list, draws)) {
    final visited = st.visited;
    for (var i = 0; i < visited.length; i++) {
      final g = visited[i];
      if (g.draws.isNotEmpty) f.memory.keepWorld(g._agent!);
    }
    return;
  }
  SceneAgent? last;
  for (var i = 0; i < draws.length; i++) {
    final d = draws[i];
    // Once per agent: its draws come together.
    if (identical(d.agent, last)) continue;
    last = d.agent;
    f.memory.keepWorld(d.agent);
  }
}

/// The draws of the default batches of the agents that the last gather of
/// [f]'s drawn view visited, which hold every draw whose spheres it placed
/// or that it made, in scratch until the next call. Returns null when that
/// gather visited every agent or [f] keeps no gather, as every draw may then
/// have changed.
List<MeshDraw>? changedDefaultDraws(BuildFrame f) {
  final draws = meshDraws(f);
  final st = f.context.slots == null
      ? null
      : _gatherStates[f.source]?[f.everyAgent ? 2 : 0];
  if (st == null || st.all || !identical(st.list, draws)) return null;
  final out = _changedDraws..clear();
  final visited = st.visited;
  for (var i = 0; i < visited.length; i++) {
    out.addAll(visited[i].draws);
  }
  return out;
}

final _changedDraws = KeptList<MeshDraw>();

/// MCSM_CHANGE_CHECK=1 makes the draws of every agent again after each
/// gather of the changed agents and the rows of every run after each pass
/// that kept its runs. It reports the lists that differ.
final changeCheck = Platform.environment['MCSM_CHANGE_CHECK'] == '1';

/// The compares of the change check and the lists that differed.
int changeChecks = 0, changeMisses = 0;

/// The drawn views' gathers of the changed agents and of every agent, the
/// passes' rows made by their changed runs and by every run, the agents
/// that the gathers of the changed agents visited and those of them whose
/// versions changed, so far.
// alloc: once
final changeCounts = List<int>.filled(6, 0);

// alloc-cold: MCSM_CHANGE_CHECK runs only
/// Gathers every agent of [f] after a gather of the changed agents gave
/// [list] and reports a difference. Returns the full gather's list.
List<MeshDraw> _checkGather(BuildFrame f, bool shadow, List<MeshDraw> list) {
  final full = _gather(f, f.source.agents, shadow).toList();
  f.memory.agentMemo[_meshDrawsSlot]!.unkeptGathers--;
  changeChecks++;
  var same = full.length == list.length;
  for (var i = 0; same && i < full.length; i++) {
    same = identical(full[i], list[i]);
  }
  if (same) return list;
  if (++changeMisses <= 40) {
    final at = _firstDiff(full, list);
    stderr.writeln(
      'change check frame ${f.memory.frame}: the gather of '
      '${shadow ? 'shadow' : 'default'} batches kept ${list.length} draws '
      'where every agent gives ${full.length}, first at $at '
      '(${at < full.length ? full[at].label : '-'})',
    );
  }
  return full;
}

int _firstDiff<T>(List<T> a, List<T> b) {
  var i = 0;
  while (i < a.length && i < b.length && identical(a[i], b[i])) {
    i++;
  }
  return i;
}
