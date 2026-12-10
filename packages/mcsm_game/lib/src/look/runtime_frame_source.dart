import 'dart:collection';
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_particles/gameapp.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:vector_math/vector_math.dart' show Matrix4, Quaternion, Vector3;

import '../lua/objects.dart' show symbolOfLua;
import '../sim/frame.dart' show isHosted3d, sceneDrawOrder;
import '../sim/packed_pose.dart' show PackedPose, PoseKeys;
import '../util/math3d.dart';
import 'runtime_particles.dart';
import 'sliced_mesh_stem.dart';

part 'runtime_frame_rows.dart';

/// The frame source over a [Runtime]: the headless session's (checks) and
/// the player's replica (the realtime player) read alike, so what the
/// player draws is what the checks compare with the oracle.
class RuntimeFrameSource
    implements
        FrameSource,
        UiViews,
        ParticleSource,
        EnlightenSource,
        LookSource {
  RuntimeFrameSource(
    this.runtime, {
    required this.cameraView,
    this.scene,
    this.step = 1 / 30,
    this.uiScenes,
    this.textOf,
    this.lineOf,
    this.cursorOf,
    this.texturesOf,
    this.screenQuadsOf,
    this.enlightenOf,
    this.probeShOf,
    this.dustersOf,
  });
  final Runtime runtime;

  @override
  SliceIndex get lookSlice => runtime.slice;

  // alloc-cold: a scene's first look.
  @override
  ValueOf lookValues(String? scene) {
    final slice = runtime.slice;
    return (agent, key) {
      final e = scene == null ? null : slice.agent(agent, scene: scene);
      return runtime.properties(agent, entry: e)[key] ??
          (e == null
              ? slice.agentValue(agent, key)
              : slice.agentValueOf(e, key));
    };
  }

  @override
  int lookVersion(String agent, String? scene) => runtime
      .agentSet(
        agent,
        entry: scene == null ? null : runtime.slice.agent(agent, scene: scene),
      )
      .deepVersion;

  /// The shown scene's Enlighten maps this frame (the session's
  /// EnlightenUpdate.maps headless, the draw answers' in the player).
  List<EnlightenMap> Function()? enlightenOf;

  /// A probe-lit agent's Enlighten probe SH this frame.
  Float32List? Function(String agent)? probeShOf;

  @override
  List<EnlightenMap> get enlightenMaps => enlightenOf?.call() ?? const [];

  @override
  Float32List? probeSH(String agent) => probeShOf?.call(agent);

  /// The shown scene's duster passes due this frame.
  List<EnlightenDusterRequest> Function()? dustersOf;

  @override
  List<EnlightenDusterRequest> get dusterRequests =>
      dustersOf?.call() ?? const [];

  /// S1's particle emitters, stepped by the session's host; null: none.
  RuntimeParticles? particleEmitters;

  @override
  List<ParticleBucket> particles(ParticleCamera camera) {
    final p = particleEmitters;
    if (p == null) return const [];
    final out = <ParticleBucket>[];
    final scene = this.scene?.toLowerCase();
    for (final e in p.emitters) {
      // An episode's emitter draws in its own scene's frame only.
      final own = e.sceneLower;
      if (scene != null && own != null && own != scene) continue;
      if (!p.shown(e)) continue;
      final q = e.emitter.fill(camera, e.quads);
      if (q.count == 0) continue;
      final params = e.emitter.params;
      out.add(
        ParticleBucket(
          texture: e.emitter.sprite?.texture,
          additive: e.emitter.blendMode == 5 || e.emitter.blendMode == 8,
          softDepth: params.softDepthTest,
          streak: params.geometry == ParticleGeometry.streak,
          count: q.count,
          // Views of the emitter's own quads, which hold until its next
          // fill.
          positions: Float32List.sublistView(q.positions, 0, q.count * 18),
          uvs: Float32List.sublistView(q.uvs, 0, q.count * 12),
          colors: Float32List.sublistView(q.colors, 0, q.count * 24),
        ),
      );
    }
    return out;
  }

  /// An agent's texture swaps (null: none touched it).
  TextureSwaps? Function(String agent)? texturesOf;

  /// The UI scenes drawn over the frame this frame, in drawing order: each
  /// one's file and camera (the draw answers' cameras in the player).
  List<(String, CameraView)> Function()? uiScenes;

  /// A Text2 agent's resolved string this frame (null: none sent).
  String? Function(String agent)? textOf;

  /// A Text2 agent's linked line's playback fraction (null: no line).
  double? Function(String agent)? lineOf;

  /// The cursor the frame draws (null: none, or hidden).
  GameCursor? Function()? cursorOf;

  @override
  GameCursor? get cursor => cursorOf?.call();

  /// The screen overlays' quads this frame (ScreenOverlays.quads).
  List<ScreenQuad> Function()? screenQuadsOf;

  @override
  List<ScreenQuad> get screenQuads => screenQuadsOf?.call() ?? const [];

  @override
  List<FrameSource> get uiViews => [
    for (final (file, cam)
        in uiScenes?.call() ?? const <(String, CameraView)>[])
      (_uiSources[file.toLowerCase()] ??= RuntimeFrameSource(
          runtime,
          cameraView: () => null,
          scene: file,
          textOf: textOf,
        ))
        ..cameraView = (() => cam)
        ..step = step
        ..textOf = textOf
        ..lineOf = lineOf
        ..texturesOf = texturesOf
        ..particleEmitters = particleEmitters,
  ];

  /// Each UI scene's source, kept from frame to frame so its agent caches
  /// last (a new one each frame walked every slice agent again).
  final _uiSources = <String, RuntimeFrameSource>{};

  // alloc-cold: once per scene close.
  /// Adds to [out] the meshes of the agents whose names [names] holds
  /// (lower-case), or of every other agent with [others], as their keys
  /// last gave them, here and in the UI scenes' sources.
  void meshesOf(Set<String> names, Set<String> out, {bool others = false}) {
    _keyed.forEach((name, k) {
      if (names.contains(name.toLowerCase()) != others) {
        out.addAll(k.meshes ?? const []);
      }
    });
    for (final ui in _uiSources.values) {
      ui.meshesOf(names, out, others: others);
    }
  }

  // alloc-cold: once per scene close.
  /// Forgets what this source and its UI scenes' sources keep for agents
  /// that left the game ([left]: lower-case names) and for entries no
  /// longer live: a closed scene's agents' frame objects, key memos and
  /// joint tables.
  void forgetAgents(Set<String> left) {
    bool gone(String name) => left.contains(name.toLowerCase());
    final live = _slice.liveAgent;
    _liveAgents.removeWhere(
      (e, _) =>
          gone(e.name) ||
          live != null && !identical(live(e.name.toLowerCase()), e),
    );
    _keyed.removeWhere((name, _) => gone(name));
    _keyFns.removeWhere((name, _) => gone(name));
    _skins.removeWhere((name, _) => gone(name));
    _rows.forgetPalettes();
    _agents = null;
    for (final ui in _uiSources.values) {
      ui.forgetAgents(left);
    }
  }

  /// The shown camera this frame (the draw answers' in the player).
  CameraView? Function() cameraView;

  /// The shown scene's file (`adv_….scene`), whose agents draw; null: the
  /// slice's first scene agent.
  String? scene;

  @override
  double step;

  SliceIndex get _slice => runtime.slice;

  String get _sceneAgent =>
      scene ??
      (_sceneName ??= _slice.allAgents
          .firstWhere((a) => a.name.endsWith('.scene'))
          .name);
  String? _sceneName;

  @override
  KeyValue get sceneKeys => _keys(_sceneAgent);

  @override
  KeyValue? propKeys(String file) {
    final m = _slice.prop(file);
    if (m == null) return null;
    return (k) => m[symbolOf(k)];
  }

  @override
  GamePrefs? get prefs => switch (runtime.props.byStoreKey('prefs.prop')) {
    null => null,
    // alloc: once per prefs set (the session makes one)
    final p => _prefs?.set == p ? _prefs : _prefs = _RuntimePrefs(p),
  };
  _RuntimePrefs? _prefs;

  KeyValue _keys(String agent) {
    final view = runtime.properties(agent);
    return (k) => view[k];
  }

  /// World position and rotation, composed as the session places an agent
  /// (GameAgent.world: the parent's frame, through the bone it hangs from,
  /// then the local placement, in the exe's float operation order), and
  /// the world matrix the draw buffers read (World.worldOf).
  (List<double>, List<double>, Float32List) _placement(
    String agent, {
    bool facing = false,
  }) {
    final (p, q) = _frame(agent, 0);
    if (facing) {
      if (_facingRotation() case final r?) {
        return (
          [p.x, p.y, p.z],
          [r.x, r.y, r.z, r.w],
          Float32List.fromList(
            Matrix4.compose(
              Vector3(p.x, p.y, p.z),
              Quaternion(r.x, r.y, r.z, r.w),
              Vector3(1, 1, 1),
            ).storage,
          ),
        );
      }
    }
    return (
      [p.x, p.y, p.z],
      [q.x, q.y, q.z, q.w],
      Float32List.fromList(runtime.world.worldOf(agent).storage),
    );
  }

  /// [l]'s placement this frame, as [_placement] makes it: last frame's
  /// lists again while their values hold (a still agent's placement
  /// allocates nothing; perf).
  void _place(_LiveAgent l) {
    _frameInto(l.name);
    final px = _fx, py = _fy, pz = _fz;
    var rx = _qx, ry = _qy, rz = _qz, rw = _qw;
    Float32List? world;
    if (l.facing) {
      if (_facingRotation() case final r?) {
        (rx, ry, rz, rw) = (r.x, r.y, r.z, r.w);
        world = Matrix4.compose(
          Vector3(px, py, pz),
          Quaternion(r.x, r.y, r.z, r.w),
          Vector3(1, 1, 1),
        ).storage;
      }
    }
    world ??= runtime.world.worldInto(l.name, _worldScratch).storage;
    final pos = l._position, rot = l._rotation, w = l._world;
    if (pos.length != 3 ||
        !_same(pos[0], px) ||
        !_same(pos[1], py) ||
        !_same(pos[2], pz)) {
      l._position = [px, py, pz];
    }
    if (rot.length != 4 ||
        !_same(rot[0], rx) ||
        !_same(rot[1], ry) ||
        !_same(rot[2], rz) ||
        !_same(rot[3], rw)) {
      l._rotation = [rx, ry, rz, rw];
    }
    var held = w.length == 16;
    for (var i = 0; held && i < 16; i++) {
      held = _same(w[i], world[i]);
    }
    if (!held) l._world = Float32List.fromList(world);
  }

  /// The same double, signs of zero included (NaN never: made again).
  static bool _same(double a, double b) =>
      a == b && a.isNegative == b.isNegative;

  final _worldScratch = Matrix4.zero();

  /// A `Camera Facing` agent's world rotation (type 0, the only one ep201
  /// uses: the hint dots): the shown camera's world rotation times 180°
  /// about Y, its own rotation dropped, so a quad in its local XY faces the
  /// viewer (formats/telltale/visual/materials.md "Camera Facing"); null
  /// without a camera.
  Quat? _facingRotation() {
    final cam = cameraView();
    if (cam == null) return null;
    final (_, cq) = _frame(cam.agent, 0);
    return cq * const Quat(0, 1, 0, 0);
  }

  /// [_frame] of [agent] into [_fx]…[_qw]: an unattached agent's from its
  /// local transform without the objects [_frame] makes (perf: most agents
  /// placed a frame are unattached).
  void _frameInto(String agent) {
    final li = runtime.world.parentOf(agent);
    if (li == null || !li.attached) {
      final j = runtime.world.local(agent);
      final t = j.translation, r = j.rotation;
      _fx = t.x;
      _fy = t.y;
      _fz = t.z;
      _qx = r.x;
      _qy = r.y;
      _qz = r.z;
      _qw = r.w;
      return;
    }
    final f = _acc;
    _frameAt(agent, 0);
    _fx = f.px;
    _fy = f.py;
    _fz = f.pz;
    _qx = f.qx;
    _qy = f.qy;
    _qz = f.qz;
    _qw = f.qw;
  }

  double _fx = 0, _fy = 0, _fz = 0, _qx = 0, _qy = 0, _qz = 0, _qw = 1;

  /// [_frame] of [agent] into [_acc], composed in place (perf: a Vec and a
  /// Quat per step, and a bone's decomposition objects).
  void _frameAt(String agent, int depth) {
    final j = runtime.world.local(agent);
    final t = j.translation, r = j.rotation;
    final li = runtime.world.parentOf(agent);
    final f = _acc;
    if (li == null || !li.attached || depth >= 16) {
      f.set(t.x, t.y, t.z, r.x, r.y, r.z, r.w);
      return;
    }
    _frameAt(li.agent, depth + 1);
    final bone =
        li.node == LocationInfo.rootNode || li.node == symbolOf(li.agent)
        ? null
        : li.node;
    if (bone != null) {
      if (runtime.world.jointLocal(li.agent, bone) case final m?) {
        final bt = _boneT, bq = _boneQ;
        m.decompose(bt, bq, _boneS);
        f.compose(bt.x, bt.y, bt.z, bq.x, bq.y, bq.z, bq.w);
      }
    }
    f.compose(t.x, t.y, t.z, r.x, r.y, r.z, r.w);
  }

  final _acc = FrameAcc();
  final _boneT = Vector3.zero(), _boneS = Vector3.zero();
  final _boneQ = Quaternion.identity();

  (Vec, Quat) _frame(String agent, int depth) {
    final j = runtime.world.local(agent);
    final t = j.translation, r = j.rotation;
    final lp = Vec(t.x, t.y, t.z), lq = Quat(r.x, r.y, r.z, r.w);
    final li = runtime.world.parentOf(agent);
    if (li == null || !li.attached || depth >= 16) return (lp, lq);
    var (pp, pq) = _frame(li.agent, depth + 1);
    final bone =
        li.node == LocationInfo.rootNode || li.node == symbolOf(li.agent)
        ? null
        : li.node;
    if (bone != null) {
      if (runtime.world.jointLocal(li.agent, bone) case final m?) {
        final bt = Vector3.zero(), bs = Vector3.zero();
        final bq = Quaternion.identity();
        m.decompose(bt, bq, bs);
        (pp, pq) = (
          pp + pq.rotate(Vec(bt.x, bt.y, bt.z)),
          pq * Quat(bq.x, bq.y, bq.z, bq.w),
        );
      }
    }
    return (pp + pq.rotate(lp), pq * lq);
  }

  @override
  CameraState? get camera {
    final v = cameraView();
    if (v == null) return null;
    final agent = v.agent;
    // Its placement as _placement gives it (a camera without a parent read
    // straight from its node), the last state again while it holds (perf:
    // a state, its lists, a world matrix and a key closure per ask, many
    // asks per view a frame).
    final li = runtime.world.parentOf(agent);
    final at = _cameraAt;
    if (li == null || !li.attached) {
      final j = runtime.world.local(agent);
      final t = j.translation, r = j.rotation;
      at
        ..[0] = t.x
        ..[1] = t.y
        ..[2] = t.z
        ..[3] = r.x
        ..[4] = r.y
        ..[5] = r.z
        ..[6] = r.w;
    } else {
      final (p, q) = _frame(agent, 0);
      at
        ..[0] = p.x
        ..[1] = p.y
        ..[2] = p.z
        ..[3] = q.x
        ..[4] = q.y
        ..[5] = q.z
        ..[6] = q.w;
    }
    final keys = _agentKeys(agent);
    final had = _camera;
    if (had != null &&
        had.agent == agent &&
        identical(had.keys, keys) &&
        _sameD(had.fovDegrees, v.fovDegrees) &&
        _sameD(had.near, v.near) &&
        _sameD(had.far, v.far) &&
        _sameD(had.position[0], at[0]) &&
        _sameD(had.position[1], at[1]) &&
        _sameD(had.position[2], at[2]) &&
        _sameD(had.rotation[0], at[3]) &&
        _sameD(had.rotation[1], at[4]) &&
        _sameD(had.rotation[2], at[5]) &&
        _sameD(had.rotation[3], at[6])) {
      return had;
    }
    return _camera = CameraState(
      agent: agent,
      keys: keys,
      position: [at[0], at[1], at[2]],
      rotation: [at[3], at[4], at[5], at[6]],
      fovDegrees: v.fovDegrees,
      near: v.near,
      far: v.far,
    );
  }

  CameraState? _camera;
  final _cameraAt = Float64List(7);

  static bool _sameD(double a, double b) =>
      a == b && a.isNegative == b.isNegative;

  /// [_keys] of [agent], one closure while its property view is the same.
  KeyValue _agentKeys(String agent) {
    final view = runtime.properties(agent);
    final had = _keyFns[agent];
    if (had != null && identical(had.$1, view)) return had.$2;
    final fn = _keys(agent);
    _keyFns[agent] = (view, fn);
    return fn;
  }

  final _keyFns = <String, (Object, KeyValue)>{};

  /// Whether [a] belongs to this view's scene: the shown scene's entries
  /// (a single-scene slice's main scene has no tag), or a UI view's own.
  bool _inScene(SliceAgent a) {
    final tag = a.scene?.toLowerCase();
    if (tag == null) return !_uiView;
    return tag == scene?.toLowerCase();
  }

  bool get _uiView => scene?.toLowerCase().startsWith('ui_') ?? false;

  /// The agents as of [_agentsAt] (the runtime's time): a frame's pass
  /// groups walk them several times, and each walk would place every agent
  /// again.
  List<SceneAgent>? _agents;
  double _agentsAt = double.nan;

  @override
  List<SceneAgent> get agents {
    final t = runtime.time;
    if (_agents case final a? when _agentsAt == t) return a;
    _agentsAt = t;
    _stamp++;
    final entries = _liveEntries;
    var list = _agents;
    if (list == null || !_sameAgents(list, entries)) {
      list = [
        for (final a in entries) _liveAgents[a] ??= _LiveAgent(this, a.name),
      ];
    }
    for (var i = 0; i < entries.length; i++) {
      _update(list[i] as _LiveAgent, entries[i]);
    }
    return _agents = list;
  }

  /// The agent whose skeleton skins [a]'s meshes when that is another
  /// agent (`Render Share Skeleton With Agent`, [_update]); null when [a]
  /// draws with its own skeleton or has none. [a] is one of [agents].
  String? skeletonSharedFrom(SceneAgent a) =>
      a is _LiveAgent && a._skeleton != null && a._posed != a.name
      ? a._posed
      : null;

  /// Whether [list] holds [entries]' agents in order (the last frame's list
  /// is this frame's while the scene's entries hold).
  bool _sameAgents(List<SceneAgent> list, List<SliceAgent> entries) {
    if (list.length != entries.length) return false;
    for (var i = 0; i < entries.length; i++) {
      if (!identical(_liveAgents[entries[i]], list[i])) return false;
    }
    return true;
  }

  /// Each scene entry's agent, one object from frame to frame ([_update]
  /// sets what its keys give each frame): a new object per agent and frame
  /// was a large share of a frame's allocation (perf).
  final _liveAgents = Map<SliceAgent, _LiveAgent>.identity();

  /// Moves with each frame [agents] makes: an agent's placement and texture
  /// swaps are read again once per stamp.
  int _stamp = 0;

  /// This view's scene's entries: the slice's entries filtered by scene,
  /// again only when the scene or the entries change (run-time agents are
  /// appended).
  List<SliceAgent> get _sceneEntries {
    final all = _slice.allAgents;
    final n = all.length;
    if (_entries == null || n != _entriesCount || scene != _entriesScene) {
      _entries = [
        for (final a in all)
          if (_inScene(a)) a,
      ];
      _entriesCount = n;
      _entriesScene = scene;
      _live = null;
    }
    return _entries!;
  }

  List<SliceAgent>? _entries;
  int _entriesCount = -1;
  String? _entriesScene;

  /// The scene's live entries: the game's agent for each name; cached while
  /// the slice says its answers hold (SliceIndex.namesCacheable, agentEpoch).
  List<SliceAgent> get _liveEntries {
    final entries = _sceneEntries;
    final live = _slice.liveAgent;
    if (live == null) return entries;
    final cacheable = _slice.namesCacheable;
    if (cacheable && _live != null && _liveEpoch == _slice.agentEpoch) {
      return _live!;
    }
    final out = [
      for (final a in entries)
        if (identical(live(a.name.toLowerCase()), a)) a,
    ];
    if (cacheable) {
      _live = out;
      _liveEpoch = _slice.agentEpoch;
    }
    return out;
  }

  List<SliceAgent>? _live;
  int _liveEpoch = -1;

  /// Per agent: its keys' version and the meshes, visibility, camera
  /// facing and shared skeleton's agent read then.
  final _keyed = <String, _Keyed>{};

  /// [view]'s keys as a frame source gives them; made apart, since a
  /// closure capturing a local gives its function a context every call.
  static KeyValue _keysOf(PropertyView view) =>
      (k) => view[k];

  /// [posed]'s skinning rows and posed joints as an agent gives them (made
  /// apart, as [_keysOf]).
  Float32List? Function(List<String>) _bonesOf(String posed, String sk) =>
      (palette) => _skin(posed, sk, palette);
  Float32List? Function(List<String>) _jointsOf(String posed) =>
      (palette) => _joints(posed, palette);

  static bool _sameStems(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// [l]'s frame values from entry [a]'s keys (what a new agent per frame
  /// was made with).
  void _update(_LiveAgent l, SliceAgent a) {
    final view = runtime.properties(a.name);
    if (!identical(view, l._view)) {
      l
        .._view = view
        .._keys = _keysOf(view);
    }
    final keys = l._keys;
    final version = view.set.deepVersion;
    // The meshes and visibility come from the keys: read again only when
    // they change.
    // Kept per agent and refilled in place (perf: a record per agent each
    // time its keys moved).
    final memo = _keyed[a.name] ??= _Keyed();
    if (!memo.read || memo.version != version) {
      // The mesh keys' values as the same objects: the last list again
      // without reading them into a new one (perf: a chore keying any
      // value moves the version every frame).
      final list = keys('D3D Mesh List'), one = keys('D3D Mesh');
      if (!memo.read ||
          !identical(list, memo.listKey) ||
          !identical(one, memo.oneKey)) {
        final made = meshStems(keys, a, _slice.root);
        // The last list again while it names the same meshes: the builder
        // keeps its boxes, rig shapes and palettes by the list (perf).
        final had = memo.meshes;
        memo.meshes = had != null && _sameStems(had, made) ? had : made;
        memo
          ..listKey = list
          ..oneKey = one;
      }
      memo
        ..read = true
        ..version = version
        ..visible = keys('Runtime: Visible') != false
        ..facing = keys('Camera Facing') == true
        ..share = switch (keys('Render Share Skeleton With Agent')) {
          final String s when s.isNotEmpty => s,
          _ => null,
        };
    }
    final meshes = memo.meshes!, visible = memo.visible;
    final facing = memo.facing, share = memo.share;
    // The agent whose pose skins [a]'s meshes, and its skeleton: the agent
    // `Render Share Skeleton With Agent` names (found by name, as the game
    // finds agents) when it has a skeleton, else [a] itself. The sharer's
    // meshes are skinned by the named agent's skeleton instance, bound in
    // that skeleton's rest pose, at the sharer's own placement (formats/
    // telltale/scene.md "Render Share Skeleton With Agent"): the crowds'
    // extras have no chores of their own.
    var posed = a.name;
    String? skeleton = a.skeleton;
    if (share != null && share.toLowerCase() != a.name.toLowerCase()) {
      if (_slice.agent(share) case final s? when s.skeleton != null) {
        posed = s.name;
        skeleton = s.skeleton;
      }
    }
    if (posed != l._posed || skeleton != l._skeleton) {
      l
        .._posed = posed
        .._skeleton = skeleton
        .._bones = skeleton == null ? null : _bonesOf(posed, skeleton)
        .._joints = skeleton == null ? null : _jointsOf(posed);
    }
    final text = _isText(a, view.set);
    l
      ..facing = facing
      .._visible = visible
      .._meshes = meshes
      .._version = version
      .._set = view.set
      .._text = text ? textOf?.call(a.name) : null
      .._textLine = text ? lineOf?.call(a.name) : null
      .._texturesOf = texturesOf
      .._swapsAt = -1;
  }

  /// The meshes agent [a] draws with [keys]: [_meshes], else its manifest
  /// entry's.
  static List<String> meshStems(KeyValue keys, SliceAgent a, String root) =>
      _meshes(keys, root) ??
      <String>[
        for (final m in (a.json['meshes'] as List?) ?? const [])
          if (m is Map && m['mesh'] is String) _stem(m['mesh'] as String),
      ];

  /// The meshes the agent's render object follows now: its `D3D Mesh`, then
  /// each of its `D3D Mesh List` (Lua swaps them with AgentSetProperty,
  /// whose handles carry their file; a chore's keyframed handle is the file
  /// name itself); null when it has neither key. The armour stand of Tim's
  /// armour sets both (the armour as its mesh, a side piece as its list),
  /// and the exe draws both. [ORACLE2 ep201 Order Hall Treasure Room
  /// Night, the armour station: formats/s2/frame.md "Which batches draw"]
  static List<String>? _meshes(KeyValue keys, String root) {
    final list = keys('D3D Mesh List'), one = keys('D3D Mesh');
    if (one == null && list == null) return null;
    return [
      ?_fileStem(one, root),
      if (list is List)
        for (final v in list) ?_fileStem(v, root),
    ];
  }

  /// Whether [a] is a Text2 agent: its manifest's prop list names
  /// module_text2.prop, or, for an agent the game made at run time (an
  /// AgentCreate or AgentDuplicate: the pause menu's list buttons' labels),
  /// whose entry lists no props, its property set [set] inherits it.
  bool _isText(SliceAgent a, PropSet set) => _texts[a] ??= a.props.isNotEmpty
      ? a.props.any((p) => '$p'.toLowerCase() == 'module_text2.prop')
      : switch (runtime.props.resource('module_text2.prop')) {
          final t? => set.isOrInherits(t),
          null => false,
        };

  /// [_isText] per agent entry (its prop list never changes).
  static final _texts = Expando<bool>('text agents');

  /// The mesh stem of a `D3D Mesh` value [v] in the slice at [root].
  static String? _fileStem(Object? v, String root) => switch (v) {
    {'file': final String f} => slicedMeshStem(root, _stem(f)),
    final String f when f.contains('.') => slicedMeshStem(root, _stem(f)),
    _ => null,
  };

  static String _stem(String file) => file.endsWith('.d3dmesh')
      ? file.substring(0, file.length - '.d3dmesh'.length)
      : file;

  /// Each agent's joint tables ([_skin]).
  final _skins = <String, _AgentSkin>{};

  /// A joint's posed matrix while its rows are copied out.
  final _jointScratch = Matrix4.zero();

  /// The scratch rows and the palette lists of [_skin] and [_joints].
  final _rows = _RowTables();
}

/// A scene entry's agent from frame to frame ([RuntimeFrameSource._update]
/// sets its frame values), placed when its frame is first asked for: most
/// agents (cameras, chores, triggers) draw nothing and are never asked, and
/// the world does not move while a frame is built.
final class _LiveAgent extends SceneAgent {
  _LiveAgent(this._source, String name)
    : super(
        name: name,
        keys: _noKeys,
        position: const [],
        rotation: const [],
        world: _noWorld,
      );
  final RuntimeFrameSource _source;

  /// The view [_keys] reads (made again when the name's view changes).
  PropertyView? _view;
  KeyValue _keys = _noKeys;

  /// Drawn camera facing (`Camera Facing`).
  bool facing = false;
  bool _visible = true;
  List<String> _meshes = const [];
  int? _version;
  Object? _set;

  /// The agent whose pose skins this one and its skeleton, which
  /// [_bones] and [_joints] were made for.
  String? _posed, _skeleton;
  Float32List? Function(List<String> palette)? _bones, _joints;
  String? _text;
  double? _textLine;
  TextureSwaps? Function(String name)? _texturesOf;
  TextureSwaps? _swaps;
  int _swapsAt = -1;
  int _placedAt = -1;
  List<double> _position = const [], _rotation = const [];
  Float32List _world = _noWorld;

  @override
  KeyValue get keys => _keys;
  @override
  bool get visible => _visible;
  @override
  List<String> get meshes => _meshes;
  @override
  int? get keysVersion => _version;
  @override
  Object? get keysSet => _set;
  @override
  Float32List? Function(List<String> palette)? get bones => _bones;
  @override
  Float32List? Function(List<String> palette)? get joints => _joints;
  @override
  String? get text => _text;
  @override
  double? get textLine => _textLine;

  /// The agent's texture swaps, asked for when a draw first reads them in
  /// a frame: most agents of a frame draw nothing, and the lookup is by
  /// name.
  @override
  TextureSwaps? get textures {
    if (_swapsAt != _source._stamp) {
      _swapsAt = _source._stamp;
      _swaps = _texturesOf?.call(name);
    }
    return _swaps;
  }

  void _placed() {
    if (_placedAt == _source._stamp) return;
    _placedAt = _source._stamp;
    _source._place(this);
  }

  @override
  List<double> get position {
    _placed();
    return _position;
  }

  @override
  List<double> get rotation {
    _placed();
    return _rotation;
  }

  @override
  Float32List get world {
    _placed();
    return _world;
  }

  /// This frame's values in an agent of their own, placed when first asked
  /// for, as the source made agents before they were kept.
  @override
  SceneAgent get frozen => _PlacedLater(
    _source,
    facing: facing,
    name: name,
    keys: _keys,
    visible: _visible,
    meshes: _meshes,
    bones: _bones,
    joints: _joints,
    text: _text,
    textLine: _textLine,
    keysVersion: _version,
    keysSet: _set,
    texturesOf: _texturesOf,
  );
}

Object? _noKeys(String key) => null;

/// A frame's agent kept as it was ([_LiveAgent.frozen]), placed when its
/// frame is first asked for.
class _PlacedLater extends SceneAgent {
  _PlacedLater(
    this._source, {
    this.facing = false,
    required super.name,
    required super.keys,
    super.visible,
    super.meshes,
    super.bones,
    super.joints,
    super.text,
    super.textLine,
    super.keysVersion,
    super.keysSet,
    TextureSwaps? Function(String name)? texturesOf,
  }) : _texturesOf = texturesOf,
       super(position: const [], rotation: const [], world: _noWorld);
  final RuntimeFrameSource _source;

  /// The agent's texture swaps, asked for when a draw first reads them:
  /// most agents of a frame draw nothing, and the lookup is by name.
  final TextureSwaps? Function(String name)? _texturesOf;
  @override
  TextureSwaps? get textures => (_swaps ??= (_texturesOf?.call(name),)).$1;
  (TextureSwaps?,)? _swaps;

  /// Drawn camera facing (`Camera Facing`).
  final bool facing;

  late final (List<double>, List<double>, Float32List) _placed = _source
      ._placement(name, facing: facing);

  @override
  List<double> get position => _placed.$1;
  @override
  List<double> get rotation => _placed.$2;
  @override
  Float32List get world => _placed.$3;
}

final _noWorld = Float32List(16);

/// The UI scenes drawn over the 3D frame, in the exe's scene order
/// (sceneDrawOrder: Scene Render Layer, render priority, activation), each
/// with its camera ([cameraOf]; a UI scene without one draws nothing).
List<(String, CameraView)> uiSceneViews(
  SliceIndex slice,
  List<({String name, bool hidden, int renderPriority})> active,
  CameraView? Function(String scene) cameraOf,
) {
  // The slice's scene list kinds them; a slice without kinds names them
  // `ui_…`.
  bool ui(String scene) =>
      scene.toLowerCase().startsWith('ui_') ||
      slice.sceneList.any(
        (s) => s.name.toLowerCase() == scene.toLowerCase() && s.kind == 'ui',
      );
  return [
    for (final i in sceneDrawOrder(slice, active))
      if (ui(active[i].name))
        if (cameraOf(active[i].name) case final c?) (active[i].name, c),
  ];
}

/// S1's scenes drawn over the shown one ([shown]), as the look draws each
/// as its own layer: the active scenes not hidden that are UI scenes with a
/// scene file or other hosted 3D scenes, in the exe's scene order
/// (sceneDrawOrder), each with its camera ([cameraOf]; one without draws
/// nothing) and whether it is a UI scene.
List<(String, CameraView, bool)> layerSceneViews(
  SliceIndex slice,
  List<({String name, bool hidden, int renderPriority})> active,
  String? shown,
  CameraView? Function(String scene) cameraOf,
) {
  bool ui(String scene) => slice.sceneList.any(
    (s) =>
        s.name.toLowerCase() == scene.toLowerCase() &&
        s.kind == 'ui' &&
        s.fscene != null,
  );
  return [
    for (final i in sceneDrawOrder(slice, active))
      if (active[i].name.toLowerCase() != shown?.toLowerCase())
        if (ui(active[i].name) || isHosted3d(slice, active[i].name))
          if (cameraOf(active[i].name) case final c?)
            (active[i].name, c, ui(active[i].name)),
  ];
}

/// The session's prefs set (`prefs.prop` in the property store, which both
/// replicas keep) as GamePrefs.
final class _RuntimePrefs implements GamePrefs {
  _RuntimePrefs(this.set);
  final PropSet set;

  @override
  int get version => set.deepVersion;

  @override
  Object? value(String key, {bool own = false}) {
    final crc = symbolOfLua(key);
    return (own ? set.own(crc) : set.get(crc))?.value;
  }
}
