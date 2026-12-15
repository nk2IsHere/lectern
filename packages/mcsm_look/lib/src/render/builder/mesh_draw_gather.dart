part of 'mesh_draws.dart';

/// [meshDrawsOf]'s draws in [_gathered], valid until the next call. With
/// [st] the gather keeps its runs for the next frame's walk of the changed
/// agents ([_gatherChanges]).
List<MeshDraw> _gather(
  BuildFrame f,
  Iterable<SceneAgent> agents,
  bool shadow, [
  _GatherState? st,
]) {
  // Gathered in a kept list, then copied once at its length: the frame's
  // draws are its own list (consumers keep it), and a list grown from empty
  // made every size up to it (perf).
  final out = _gathered..clear();
  final rigs = _cachesOf(f).rigs;
  if (!identical(rigs._f, f)) rigs.begin(f);
  final every = f.everyAgent;
  // alloc: the slot's first memo
  final memo = f.memory.agentMemo[_meshDrawsSlot] ??= AgentMemo();
  if (st == null) {
    _otherGathers++;
  } else {
    st.begin(f, memo);
  }
  for (final a in agents) {
    final g = _visit(f, a, shadow, memo, rigs, every, st);
    if (g == null) continue;
    out.addAll(g.draws);
    if (g.warnings.isNotEmpty) f.context.warnings.addAll(g.warnings);
    st?.run(a, g);
  }
  return out;
}

/// Agent [a]'s draws as the gather makes them, its kept draws of the kind
/// that [shadow] picks with what they were made from. Returns null for an
/// agent that draws nothing. A gather with [st] marks the draws visited in
/// its build.
_Gathered? _visit(
  BuildFrame f,
  SceneAgent a,
  bool shadow,
  AgentMemo memo,
  _RigFinder rigs,
  bool every,
  _GatherState? st,
) {
  if ((!a.visible && !every) || a.meshes.isEmpty) return null;
  final assets = f.builder.assets;
  final keys = _agentKeysIn(memo, a);
  keys.materialCasts ??= _materialCasts(assets, a, keys);
  final rig = rigs.rigOfKeys(keys);
  final g = keys._gathers[shadow ? 1 : 0].._changed = false;
  if (st != null) g._visitedAt = st.build;
  // The agent's draws as last gathered while its versions, rig and mesh
  // list hold, with none of their inputs read again.
  final place = a.placeVersion, pose = a.poseVersion;
  if (place >= 0 && pose >= 0 && g.heldBy(a, keys, every, rig, place, pose)) {
    return g;
  }
  final byStem = keys._batches[shadow ? 1 : 0];
  // Into scratch: the draws take the agent's kept copy below.
  final viewWorld = viewWorldOf(a, _viewScratch);
  // The union of its meshes' boxes, kept while its mesh list holds.
  final stems = a.meshes;
  final List<double>? union;
  if (keys._unionOf case final had? when _sameStems(had, stems)) {
    union = keys._union;
  } else {
    union = keys._union = assets.unionBox(stems);
    keys._unionOf = List.of(stems);
  }
  // Whether the agent moved (its world or view matrix, bit for bit) since
  // its draws were placed: checked once per agent, not per draw.
  if (!_sameBits(keys._placedWorld, a.world) ||
      !_sameBits(keys._placedView, viewWorld)) {
    keys
      .._placedWorld = _copyOf(keys._placedWorld, a.world)
      .._placedView = _copyOf(keys._placedView, viewWorld)
      .._placed += 1;
  }
  final plain = identical(viewWorld, a.world);
  if (g.holds(a, keys, every, rig, union, plain)) {
    g.versions(place, pose);
    return g;
  }
  g
    ..begin(a, keys, every, rig, union, plain)
    ..versions(place, pose);
  final meshes = a.meshes;
  for (var si = 0; si < meshes.length; si++) {
    final stem = meshes[si];
    if (keys.hidden(stem) && !every) continue;
    final mb = byStem.containsKey(stem)
        ? byStem[stem]
        : byStem[stem] = _meshBatches(assets, a, keys, stem, shadow);
    if (mb == null) continue;
    final lm = mb.lightmap;
    final batches = mb.batches;
    for (var bi = 0; bi < batches.length; bi++) {
      final b = batches[bi];
      if (b.warning case final w?) {
        g.warnings.add(w);
        continue;
      }
      if (a.textures case final swaps?
          when !every && _swapHidden(b.material!.compiled, swaps)) {
        continue;
      }
      final had = mb.draws[b.index];
      final d =
          had ??
          (MeshDraw._(
            a,
            stem,
            mb.mesh,
            b.index,
            b.kind,
            b.material!.compiled,
            b.material!.chain,
            b.material!.look,
            lm,
            lm == null ? null : _atlas(f, lm.page),
            mb.box,
            mb,
          ).._agent = keys);
      mb.draws[b.index] = d;
      d
        ..agent = a
        ..cinRig = rig
        ..viewBox = union ?? mb.box;
      // The spheres again only when the agent moved since the draw was
      // last placed: most agents stand still.
      if (d._placedAt != keys._placed || had == null) {
        placeSphere(d.sphere, mb.spheres[b.index], a.world);
        d
          ..viewSphere = identical(viewWorld, a.world)
              ? d.sphere
              : placeSphere(d._viewSphere, mb.spheres[b.index], viewWorld)
          .._placedAt = keys._placed;
      }
      d.viewWorld = plain ? viewWorld : keys._placedView!;
      g.draws.add(d);
    }
  }
  g.finish();
  return g;
}

