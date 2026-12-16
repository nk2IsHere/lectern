part of 'mesh_draws.dart';

/// One agent's rows in a pass slot as last made ([agentRows]) with the frame
/// they were made under, its draws and their row ids and plans. [registers]
/// holds the kept draws to register again, one per distinct set of roles
/// and each that binds a role per material.
final class _AgentRows {
  _AgentRows(
    this.frame,
    this.draws,
    this.ids,
    this.plans,
    this.rowDraws,
    this.registers,
    this.placeFree,
  );
  final _AgentFrame frame;

  /// Whether every row's draw binds its agent's BufferObject by role or
  /// binds none. Such rows hold while the agent moves.
  final bool placeFree;
  final List<MeshDraw> draws;

  /// Each row's draw (a draw whose plan is null makes no row).
  final List<MeshDraw> rowDraws;
  final List<int> ids;
  final List<DrawPlan> plans;
  final List<(_Kept, MeshDraw)> registers;
}

/// The rows of [draws] (one agent's, in their order) in pass slot [keep],
/// added to [ids] and [out]: last frame's plans again while the agent's
/// frame is last frame's (the same [_AgentFrame]) and its draws are the
/// same, their roles registered once per distinct set and the roles per
/// material of each row that binds one (the own-renderer design, R0c: an
/// agent that holds costs a few comparisons, none of its batches visited);
/// else each draw's [plan], which must be the pass's kept draw in [keep]
/// for the agent's rows to be kept.
void agentRows(
  BuildFrame f,
  List<MeshDraw> draws,
  KeepSlot keep,
  DrawPlan? Function(MeshDraw) plan,
  List<int> ids,
  List<DrawPlan> out, [
  List<MeshDraw>? rowDraws,
]) {
  final first = draws.first;
  final keys = first._agent;
  final had = keys._rowsIn(keep);
  if (had != null &&
      first.agent.textures == null &&
      _frameHolds(had.frame, had.placeFree, f, first) &&
      _sameDraws(had.draws, draws) &&
      _skinHolds(f, had.registers)) {
    for (final (k, d) in had.registers) {
      k.again(f, d);
    }
    ids.addAll(had.ids);
    out.addAll(had.plans);
    rowDraws?.addAll(had.rowDraws);
    return;
  }
  final rowIds = <int>[], plans = <DrawPlan>[], drawn = <MeshDraw>[];
  final registers = <(_Kept, MeshDraw)>[];
  final sets = <int>{};
  var keepable = first.agent.textures == null, placeFree = true;
  for (final d in draws) {
    final p = plan(d);
    if (p == null) continue;
    rowIds.add(d.rowId);
    plans.add(p);
    drawn.add(d);
    final k = d._batches.keptIn(keep)?[d.batchIndex];
    if (k == null || !identical(k.plan, p)) {
      keepable = false;
      continue;
    }
    if (k.objectVersion >= 0) placeFree = false;
    // What again() registers: the roles and the light blocks' variant (by
    // lightmap), once per set. A skinned row and a row that binds a role per
    // material register their own, as the skinning is per mesh and those
    // roles are per material.
    final set = k.roles | (d.lightmap != null ? 1 << 20 : 0);
    if (k.skinned || k.roles & _perMaterialRoles != 0 || sets.add(set)) {
      registers.add((k, d));
    }
  }
  keys._keepRows(
    keep,
    keepable
        ? _AgentRows(
            _agentFrame(f, first),
            List.of(draws),
            rowIds,
            plans,
            drawn,
            registers,
            placeFree,
          )
        : null,
  );
  ids.addAll(rowIds);
  out.addAll(plans);
  rowDraws?.addAll(drawn);
}

/// The roles that a draw binds per material.
const _perMaterialRoles =
    _materialBaseRole | _materialMainRole | _standardRole | _libraryRole;

/// Whether every skinned draw in [registers] reads its mesh's place in this
/// frame's skinning ([_Kept.skinHolds]).
bool _skinHolds(BuildFrame f, List<(_Kept, MeshDraw)> registers) {
  for (var i = 0; i < registers.length; i++) {
    final (k, d) = registers[i];
    if (!k.skinHolds(f, d)) return false;
  }
  return true;
}

bool _sameDraws(List<MeshDraw> a, List<MeshDraw> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (!identical(a[i], b[i])) return false;
  }
  return true;
}

