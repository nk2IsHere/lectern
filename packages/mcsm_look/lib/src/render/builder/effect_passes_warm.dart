part of 'effect_passes.dart';

/// The back buffer for a window of [aspect] (width over height) around a
/// [width] x [height] 3D view: the view grown along the window's longer
/// side; null for no usable aspect.
(int, int)? backBufferFor(int width, int height, double aspect) {
  if (!(aspect > 0) || !aspect.isFinite) return null;
  if (aspect >= width / height) return ((height * aspect).round(), height);
  return (width, (width / aspect).round());
}

/// The 3D view for a window of [width] x [height] pixels: the widest 16:9
/// that fits it, as Minecraft2.exe's 1280 × 800 window draws a 1280 × 720
/// view (formats/s2/frame.md "How the post passes bind"); null for an
/// empty window. [INF the rule beyond that one window]
(int, int)? viewFor(int width, int height) {
  if (width < 16 || height < 9) return null;
  final w = width * 9 <= height * 16 ? width : (height * 16) ~/ 9;
  return (w, (w * 9) ~/ 16);
}

/// A scene's draws for the runner to make ready (EffectPasses.warmScene),
/// listed agent by agent over one frame of the scene: its agents as they
/// were when it began, its light environment as then.
class SceneWarm {
  SceneWarm._(
    this._builder,
    this._frame,
    this._agents,
    this._surfaces, {
    required bool seen,
    List<KeyValue>? cameras,
  }) : _seen = seen,
       _cameras = cameras;
  final EffectPasses _builder;
  final BuildFrame _frame;
  final List<SceneAgent> _agents;

  /// The look's surfaces in the listed scene.
  final SceneSurfaces _surfaces;

  /// Runs [list] with the look of the listed scene in the builder, whose
  /// frames may show another scene between two steps.
  T _inItsLook<T>(T Function() list) {
    final b = _builder;
    final (surfaces, light, sky) = _surfaces;
    final had = (b.surfaces, b.surfaceLight, b.sky);
    b
      ..surfaces = surfaces
      ..surfaceLight = light
      ..sky = sky;
    try {
      return list();
    } finally {
      b
        ..surfaces = had.$1
        ..surfaceLight = had.$2
        ..sky = had.$3;
    }
  }

  /// Whether listed agents count as seen (EffectPasses.warmScene's [seen]).
  final bool _seen;

  /// The scene's cameras' keys, whose FX_PostColor draws end the listing;
  /// null once listed (or when not asked for).
  List<KeyValue>? _cameras;
  int _next = 0;

  /// The next agent's meshes read so far: an agent's meshes are read one
  /// at a time before its draws are listed, so one with dozens of meshes
  /// does not hold a frame's build up (BeaconTown's terrain).
  int _read = 0;

  /// The next agent's mesh and shadow-batch draws once its meshes are read,
  /// and how many of them are listed. An agent's draws are listed a mesh
  /// draw at a time, so one with hundreds of meshes does not hold the
  /// listing past its budget (the key art's house blocks).
  List<MeshDraw>? _draws;
  List<MeshDraw> _shadows = const [];
  int _drawn = 0;

  /// Whether every agent is listed.
  bool get done => _next >= _agents.length;

  /// The agents listed whole so far, by name.
  final listed = <String>{};

  // alloc-cold: once per listing given back.
  /// The meshes of every agent this listing walks (what its reads may
  /// hold: SliceAssets.forgetMeshes once its scene is given back).
  Set<String> get meshStems => {for (final a in _agents) ...a.meshes};

  /// The next agents' draws: until [budgetMs] has passed (at least one
  /// mesh read or mesh draw listed), or every agent left. The draws come
  /// in the order of one listing at once. Listed agents count as seen, so
  /// no later frame lists them again (EffectPasses.potentialDraws).
  List<DrawPlan> next({double? budgetMs}) => _inItsLook(() => _list(budgetMs));

