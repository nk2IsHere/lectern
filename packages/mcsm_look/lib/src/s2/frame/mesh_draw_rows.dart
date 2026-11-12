part of 'mesh_draws.dart';

/// One agent's rows in a pass slot as last made ([s2AgentRows]): the frame
/// they were made under, its draws, their row ids and plans, and one kept
/// draw per distinct set of roles to register again.
final class _AgentRows {
  _AgentRows(
    this.frame,
    this.draws,
    this.ids,
    this.plans,
    this.rowDraws,
    this.registers,
  );
  final _AgentFrame frame;
  final List<S2MeshDraw> draws;

  /// Each row's draw (a draw whose plan is null makes no row).
  final List<S2MeshDraw> rowDraws;
  final List<int> ids;
  final List<S2DrawPlan> plans;
  final List<(_Kept, S2MeshDraw)> registers;
}

/// The rows of [draws] (one agent's, in their order) in pass slot [keep],
/// added to [ids] and [out]: last frame's plans again while the agent's
/// frame is last frame's (the same [_AgentFrame]) and its draws are the
/// same, their roles registered once per distinct set (the own-renderer
/// design, R0c: an agent that holds costs a few comparisons, none of its
/// batches visited); else each draw's [plan], which must be the pass's
/// kept draw in [keep] for the agent's rows to be kept.
void s2AgentRows(
  S2Frame f,
  List<S2MeshDraw> draws,
  String keep,
  S2DrawPlan? Function(S2MeshDraw) plan,
  List<int> ids,
  List<S2DrawPlan> out, [
  List<S2MeshDraw>? rowDraws,
]) {
  final first = draws.first;
  final keys = first._agent;
  final had = keys._rows[keep];
  if (had != null &&
      first.agent.textures == null &&
      identical(had.frame, _agentFrame(f, first)) &&
      _sameDraws(had.draws, draws)) {
    for (final (k, d) in had.registers) {
      k.again(f, d);
    }
    ids.addAll(had.ids);
    out.addAll(had.plans);
    rowDraws?.addAll(had.rowDraws);
    return;
  }
  final rowIds = <int>[], plans = <S2DrawPlan>[], drawn = <S2MeshDraw>[];
  final registers = <(_Kept, S2MeshDraw)>[];
  final sets = <int>{};
  var keepable = first.agent.textures == null;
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
    // What again() registers: the roles and the light blocks' variant (by
    // lightmap), once per set; the skinning is per mesh, so every skinned
    // row registers its own.
    final set = k.roles | (d.lightmap != null ? 1 << 20 : 0);
    if (k.skinned || sets.add(set)) registers.add((k, d));
  }
  keys._rows[keep] = keepable
      ? _AgentRows(
          _agentFrame(f, first),
          List.of(draws),
          rowIds,
          plans,
          drawn,
          registers,
        )
      : null;
  ids.addAll(rowIds);
  out.addAll(plans);
  rowDraws?.addAll(drawn);
}

bool _sameDraws(List<S2MeshDraw> a, List<S2MeshDraw> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (!identical(a[i], b[i])) return false;
  }
  return true;
}