/// [gathered] as the list kept from the last frame of [f]'s source while it
/// holds the same draws in the same order (perf: hundreds of draws copied
/// twice a frame; nothing writes a frame's draw list). Kept per source and
/// [slot], so frames of other sources (a warm-up's) don't take turns with
/// the view's.
List<MeshDraw> _keptDraws(BuildFrame f, int slot, List<MeshDraw> gathered) {
  final kept = _lastDraws[f.source] ??= List.filled(4, const <MeshDraw>[]);
  return kept[slot] = keptCopyOf(kept[slot], gathered);
}

final _lastDraws = Expando<List<List<MeshDraw>>>('kept mesh draws');

/// A pass's rows of agent runs ([agentRows]) as last made, with the runs
/// that they were made from. The lists are the same objects from frame to
/// frame. [changed] is set when the last [passRows] gave other rows than
/// the call before it.
final class PassRows {
  // alloc: once per source and pass slot
  final ids = KeptList<int>();
  // alloc: once per source and pass slot
  final plans = KeptList<DrawPlan>();
  // alloc: once per source and pass slot
  final drawn = KeptList<MeshDraw>();
  bool changed = true;

  /// The rows' set as the pass last kept it ([keptRowSet]).
  RowSet? set;

  /// The draws and their version that the runs were made from, the gather
  /// and its build that they were made in.
  List<MeshDraw>? _from;
  int _version = -1, _build = -1;
  _GatherState? _gather;

  /// The first draw of each run in [_from]. [_rowStart] holds the first row
  /// of each run in [ids] with the count of rows after the last run.
  // alloc: once per source and pass slot
  final _runStart = KeptList<int>();
  // alloc: once per source and pass slot
  final _rowStart = KeptList<int>();

  /// A run's rows while they are made, in scratch.
  // alloc: once per source and pass slot
  final _ids = KeptList<int>();
  // alloc: once per source and pass slot
  final _plans = KeptList<DrawPlan>();
  // alloc: once per source and pass slot
  final _drawn = KeptList<MeshDraw>();
}

/// [keep]'s rows of the agent runs of [draws], the draws of kind [kind]
/// (0 the default batches, 1 the shadow batches) that frame [f]'s pass
/// gives rows, at version [version] of the list. Each run takes [agentRows]
/// with [plan]. The runs whose agents the gather did not visit in this or
/// the last frame keep their rows and register their roles again, while
/// the frame's inputs of every agent hold ([frameWideHolds]). Returns the
/// pass's kept rows.
PassRows passRows(
  BuildFrame f,
  KeepSlot keep,
  List<MeshDraw> draws,
  int version,
  int kind,
  DrawPlan? Function(MeshDraw) plan,
) {
  // alloc: once per source and pass slot
  final byKeep = _passRowsOf[f.source] ??= {};
  // alloc: once per source and pass slot
  final p = byKeep[keep] ??= PassRows();
  final st = f.context.slots == null
      ? null
      : _gatherStates[f.source]?[kind | (f.everyAgent ? 2 : 0)];
  final kept =
      st != null &&
      !st.all &&
      identical(st, p._gather) &&
      identical(draws, p._from) &&
      version == p._version &&
      st.build == p._build + 1 &&
      frameWideHolds(f);
  p
    .._gather = st
    .._build = st?.build ?? -1
    .._from = draws
    .._version = version;
  if (kept) {
    changeCounts[2]++;
    _keptRuns(f, p, keep, draws, kind, plan);
    if (changeCheck) _checkRuns(f, p, keep, draws, plan);
  } else {
    changeCounts[3]++;
    _allRuns(f, p, keep, draws, plan);
  }
  return p;
}

// alloc-cold: MCSM_CHANGE_CHECK runs only
/// Makes the rows of every run of [draws] after [p] kept its runs and
/// reports a difference. [p] then holds the rows of every run.
void _checkRuns(
  BuildFrame f,
  PassRows p,
  KeepSlot keep,
  List<MeshDraw> draws,
  DrawPlan? Function(MeshDraw) plan,
) {
  final ids = [...p.ids], plans = [...p.plans];
  final changed = p.changed;
  _allRuns(f, p, keep, draws, plan);
  changeChecks++;
  var same = ids.length == p.ids.length;
  for (var i = 0; same && i < ids.length; i++) {
    same = ids[i] == p.ids[i] && identical(plans[i], p.plans[i]);
  }
  p.changed = changed || !same;
  if (same || ++changeMisses > 40) return;
  final at = _firstDiff(ids, p.ids);
  stderr.writeln(
    'change check frame ${f.memory.frame}: ${keep.name} kept ${ids.length} rows '
    'where every run gives ${p.ids.length}, first at $at '
    '(${at < p.ids.length ? p.drawn[at].label : '-'})',
  );
}

