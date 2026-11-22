part of 'mesh_draws.dart';

/// One agent's rows in a pass slot as last made ([agentRows]): the frame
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
/// same, their roles registered once per distinct set (the own-renderer
/// design, R0c: an agent that holds costs a few comparisons, none of its
/// batches visited); else each draw's [plan], which must be the pass's
/// kept draw in [keep] for the agent's rows to be kept.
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
      identical(had.frame, _agentFrame(f, first)) &&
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

/// A pass's rows kept from frame to frame, by pass name: the last set's id
/// and plan lists, bounds and culling values again while they hold the
/// same, and the set itself when all do (perf: a pass's rows copied each
/// frame; the plan writer skips a set whose lists it sent last).
RowSet keptRowSet(
  String pass,
  List<int> ids,
  List<DrawPlan> plans, {
  Float32List? bounds,
  Float32List? params,
}) => (_keptRows[pass] ??= _KeptRowSet()).take(ids, plans, bounds, params);

final _keptRows = <String, _KeptRowSet>{};

final class _KeptRowSet {
  List<int> _ids = const [];
  List<DrawPlan> _plans = const [];
  Float32List? _bounds, _params;
  RowSet? _set;

  RowSet take(
    List<int> ids,
    List<DrawPlan> plans,
    Float32List? bounds,
    Float32List? params,
  ) {
    var same = true;
    if (!_sameRows(ids, plans)) {
      _ids = List.of(ids, growable: false);
      _plans = List.of(plans, growable: false);
      same = false;
    }
    if (!_sameFloats(_bounds, bounds)) {
      _bounds = bounds == null ? null : Float32List.fromList(bounds);
      same = false;
    }
    if (!_sameFloats(_params, params)) {
      _params = params == null ? null : Float32List.fromList(params);
      same = false;
    }
    final set = _set;
    if (same && set != null) return set;
    return _set = RowSet(_ids, _plans, bounds: _bounds, params: _params);
  }

  bool _sameRows(List<int> ids, List<DrawPlan> plans) {
    final n = ids.length;
    if (n != _ids.length || plans.length != _plans.length) return false;
    for (var i = 0; i < n; i++) {
      if (ids[i] != _ids[i] || !identical(plans[i], _plans[i])) return false;
    }
    return true;
  }

  /// The same bits (a sign of zero counts).
  static bool _sameFloats(Float32List? a, Float32List? b) {
    if (a == null || b == null) return a == b;
    final n = a.length;
    if (n != b.length) return false;
    for (var i = 0; i < n; i++) {
      final x = a[i], y = b[i];
      if (x != y || x.isNegative != y.isNegative) return false;
    }
    return true;
  }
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
