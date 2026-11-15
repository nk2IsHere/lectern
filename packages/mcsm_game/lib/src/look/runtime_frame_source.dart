import 'dart:collection';
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_particles/gameapp.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:vector_math/vector_math.dart' show Matrix4, Quaternion, Vector3;

import '../lua/objects.dart' show symbolOfLua;
import '../sim/frame.dart' show isHosted3d, sceneDrawOrder;
import '../util/math3d.dart';
import 'runtime_particles.dart';

/// The frame source over a [Runtime]: the headless session's (checks) and
/// the player's replica (the realtime player) read alike, so what the
/// player draws is what the checks compare with the oracle.
class RuntimeFrameSource implements FrameSource, UiViews, ParticleSource {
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
  });
  final Runtime runtime;

  /// S1's particle emitters, stepped by the session's host; null: none.
  RuntimeParticles? particleEmitters;
  final _quads = ParticleQuads();

  @override
  List<ParticleBucket> particles(ParticleCamera camera) {
    final p = particleEmitters;
    if (p == null) return const [];
    final out = <ParticleBucket>[];
    final scene = this.scene?.toLowerCase();
    for (final e in p.emitters) {
      if (!p.shown(e)) continue;
      // An episode's emitter draws in its own scene's frame only.
      final own = e.entry.scene?.toLowerCase();
      if (scene != null && own != null && own != scene) continue;
      final q = e.emitter.fill(camera, _quads);
      if (q.count == 0) continue;
      final params = e.emitter.params;
      out.add(
        ParticleBucket(
          texture: e.emitter.sprite?.texture,
          additive: e.emitter.blendMode == 5 || e.emitter.blendMode == 8,
          softDepth: params.softDepthTest,
          streak: params.geometry == ParticleGeometry.streak,
          count: q.count,
          positions: q.positions.sublist(0, q.count * 18),
          uvs: q.uvs.sublist(0, q.count * 12),
          colors: q.colors.sublist(0, q.count * 24),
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
    final (p, q, _) = _placement(v.agent);
    return CameraState(
      agent: v.agent,
      keys: _keys(v.agent),
      position: p,
      rotation: q,
      fovDegrees: v.fovDegrees,
      near: v.near,
      far: v.far,
    );
  }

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
  double? _agentsAt;

  @override
  Iterable<SceneAgent> get agents {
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
  final _keyed = <String, (int, List<String>, bool, bool, String?)>{};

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
    var memo = _keyed[a.name];
    if (memo == null || memo.$1 != version) {
      memo = _keyed[a.name] = (
        version,
        _meshes(keys) ??
            <String>[
              for (final m in (a.json['meshes'] as List?) ?? const [])
                if (m is Map && m['mesh'] is String) _stem(m['mesh'] as String),
            ],
        keys('Runtime: Visible') != false,
        keys('Camera Facing') == true,
        switch (keys('Render Share Skeleton With Agent')) {
          final String s when s.isNotEmpty => s,
          _ => null,
        },
      );
    }
    final (_, meshes, visible, facing, share) = memo;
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

  /// The meshes the agent's render object follows now: `D3D Mesh List` when
  /// it names any, else `D3D Mesh` (Lua swaps them with AgentSetProperty,
  /// whose handles carry their file; a chore's keyframed handle is the file
  /// name itself); null when it has neither key.
  static List<String>? _meshes(KeyValue keys) {
    String? file(Object? v) => switch (v) {
      {'file': final String f} => _stem(f),
      final String f when f.contains('.') => _stem(f),
      _ => null,
    };
    final list = keys('D3D Mesh List');
    if (list is List) {
      final out = [for (final v in list) ?file(v)];
      if (out.isNotEmpty) return out;
    }
    final one = keys('D3D Mesh');
    if (one == null && list == null) return null;
    return [?file(one)];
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

  static String _stem(String file) => file.endsWith('.d3dmesh')
      ? file.substring(0, file.length - '.d3dmesh'.length)
      : file;

  /// Per palette joint the rows of posed · rest⁻¹, both in the agent's root
  /// space (World.jointLocal; the mesh is bound in its skeleton's rest
  /// pose); identity rows for a joint the skeleton lacks.
  Float32List _skin(String agent, String skeleton, List<String> palette) {
    final s = _skinAt(agent);
    final kept = s.skinRows[palette] ??= _KeptRows();
    if (kept.frame == s.frame) return kept.rows;
    return kept.take(
      s.frame,
      _skinInto(agent, skeleton, palette, _rowsScratch(palette.length)),
    );
  }

  /// [_skin]'s rows written into [out] (zeros).
  Float32List _skinInto(
    String agent,
    String skeleton,
    List<String> palette,
    Float32List out,
  ) {
    // An agent's meshes share its joints: each joint's rows are made once a
    // frame (the world holds still while a frame is built), kept by joint
    // index in the agent's table, stamped with the frame they were made in.
    final s = _skinAt(agent);
    final poser = s.poser;
    if (poser == null) {
      for (var k = 0; k < palette.length; k++) {
        out
          ..[k * 12] = 1
          ..[k * 12 + 5] = 1
          ..[k * 12 + 10] = 1;
      }
      return out;
    }
    if (!identical(s.skeleton, poser.skeleton) || s.skeletonName != skeleton) {
      final n = poser.jointCount;
      s
        ..skeleton = poser.skeleton
        ..skeletonName = skeleton
        ..indices.clear()
        ..table = Float32List(n * 12)
        ..stamps = Int32List(n)
        ..rests = List.filled(n, null)
        ..restRead = Uint8List(n);
    }
    // Each palette's joint indices, found once (its names may be Symbols).
    final idx = s.indices[palette] ??= Int32List.fromList([
      for (final j in palette) poser.indexOf(j) ?? -1,
    ]);
    final table = s.table, stamps = s.stamps;
    for (var k = 0; k < idx.length; k++) {
      final i = idx[k];
      if (i < 0) {
        out
          ..[k * 12] = 1
          ..[k * 12 + 5] = 1
          ..[k * 12 + 10] = 1;
        continue;
      }
      if (stamps[i] != s.frame) {
        stamps[i] = s.frame;
        if (s.restRead[i] == 0) {
          s.restRead[i] = 1;
          s.rests[i] = switch (runtime.world.jointLocal(
            agent,
            palette[k],
            pose: const {},
          )) {
            final rest? => Matrix4.inverted(rest),
            null => null,
          };
        }
        final inverse = s.rests[i];
        // posed · rest⁻¹ in place (posed is the world's fresh matrix): the
        // product `*` makes, without its copy and argument dispatch.
        final m = inverse == null
            ? (_jointScratch..setIdentity())
            : (poser.localAt(i, prefixes: s.prefixes, into: _jointScratch)
                ..multiply(inverse));
        final e = m.storage;
        for (var r = 0; r < 3; r++) {
          for (var c = 0; c < 4; c++) {
            table[i * 12 + r * 4 + c] = e[c * 4 + r];
          }
        }
      }
      out.setRange(k * 12, k * 12 + 12, table, i * 12);
    }
    return out;
  }

  /// [agent]'s joint state for the runtime's time: a new frame (the world
  /// moved) takes a fresh poser and drops the chain products.
  _AgentSkin _skinAt(String agent) {
    final s = _skins[agent] ??= _AgentSkin();
    final time = runtime.time;
    if (s.at != time) {
      s
        ..at = time
        ..frame += 1
        ..prefixes.clear()
        ..poser = runtime.world.jointPoser(agent);
    }
    return s;
  }

  /// [palette]'s posed joints in [agent]'s root space, three rows a joint
  /// (identity for a joint the skeleton lacks): [_skin] without the rest
  /// inverse, for meshes bound by their own inverse bind matrices. Each
  /// joint's rows are made once a frame and shared by the agent's meshes,
  /// as [_skin]'s are.
  Float32List _joints(String agent, List<String> palette) {
    final s = _skinAt(agent);
    final kept = s.jointRows[palette] ??= _KeptRows();
    if (kept.frame == s.frame) return kept.rows;
    return kept.take(
      s.frame,
      _jointsInto(agent, palette, _rowsScratch(palette.length)),
    );
  }

  /// [_joints]' rows written into [out] (zeros).
  Float32List _jointsInto(String agent, List<String> palette, Float32List out) {
    final s = _skinAt(agent);
    final poser = s.poser;
    if (poser != null && !identical(s.posedSkeleton, poser.skeleton)) {
      final n = poser.jointCount;
      s
        ..posedSkeleton = poser.skeleton
        ..posedIndices.clear()
        ..posed = Float32List(n * 12)
        ..posedStamps = Int32List(n);
    }
    final idx = poser == null
        ? null
        : s.posedIndices[palette] ??= Int32List.fromList([
            for (final j in palette) poser.indexOf(j) ?? -1,
          ]);
    for (var k = 0; k < palette.length; k++) {
      final i = idx?[k] ?? -1;
      if (i < 0) {
        out
          ..[k * 12] = 1
          ..[k * 12 + 5] = 1
          ..[k * 12 + 10] = 1;
        continue;
      }
      final table = s.posed;
      if (s.posedStamps[i] != s.frame) {
        s.posedStamps[i] = s.frame;
        final e = poser!
            .localAt(i, prefixes: s.prefixes, into: _jointScratch)
            .storage;
        for (var r = 0; r < 3; r++) {
          for (var c = 0; c < 4; c++) {
            table[i * 12 + r * 4 + c] = e[c * 4 + r];
          }
        }
      }
      out.setRange(k * 12, k * 12 + 12, table, i * 12);
    }
    return out;
  }

  /// Each agent's joint tables ([_skin]).
  final _skins = <String, _AgentSkin>{};

  /// A joint's posed matrix while its rows are copied out.
  final _jointScratch = Matrix4.zero();

  /// A palette's rows while they are made, zeroed, by joint count.
  Float32List _rowsScratch(int joints) =>
      (_rowScratch[joints] ??= Float32List(joints * 12))
        ..fillRange(0, joints * 12, 0);
  final _rowScratch = <int, Float32List>{};
}

/// One agent's joints as of the runtime's time [at] ([_skin]): its joint
/// poser (World.jointPoser), its posed chain products by joint index
/// (World.jointLocal's prefixes: an agent's joints share their chains), and
/// per joint of its skeleton the rows of posed · rest⁻¹ (made in [frame]
/// when its stamp is [frame]) and its rest inverse, read once.
final class _AgentSkin {
  double? at;
  int frame = 0;
  JointPoser? poser;
  final prefixes = JointPrefixes();
  Object? skeleton;
  String? skeletonName;
  final indices = HashMap<List<String>, Int32List>.identity();
  Float32List table = Float32List(0);
  Int32List stamps = Int32List(0);
  List<Matrix4?> rests = const [];
  Uint8List restRead = Uint8List(0);

  /// Per joint of its skeleton the posed rows alone ([RuntimeFrameSource
  /// ._joints]), made in [frame] when its stamp is [frame].
  Object? posedSkeleton;
  final posedIndices = HashMap<List<String>, Int32List>.identity();
  Float32List posed = Float32List(0);
  Int32List posedStamps = Int32List(0);

  /// Each palette's rows as last given ([RuntimeFrameSource._skin], and
  /// [RuntimeFrameSource._joints]'s): a frame's meshes and passes ask for
  /// the same palette several times, and a still agent's rows hold from
  /// frame to frame.
  final skinRows = HashMap<List<String>, _KeptRows>.identity();
  final jointRows = HashMap<List<String>, _KeptRows>.identity();
}

/// A palette's rows as last given, and the agent frame they are of: the
/// same list again while they hold bit for bit, else the other of two
/// lists refilled (perf: a list per changed palette a frame). Rows hold
/// until the second change after they were given: a reader keeping them
/// longer copies them (S1's JointInfo; the unbatched skinning).
final class _KeptRows {
  int frame = -1;
  Float32List rows = Float32List(0);
  Float32List _spare = Float32List(0);

  Float32List take(int frame, Float32List made) {
    this.frame = frame;
    var same = rows.length == made.length;
    for (var i = 0; same && i < made.length; i++) {
      final x = rows[i], y = made[i];
      same = x == y && x.isNegative == y.isNegative;
    }
    if (same) return rows;
    final next = _spare.length == made.length
        ? (_spare..setAll(0, made))
        : Float32List.fromList(made);
    _spare = rows;
    return rows = next;
  }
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