/// An agent's draws as the gather last made them and what they were made
/// from. They are the agent's draws again, their fields as they were set,
/// while the agent object, its keys, texture swaps, rig, mesh list and
/// placement are the same objects and counts.
final class _Gathered {
  _Gathered(this._keys);

  /// The keys that keep these draws.
  final _AgentKeys _keys;
  var draws = KeptList<MeshDraw>();
  final warnings = KeptList<String>();

  /// The draws before the last [begin]. [_changed] is set when the draws
  /// that followed differ from them.
  // alloc: with the agent's keys
  var _prev = KeptList<MeshDraw>();
  bool _changed = false;

  /// The build of the drawn view's gather that last visited the agent
  /// ([_GatherState.build]).
  int _visitedAt = -1;

  bool _valid = false, _every = false, _plain = false;
  SceneAgent? _agent;
  Object? _swaps, _rig, _union, _unionOf, _world, _view, _meshes;
  int _swapsVersion = -1, _placed = -1, _refreshes = -1;

  /// The agent's place and pose versions that the draws hold for, or −1.
  int _placeVersion = -1, _poseVersion = -1;

  /// Whether the draws are [a]'s as last gathered by its versions alone. The
  /// agent object, mesh list, rig, texture swaps and refreshes of its keys
  /// are the same, with its world and rows unchanged by [place] and [pose].
  bool heldBy(
    SceneAgent a,
    _AgentKeys keys,
    bool every,
    CinRig? rig,
    int place,
    int pose,
  ) {
    if (!_valid ||
        _placeVersion != place ||
        _poseVersion != pose ||
        !identical(_agent, a) ||
        _every != every ||
        _refreshes != keys._refreshes ||
        !identical(_rig, rig) ||
        !identical(_meshes, a.meshes) ||
        !identical(_unionOf, keys._unionOf)) {
      return false;
    }
    final swaps = a.textures;
    return identical(_swaps, swaps) &&
        (swaps == null || swaps.version == _swapsVersion);
  }

  /// Keeps [place] and [pose] as the versions the draws hold for.
  void versions(int place, int pose) {
    _placeVersion = place;
    _poseVersion = pose;
    _meshes = _agent?.meshes;
  }

  bool holds(
    SceneAgent a,
    _AgentKeys keys,
    bool every,
    CinRig? rig,
    List<double>? union,
    bool plain,
  ) {
    if (!_valid ||
        !identical(_agent, a) ||
        _every != every ||
        _plain != plain ||
        _placed != keys._placed ||
        _refreshes != keys._refreshes ||
        !identical(_rig, rig) ||
        !identical(_union, union) ||
        !identical(_unionOf, keys._unionOf) ||
        !identical(_world, a.world) ||
        !identical(_view, keys._placedView)) {
      return false;
    }
    final swaps = a.textures;
    return identical(_swaps, swaps) &&
        (swaps == null || swaps.version == _swapsVersion);
  }

  void begin(
    SceneAgent a,
    _AgentKeys keys,
    bool every,
    CinRig? rig,
    List<double>? union,
    bool plain,
  ) {
    final prev = _prev;
    _prev = draws;
    draws = prev..clear();
    warnings.clear();
    final swaps = a.textures;
    _valid = true;
    _agent = a;
    _every = every;
    _plain = plain;
    _placed = keys._placed;
    _refreshes = keys._refreshes;
    _rig = rig;
    _union = union;
    _unionOf = keys._unionOf;
    _world = a.world;
    _view = keys._placedView;
    _swaps = swaps;
    _swapsVersion = swaps?.version ?? -1;
  }

  /// Notes whether the draws since [begin] are other draws than before it.
  void finish() {
    final a = draws, b = _prev;
    var same = a.length == b.length;
    for (var i = 0; same && i < a.length; i++) {
      same = identical(a[i], b[i]);
    }
    _changed = !same;
  }
}

final _viewScratch = Float32List(16);

/// [meshDrawsOf]'s draws while gathered.
final _gathered = KeptList<MeshDraw>();

/// The gathers of frames other than a drawn view's so far. Such a gather
/// may change the kept draws of the agents that it shares keys with.
int _otherGathers = 0;

/// [now] copied into [into] (made when null or of another length).
Float32List _copyOf(Float32List? into, Float32List now) =>
    (into != null && into.length == now.length ? into : Float32List(now.length))
      ..setAll(0, now);