  List<DrawPlan> _list(double? budgetMs) {
    final out = <DrawPlan>[];
    final sw = Stopwatch()..start();
    final f = _frame;
    bool spent() =>
        budgetMs != null && sw.elapsedMicroseconds >= budgetMs * 1000;
    _readAhead();
    while (!done) {
      final a = _agents[_next];
      var draws = _draws;
      if (draws == null) {
        while (_read < a.meshes.length) {
          try {
            _builder.assets.read(a.meshes[_read++]);
          } on Object {
            // Left to the listing, which names the problem.
          }
          if (spent()) return out;
        }
        try {
          draws = _draws = meshDrawsOf(f, [a], false);
          _shadows = meshDrawsOf(f, [a], true);
          _drawn = 0;
          if (_seen && (draws.isNotEmpty || _shadows.isNotEmpty)) {
            _builder._seen.add(a.name);
          }
        } on Object catch (e) {
          _notWarmed(a, e);
          if (spent()) break;
          continue;
        }
      }
      final all = draws.length + _shadows.length;
      try {
        while (_drawn < all) {
          final k = _drawn++;
          if (k < draws.length) {
            addPotentialDraws(f, draws[k], out);
          } else {
            addPotentialDraws(f, _shadows[k - draws.length], out, shadow: true);
          }
          if (_drawn < all && spent()) return out;
        }
      } on Object catch (e) {
        _notWarmed(a, e);
        if (spent()) break;
        continue;
      }
      _endAgent(a);
      if (spent()) break;
    }
    if (done && _cameras != null) _addPostColor(out);
    return out;
  }

  void _endAgent(SceneAgent a) {
    _next++;
    _read = 0;
    _draws = null;
    _shadows = const [];
    listed.add(a.name);
  }

  /// An agent gone since the warm-up began, or one the slice can't feed:
  /// its first frame makes it ready instead.
  void _notWarmed(SceneAgent a, Object e) {
    _frame.context.warnings.add('${a.name}: not warmed: $e');
    _endAgent(a);
  }

  /// How many meshes past the next one to read are read ahead on workers.
  static const _aheadMeshes = 96;

  // alloc-cold: once per listing step.
  /// The next [_aheadMeshes] meshes this listing reads, read ahead on
  /// worker isolates (SliceAssets.readAhead): the listing then finds their
  /// heads read.
  void _readAhead() {
    final stems = <String>[];
    for (var i = _next, from = _read; i < _agents.length; i++, from = 0) {
      final meshes = _agents[i].meshes;
      for (var k = from; k < meshes.length; k++) {
        stems.add(meshes[k]);
        if (stems.length >= _aheadMeshes) {
          _builder.assets.readAhead(stems);
          return;
        }
      }
    }
    _builder.assets.readAhead(stems);
  }

  // alloc-cold: once per scene listing.
  /// The compute shaders the scene's frames pick by its keys
  /// (sceneComputes), once every agent is listed and only then: the
  /// runner makes them ready before the scene's first frame dispatches
  /// them.
  List<String> takeComputes() {
    if (!done || _computesTaken) return const [];
    _computesTaken = true;
    return _inItsLook(_computes);
  }

  // alloc-cold: once per scene listing.
  List<String> _computes() {
    try {
      return [
        ...sceneComputes(_frame),
        for (final p in lookListing(_frame))
          if (p is DispatchPlan) p.shader,
      ];
    } on Object catch (e) {
      _frame.context.warnings.add('compute programs not warmed: $e');
      return const [];
    }
  }

  bool _computesTaken = false;

  // alloc-cold: once per scene listing.
  /// The scene's FX_PostColor draws, at the listing's end.
  void _addPostColor(List<DrawPlan> out) {
    final cameras = _cameras!;
    _cameras = null;
    try {
      out.addAll(postColorDraws(_frame, cameras));
      for (final p in lookListing(_frame)) {
        if (p is RenderPassPlan) out.addAll(p.draws);
      }
    } on Object catch (e) {
      _frame.context.warnings.add('FX_PostColor not warmed: $e');
    }
  }
}

/// The hidden agents' first-frame reads, made at a scene's hold.
extension HiddenReads on EffectPasses {
  // alloc-cold: once per scene switch.
  /// Reads the vertices of the skinned meshes of [source]'s hidden agents,
  /// which the skinning of their first visible frame reads. The recap's
  /// crowd shot shows 26 Beacon Town people at once. Returns the meshes
  /// read and their bytes.
  (int, int) readHidden(FrameSource source) {
    var meshes = 0, bytes = 0;
    for (final a in source.agents) {
      if (a.visible) continue;
      for (final stem in a.meshes) {
        // A customised character's other outfits stay hidden.
        if (a.keys(meshVisibleKey(stem)) == false) continue;
        try {
          final s = assets.streams(stem);
          if (s == null || !s.skinned) continue;
          bytes += s.vertexBuffer(0).$2.lengthInBytes;
          meshes++;
        } on Object {
          // Left to the agent's first frame, which names the problem.
        }
      }
    }
    return (meshes, bytes);
  }
}
