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
    memo.unkeptGathers++;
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
  // The agent's draws as last gathered while its versions, rig and mesh
  // list hold, with none of their inputs read again.
  final place = a.placeVersion, pose = a.poseVersion;
  if (place >= 0 && pose >= 0 && g.heldBy(a, keys, every, rig, place, pose)) {
    return g;
  }
  if (st != null) g._visitedAt = st.build;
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
  final placer = _placer..begin(a.world, plain ? null : viewWorld);
  // An agent that only moved keeps its draws. Their spheres are placed
  // again.
  if (g.sameDraws(a, keys, every, rig, union, plain)) {
    g
      ..placeAgain(a, keys, placer, plain ? viewWorld : keys._placedView!)
      ..versions(place, pose);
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
        placer.place(d, mb.spheres[b.index], keys._placed);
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

  /// The build of the drawn view's gather that last found the agent's
  /// versions, keys, rig or mesh list changed ([_GatherState.build]), and
  /// the build that last reported its warnings.
  int _visitedAt = -1, _warnedAt = -1;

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

  /// Returns true when the draws are [a]'s as last gathered, whatever its
  /// place. It compares what [holds] compares but the agent's world, its view
  /// world and its count of moves.
  bool sameDraws(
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
        _refreshes != keys._refreshes ||
        !identical(_rig, rig) ||
        !identical(_union, union) ||
        !identical(_unionOf, keys._unionOf)) {
      return false;
    }
    final swaps = a.textures;
    return identical(_swaps, swaps) &&
        (swaps == null || swaps.version == _swapsVersion);
  }

  /// Places the spheres of the draws again at [a]'s world through [placer]
  /// and gives them [view] as their view world.
  void placeAgain(
    SceneAgent a,
    _AgentKeys keys,
    _SpherePlacer placer,
    Float32List view,
  ) {
    final placed = keys._placed;
    for (var i = 0; i < draws.length; i++) {
      final d = draws[i];
      if (d._placedAt != placed) {
        placer.place(d, d._batches.spheres[d.batchIndex], placed);
      }
      d.viewWorld = view;
    }
    _placed = placed;
    _world = a.world;
    _view = keys._placedView;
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

/// Places the spheres of one agent's draws as [placeSphere] does, with the
/// world's floats and its largest axis found once for the agent.
final class _SpherePlacer {
  // alloc: once
  final _w = Float32List(16), _v = Float32List(16);
  double _scale = 0, _viewScale = 0;
  bool _plain = true;

  /// Starts the placing at [world]. [view] is the matrix of the draws' view
  /// spheres, null when the view spheres are the world spheres.
  void begin(Float32List world, Float32List? view) {
    _scale = _scaleOf(_w..setRange(0, 16, world));
    _plain = view == null;
    if (view != null) _viewScale = _scaleOf(_v..setRange(0, 16, view));
  }

  /// Places [d]'s spheres of its batch's sphere [s] and marks them placed at
  /// the agent's move [placed].
  void place(MeshDraw d, BoundingSphere s, int placed) {
    _put(d.sphere, s, _w, _scale);
    d
      ..viewSphere = _plain ? d.sphere : _put(d._viewSphere, s, _v, _viewScale)
      .._placedAt = placed;
  }

  static double _scaleOf(Float32List w) =>
      math.max(_axis(w, 0), math.max(_axis(w, 1), _axis(w, 2)));

  static WorldSphere _put(
    WorldSphere out,
    BoundingSphere s,
    Float32List w,
    double scale,
  ) => out
    ..x = s.x * w[0] + s.y * w[4] + s.z * w[8] + w[12]
    ..y = s.x * w[1] + s.y * w[5] + s.z * w[9] + w[13]
    ..z = s.x * w[2] + s.y * w[6] + s.z * w[10] + w[14]
    ..r = s.r * scale;
}

// alloc: once
final _placer = _SpherePlacer();

/// [meshDrawsOf]'s draws while gathered.
final _gathered = KeptList<MeshDraw>();

/// [now] copied into [into] (made when null or of another length).
Float32List _copyOf(Float32List? into, Float32List now) =>
    (into != null && into.length == now.length ? into : Float32List(now.length))
      ..setAll(0, now);
