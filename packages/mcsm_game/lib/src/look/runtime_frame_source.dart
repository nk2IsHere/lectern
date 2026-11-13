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
    return _agents = _collect().toList(growable: false);
  }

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

  Iterable<SceneAgent> _collect() sync* {
    for (final a in _liveEntries) {
      final view = runtime.properties(a.name);
      Object? keys(String k) => view[k];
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
                  if (m is Map && m['mesh'] is String)
                    _stem(m['mesh'] as String),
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
      final (posed, skeleton) = _skeletonOf(a, share);
      final text = _isText(a, view.set);
      yield _PlacedLater(
        this,
        facing: facing,
        name: a.name,
        keys: keys,
        visible: visible,
        meshes: meshes,
        keysVersion: version,
        keysSet: view.set,
        bones: skeleton == null
            ? null
            : (palette) => _skin(posed, skeleton, palette),
        joints: skeleton == null ? null : (palette) => _joints(posed, palette),
        text: text ? textOf?.call(a.name) : null,
        textLine: text ? lineOf?.call(a.name) : null,
        texturesOf: texturesOf,
      );
    }
  }

  /// The agent whose pose skins [a]'s meshes, and its skeleton: the agent
  /// `Render Share Skeleton With Agent` names (found by name, as the game
  /// finds agents) when it has a skeleton, else [a] itself. The sharer's
  /// meshes are skinned by the named agent's skeleton instance, bound in
  /// that skeleton's rest pose, at the sharer's own placement (formats/
  /// telltale/scene.md "Render Share Skeleton With Agent"): the crowds'
  /// extras have no chores of their own.
  (String, String?) _skeletonOf(SliceAgent a, String? share) {
    if (share != null && share.toLowerCase() != a.name.toLowerCase()) {
      if (_slice.agent(share) case final s? when s.skeleton != null) {
        return (s.name, s.skeleton);
      }
    }
    return (a.name, a.skeleton);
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
    final out = Float32List(palette.length * 12);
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
            ? Matrix4.identity()
            : (poser.localAt(i, prefixes: s.prefixes)..multiply(inverse));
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
    final out = Float32List(palette.length * 12);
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
        final e = poser!.localAt(i, prefixes: s.prefixes).storage;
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
  final prefixes = <int, Matrix4>{};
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
}

/// A frame source's agent, placed when its frame is first asked for: most
/// agents (cameras, chores, triggers) draw nothing and are never asked, and
/// the world does not move while a frame is built.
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
