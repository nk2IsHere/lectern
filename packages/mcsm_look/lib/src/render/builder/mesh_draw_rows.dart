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
  String keep,
  DrawPlan? Function(MeshDraw) plan,
  List<int> ids,
  List<DrawPlan> out, [
  List<MeshDraw>? rowDraws,
]) {
  final first = draws.first;
  final keys = first._agent;
  final had = keys._rows[keep];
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
    final k = d._batches.kept[keep]?[d.batchIndex];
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
  keys._rows[keep] = keepable
      ? _AgentRows(
          _agentFrame(f, first),
          List.of(draws),
          rowIds,
          plans,
          drawn,
          registers,
          placeFree,
        )
      : null;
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