final _passRowsOf = Expando<Map<KeepSlot, PassRows>>('kept pass rows');

/// Makes [p]'s rows of every run of [draws].
void _allRuns(
  BuildFrame f,
  PassRows p,
  KeepSlot keep,
  List<MeshDraw> draws,
  DrawPlan? Function(MeshDraw) plan,
) {
  final ids = p.ids, plans = p.plans, drawn = p.drawn;
  final had = ids.length;
  final sameIds = p._ids
    ..clear()
    ..addAll(ids);
  final samePlans = p._plans
    ..clear()
    ..addAll(plans);
  ids.clear();
  plans.clear();
  drawn.clear();
  p._runStart.clear();
  p._rowStart.clear();
  var start = 0;
  for (var i = 1; i <= draws.length; i++) {
    if (i < draws.length && identical(draws[i].agent, draws[start].agent)) {
      continue;
    }
    p._runStart.add(start);
    p._rowStart.add(ids.length);
    agentRows(f, _runOf(draws, start, i), keep, plan, ids, plans, drawn);
    start = i;
  }
  p._runStart.add(draws.length);
  p._rowStart.add(ids.length);
  var same = had == ids.length;
  for (var i = 0; same && i < ids.length; i++) {
    same = sameIds[i] == ids[i] && identical(samePlans[i], plans[i]);
  }
  p.changed = !same;
}

/// Makes [p]'s rows of the runs of [draws] whose agents the gather visited
/// in this or the last frame or that keep no rows. The other runs register
/// their roles again. From the first run whose rows differ on, every run's
/// rows are made again.
void _keptRuns(
  BuildFrame f,
  PassRows p,
  KeepSlot keep,
  List<MeshDraw> draws,
  int kind,
  DrawPlan? Function(MeshDraw) plan,
) {
  final ids = p.ids, plans = p.plans, drawn = p.drawn;
  final runs = p._runStart, rows = p._rowStart;
  final since = p._build - 1;
  var redo = false;
  for (var r = 0; r + 1 < runs.length; r++) {
    final first = draws[runs[r]];
    final keys = first._agent;
    final had = keys._rowsIn(keep);
    final dirty =
        had == null ||
        keys._gathers[kind]._visitedAt >= since ||
        keys.enlighten.$2;
    if (!redo && !dirty) {
      // The agent's frame as agentRows asks for it reads its Enlighten map,
      // whose first read of a frame declares the frame's maps.
      if (!identical(keys._frameOf, f)) {
        if (keys.enlighten case (final system?, false)) {
          enlightenMap(f, system);
        }
      }
      final registers = had.registers;
      for (var i = 0; i < registers.length; i++) {
        final (k, d) = registers[i];
        k.again(f, d);
      }
      continue;
    }
    final run = _runOf(draws, runs[r], runs[r + 1]);
    if (redo) {
      rows[r] = ids.length;
      agentRows(f, run, keep, plan, ids, plans, drawn);
      continue;
    }
    final sIds = p._ids..clear(), sPlans = p._plans..clear();
    final sDrawn = p._drawn..clear();
    agentRows(f, run, keep, plan, sIds, sPlans, sDrawn);
    final at = rows[r], end = rows[r + 1];
    var same = end - at == sIds.length;
    for (var i = 0; same && i < sIds.length; i++) {
      same =
          ids[at + i] == sIds[i] &&
          identical(plans[at + i], sPlans[i]) &&
          identical(drawn[at + i], sDrawn[i]);
    }
    if (same) continue;
    // The rows from this run on are made again.
    redo = true;
    ids
      ..length = at
      ..addAll(sIds);
    plans
      ..length = at
      ..addAll(sPlans);
    drawn
      ..length = at
      ..addAll(sDrawn);
  }
  if (redo) rows[rows.length - 1] = ids.length;
  p.changed = redo;
}

/// The draws of [draws] from [start] to [end] in scratch.
List<MeshDraw> _runOf(List<MeshDraw> draws, int start, int end) {
  final run = _passRun..clear();
  for (var i = start; i < end; i++) {
    run.add(draws[i]);
  }
  return run;
}

final _passRun = KeptList<MeshDraw>();
