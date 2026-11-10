import 'dart:io';

import 'package:flutter_scene/scene.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_look_scene/mcsm_look_scene.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:mcsm_slice_scene/mcsm_slice_scene.dart';

import '../../binding/particles.dart';
import '../../binding/scene_binding.dart';
import '../../binding/world_text.dart';
import '../launch/args.dart';

/// One 3D scene in the player: its own flutter_scene
/// [Scene], the `.fscene` root, and the look, binding, particles and world
/// text built from that scene's agents. An episode slice has one per 3D
/// scene; a single-scene slice has one for its main scene, built from every
/// agent as before.
class SceneHost {
  SceneHost._(
    this.sceneFile,
    this.scene,
    this.binding, {
    required this.look,
    required this.smaa,
    required bool sliceFxAntiAliasing,
    required bool sliceAfterEffects,
    required this.particles,
    required this.worldText,
    required this.drawn,
    required SliceAgent? Function(String agent) entryOf,
    required void Function(String) log,
  }) : _entryOf = entryOf,
       _log = log,
       _sliceFxAntiAliasing = sliceFxAntiAliasing,
       _sliceAfterEffects = sliceAfterEffects;

  /// S1's SMAA pass on [scene] (null without the Telltale look or when the
  /// slice lacks the lookups).
  final TtSmaa? smaa;

  /// The scene keys as sliced (hosts without a look read these).
  final bool _sliceFxAntiAliasing, _sliceAfterEffects;

  /// Whether this scene takes the frame's anti-aliasing (its render
  /// record's +0x25; see formats/telltale/visual/post.md, "Anti-aliasing"):
  /// a camera and After Effects
  /// Enabled, or the scene key "FX anti-aliasing".
  bool takesAntiAliasing({required bool hasCamera}) {
    final sc = look?.frame.scene;
    return sceneTakesAntiAliasing(
      hasCamera: hasCamera,
      afterEffectsEnabled: sc?.afterEffectsEnabled ?? _sliceAfterEffects,
      fxAntiAliasing: sc?.fxAntiAliasing ?? _sliceFxAntiAliasing,
    );
  }

  FinalAntiAliasing _aa = FinalAntiAliasing.none;
  bool _aaFallbackNoted = false;

  /// This frame's anti-aliasing for [scene]: S1's SMAA pass, FXAA
  /// (flutter_scene's; S1's level-1 FXAA shader is not ported) or none.
  void setAntiAliasing(FinalAntiAliasing mode) {
    if (mode == _aa) return;
    _aa = mode;
    final s = smaa;
    s?.enabled = mode == FinalAntiAliasing.smaa;
    var flutter = switch (mode) {
      FinalAntiAliasing.fxaa => AntiAliasingMode.fxaa,
      _ => AntiAliasingMode.none,
    };
    if (mode == FinalAntiAliasing.smaa && s == null) {
      // A slice from before the lookups: flutter_scene's SMAA (2.8, luma
      // edges) stands in.
      flutter = AntiAliasingMode.smaa;
      if (!_aaFallbackNoted) {
        _aaFallbackNoted = true;
        _log(
          '$sceneFile: no S1 SMAA lookups in the slice; '
          "flutter_scene's SMAA stands in",
        );
      }
    }
    if (scene.antiAliasingMode != flutter) scene.antiAliasingMode = flutter;
  }

  final void Function(String) _log;

  final SliceAgent? Function(String agent) _entryOf;

  /// The runtime-created agents realized so far (by entry), and the pass in
  /// flight.
  final _runtimeAgents = Set<SliceAgent>.identity();
  Future<void>? _realizing;

  /// Realizes every pending runtime agent and every pending "D3D Mesh"
  /// mesh now (capture frames: the shot shows what real time shows a few
  /// frames later). True when any was realized: the caller applies the
  /// binding and the look again, so the new nodes take the game's
  /// visibility and S1's materials (and a realized agent's "D3D Mesh" is
  /// asked for), then settles again.
  Future<bool> settleRuntimeAgents(GameView game, String slice) async {
    final agents = _runtimeAgents.length, meshes = _meshesRealized;
    for (var i = 0; i < 64; i++) {
      await _realizing;
      await _meshing;
      syncRuntimeAgents(game, slice);
      if (_realizing == null && _meshing == null) break;
    }
    return _runtimeAgents.length != agents || _meshesRealized != meshes;
  }

  /// Meshes [_realizeMissingMeshes] added so far.
  int _meshesRealized = 0;

  /// Agents the game created in this host's scene at run time (S1's menus
  /// clone their list buttons from a template scene: `AgentDuplicate`, and
  /// `AgentCreate` their roots and headers): each is realized from its GLBs
  /// as the slice's scene documents realize agents, takes S1's materials,
  /// and is bound like the scene's own; Text2 ones are laid out too. Runs
  /// asynchronously; a frame arriving meanwhile skips it.
  void syncRuntimeAgents(GameView game, String slice) {
    final scene = game.activeScene(sceneFile);
    _tearDownDead(game, scene);
    _realizeMissingMeshes(slice);
    if (_realizing != null) return;
    if (scene == null) return;
    final fresh = [
      for (final i in scene.runtimeAgents)
        if (!_runtimeAgents.contains(game.slice.agentAt(i)))
          ViewAgent(game.slice.agentAt(i), scene.name),
    ];
    if (fresh.isEmpty) return;
    _realizing = () async {
      try {
        // Realized first, added together: a menu's clones appear at once,
        // not one by one as each loads.
        final ready = <(ViewAgent, Node)>[];
        for (final a in fresh) {
          _runtimeAgents.add(a.data);
          final json = a.data.json;
          if (drawn &&
              game.runtime
                      .agentSet(a.name, entry: a.data)
                      .get(symbolOfLua('Text String')) !=
                  null) {
            worldText.addAgent(a.data);
          }
          // A host that draws nothing realizes the agent's node alone.
          final node = await loadRuntimeAgent(
            slice,
            a.name,
            drawn ? json : {...json, 'outputs': const <String, Object?>{}},
          );
          if (node == null) continue;
          final outputs = json['outputs'] as Map? ?? const {};
          await look?.attachAgent(node, [
            if (outputs['rig'] case final String r) '$slice/$r',
            for (final m in (outputs['meshes'] as List? ?? const []))
              '$slice/$m',
          ]);
          ready.add((a, node));
          // A light (a prop inheriting module_light): the look lights its
          // groups with it (ReticleSelection.lua's light_ui_dots).
          if (a.data.kind == 'light') look?.addLight(a.name);
          _log(
            'runtime agent ${a.name} realized in $sceneFile '
            '(${outputs['rig'] ?? outputs['meshes'] ?? 'no meshes'})',
          );
        }
        for (final (a, node) in ready) {
          // Destroyed while the others loaded (a menu closed at once).
          if (!game.isLive(a.data)) {
            look?.detachAgent(node);
            if (a.data.kind == 'light') look?.removeLight(a.name);
            _runtimeAgents.remove(a.data);
            continue;
          }
          binding.root.add(node);
          _realized[a.data] = (a.name, node);
          final json = a.data.json;
          binding.addAgent(
            a.name,
            node,
            meshes: [
              for (final m in (json['meshes'] as List? ?? const []))
                if (m case {'mesh': final String f})
                  f.endsWith('.d3dmesh') ? f.substring(0, f.length - 8) : f,
            ],
          );
        }
        // Their sets take the overrides already made (a cloned button's PC
        // texture).
        if (ready.isNotEmpty) _textureVersion = -1;
      } finally {
        _realizing = null;
      }
    }();
  }

  Future<void>? _meshing;

  /// "D3D Mesh" set to a mesh its agent didn't load (Crafting.lua's item
  /// meshes on the crafting cubes, an AgentCreate agent's prop mesh): the
  /// slice's `meshes/<stem>.glb` realized under the agent's node with S1's
  /// materials, then switched to by the binding. The exe loads it in the
  /// call; here it shows a frame or so later.
  void _realizeMissingMeshes(String slice) {
    if (!drawn) binding.missingMeshes.clear();
    if (_meshing != null || binding.missingMeshes.isEmpty) return;
    final todo = [...binding.missingMeshes];
    binding.missingMeshes.clear();
    _meshing = () async {
      try {
        for (final (agent, stem) in todo) {
          final agentNode = binding.agentNode(agent);
          final path = 'meshes/$stem.glb';
          if (agentNode == null || !File('$slice/$path').existsSync()) {
            _log('D3D Mesh $stem for $agent: not in the slice');
            continue;
          }
          final holder = await loadRuntimeAgent(slice, agent, {
            'kind': 'mesh',
            'meshes': [
              {'mesh': '$stem.d3dmesh'},
            ],
            'outputs': {
              'meshes': [path],
            },
          });
          final mesh = holder?.children.firstOrNull;
          if (mesh == null) continue;
          holder!.remove(mesh);
          await look?.attachUnder(mesh, agent, agentNode, ['$slice/$path']);
          agentNode.add(mesh);
          binding.addMesh(agent, stem, mesh);
          _meshesRealized++;
          _log('D3D Mesh $stem realized under $agent in $sceneFile');
          _textureVersion = -1;
        }
      } finally {
        _meshing = null;
      }
    }();
  }

  /// Realized runtime agents: entry → (name, node).
  final _realized = Map<SliceAgent, (String, Node)>.identity();

  /// Runtime agents the game destroyed (a closed menu's clones, its scene
  /// closed): their nodes leave the scene, the look and the binding, so a
  /// re-opened menu's clones neither join their look objects (drawn unlit,
  /// black) nor have writes land on them, and nothing leaks.
  void _tearDownDead(GameView game, SceneFrame? scene) {
    if (_realized.isEmpty) return;
    final live = <SliceAgent>{
      if (scene != null)
        for (final i in scene.runtimeAgents) game.slice.agentAt(i),
    };
    for (final e in [..._realized.entries]) {
      if (live.contains(e.key)) continue;
      final (name, node) = e.value;
      node.parent?.remove(node);
      look?.detachAgent(node);
      if (e.key.kind == 'light') look?.removeLight(name);
      binding.removeAgent(name, node);
      _realized.remove(e.key);
      _runtimeAgents.remove(e.key);
    }
  }

  /// The game's texture-override version this host last applied.
  int _textureVersion = -1;

  /// The Shader* texture calls' state onto this host's look (Button.lua's
  /// per-platform button textures, Inventory.lua's item icons), when it
  /// changed since this host last applied it.
  void applyTextures(GameView game) {
    final l = look;
    if (l == null || _textureVersion == game.textureOverrideVersion) return;
    _textureVersion = game.textureOverrideVersion;
    TextureOverrides? of(String agent) {
      final e = _entryOf(agent);
      final a = e == null ? game.findAgent(agent) : game.agentOf(e);
      return a == null ? null : game.textureOverridesOf(a);
    }

    l.applyTextures(
      (agent, stem) => of(agent)?.textureFor(stem) ?? stem,
      (agent, stem) => of(agent)?.hidden(stem) ?? false,
    );
  }

  /// The scene's file (`adv_forestStage.scene`).
  final String sceneFile;
  final Scene scene;

  /// The look's render size per window pixel ([Scene.renderScale]).
  double get renderScale => scene.renderScale;
  final SceneBinding binding;
  final LookBinding? look;
  final ParticleBinding particles;
  final WorldTextBinding worldText;

  /// Whether this host draws its scene: false when S2's renderer draws it
  /// from the game's state and its own assets, so the host keeps only the
  /// agents' nodes (the binding, the cameras) and loads no meshes,
  /// textures, look, particles or texts.
  final bool drawn;

  /// Whether the host has been applied once (a host is shown only then:
  /// no frame of a half-mounted scene).
  bool applied = false;

  /// [sceneFile]'s host. [episode]: the slice tags every 3D agent with its
  /// scene, and the host takes that scene's entries; otherwise every agent
  /// and the main `.fscene` ([PlayerArgs.scenePath]). [drawn]: false for
  /// a host whose scene another renderer draws ([SceneHost.drawn]).
  static Future<SceneHost> load(
    GameView game,
    PlayerArgs a,
    String sceneFile, {
    required bool episode,
    required void Function(String) log,
    bool drawn = true,
  }) async {
    final runtime = game.runtime;
    final slice = runtime.slice;
    // GPU pacing re-presents a view's previous image while earlier frames are
    // in flight. A capture renders every shot (a UI scene drawn only at shots
    // would show the first shot's state in every later one). In real time
    // the 3D host and every UI scene share one in-flight count; at 1 the 3D
    // view would repeat its last image on about half the frames.
    // Depth as S1 rasterizes it: the standard mapping (near 0, far 1) of the
    // camera's own clip planes into a 24-bit depth buffer. A float buffer
    // holds [0.5, 1) in steps of 2^-24, the D24 step, so it keeps what the
    // exe keeps and drops what it drops; flutter_scene's defaults (reversed
    // float depth, a fitted near plane) would resolve coplanar block faces
    // that the exe merges, and they would flicker.
    final threeD = slice.sceneList.any(
      (s) => s.kind == '3d' && s.name.toLowerCase() == sceneFile.toLowerCase(),
    );
    final scene = Scene()
      ..maxGpuFramesInFlight = a.capture != null ? 0 : _framesInFlight
      ..reversedDepth = false
      ..fitNearPlane = false
      ..renderScale = threeD ? a.renderScale : 1;
    // Its render targets' name in a memory report (flutter_scene P18).
    scene.surface.debugLabel = sceneFile;
    final stem = sceneFile.toLowerCase().endsWith('.scene')
        ? sceneFile.substring(0, sceneFile.length - 6)
        : sceneFile;
    final path = episode ? '${a.slice}/scenes/$stem.fscene' : a.scenePath;
    final root = await loadSlice(path, nearest: true, log: log, prefabs: drawn);
    if (loadPace() case final p?) await p;
    final lower = sceneFile.toLowerCase();
    final entries = episode
        ? [
            for (final e in slice.allAgents)
              if ((e.scene ?? slice.sceneName ?? '').toLowerCase() == lower) e,
          ]
        : slice.agents.toList();
    // Their manifest entries decoded on a worker (they stay bytes until
    // read), not in this frame.
    await slice.prefetchAgentJson(entries, spawn: true);
    SliceAgent? entryOf(String agent) =>
        episode ? slice.agent(agent, scene: sceneFile) : null;
    // S1 renders without multisampling (a deferred D3D9 frame); its only
    // anti-aliasing is the frame's last post entry, SMAA or FXAA, which the
    // session assigns per frame ([setAntiAliasing]). flutter_scene's default
    // MSAA shades edge pixels at centres outside the triangle, so a
    // flipbook quad's edge read the neighbouring frame's row: rows of dashes
    // along the fire block's quad tops (the "rain"/"grid" at the
    // templeHubNight camp).
    final sceneEntry = entryOf(sceneFile) ?? slice.agent(sceneFile);
    scene.antiAliasingMode = AntiAliasingMode.none;
    bool sliceKey(String key) =>
        (sceneEntry == null ? null : slice.agentValueOf(sceneEntry, key)) ==
        true;
    final fxAntiAliasing = sliceKey('FX anti-aliasing');
    final afterEffects = sliceKey('After Effects Enabled');

    LookBinding? look;
    TtSmaa? smaa;
    if (a.telltaleLook && drawn) {
      // The overlay (chores, driver), then the slice's keys and prop chain.
      // The slice never changes, so its answers (and the key Symbols) are
      // memoized; the overlay is read live every frame. An episode host
      // reads its own scene's entries, live or not (a preload).
      final symbols = <String, int>{};
      final fromSlice = <String, Map<String, Object?>>{};
      // Each (agent, key)'s answer, kept while nothing could have changed it
      // (perf: an agent's look is re-read whenever any of its properties
      // moves, and most of the keys it reads are absent, two walks of the
      // set's chain each): the same set, no parent list changed (the
      // store's structClock) and no write or removal of either form of the
      // key in any set (its keyClock).
      final memo = <String, Map<String, _ValueMemo>>{};
      late final _LookReads reads;
      Object? untracked(
        String agent,
        String key,
        SliceAgent? e,
        PropSet set,
        PropertyStore store,
        int k,
        int sym,
      ) {
        final byAgent = memo[agent] ??= {};
        final m = byAgent[key];
        if (m != null &&
            identical(m.set, set) &&
            m.structClock == store.structClock &&
            m.keyClock == m.kCell.count &&
            m.symClock == m.symCell.count) {
          return m.value;
        }
        final kCell = store.keyClockOf(k), symCell = store.keyClockOf(sym);
        final Object? v;
        // One walk of the set's chain per form of the key (has, then the
        // value, walked it twice).
        if (set.get(k) case final pv?) {
          v = pv.value;
        } else if (set.get(sym) case final pv?) {
          v = pv.value;
        } else {
          final byKey = fromSlice[agent] ??= {};
          v = byKey.containsKey(key)
              ? byKey[key]
              : byKey[key] = e == null
                    ? slice.agentValue(agent, key)
                    : slice.agentValueOf(e, key);
        }
        byAgent[key] = _ValueMemo(
          set,
          store.structClock,
          kCell,
          symCell,
          kCell.count,
          symCell.count,
          v,
        );
        return v;
      }

      Object? valueOf(String agent, String key) {
        final e = entryOf(agent);
        final set = runtime.properties(agent, entry: e).set;
        final store = set.store;
        final k = keyOf(key);
        final sym = symbols[key] ??= keyOf(symbolOf(key));
        final v = untracked(agent, key, e, set, store, k, sym);
        reads.read(agent, set, key, k, sym, v);
        return v;
      }

      reads = _LookReads(
        entryOf,
        (agent, e) => runtime.properties(agent, entry: e).set,
        untracked,
      );

      final sceneName = episode ? sceneFile : null;
      final scenePeek = SceneLook.read(slice, valueOf, scene: sceneName);
      // An agent's look is re-read only when its property sets changed
      // (valueOf reads them, then the slice's static values).
      final frame = LookFrame(
        slice,
        valueOf,
        versionOf: (agent) => propertyVersion(runtime, agent, entryOf(agent)),
        reads: reads,
        probes: scenePeek.probeFile == null
            ? null
            : ProbeSet.load(a.slice, scenePeek.probeFile!),
        sceneName: sceneName,
      );
      // Before mount: flutter_scene picks up no material swap after it.
      final lookSw = Stopwatch()..start();
      look = await LookBinding.attach(
        root,
        frame,
        // Only the first scene record gets the GBuffer/glow/post chain; UI
        // scenes take the simple path.
        scene: a.glow && !sceneFile.toLowerCase().startsWith('ui_')
            ? scene
            : null,
        // FX_PostColor runs with or without the glow (installTtLook adds it).
        postScene: scene,
        glbs: episode ? _glbsOf(entries) : null,
        warn: (m) {
          runtime.log.add(runtime.time, 'warning', {'what': m});
          log(m);
        },
      );
      // S1 blends in display space; the decode runs before tone mapping.
      await installTtLook(scene);
      // S1's SMAA, the last pass of the frame; enabled per frame.
      smaa = await TtSmaa.load(a.slice, warn: log);
      if (smaa != null) {
        scene.addRenderPass(smaa..enabled = false);
        look.frameOnlyPasses.add(smaa);
      }
      if (loadPace() case final p?) await p;
      log(
        'look $sceneFile: ${look.draws} draws in ${look.objects} objects '
        '(${lookSw.elapsedMilliseconds} ms)',
      );
    }
    scene.add(root);
    final binding =
        SceneBinding(
          root,
          agents: {for (final ag in entries) ag.name},
          meshes: {
            for (final ag in entries)
              ag.name: [
                for (final m in (ag.json['meshes'] as List?) ?? const [])
                  if (m case {'mesh': final String f})
                    f.endsWith('.d3dmesh') ? f.substring(0, f.length - 8) : f,
              ],
          },
          log: (m) => runtime.log.add(runtime.time, 'warning', {'what': m}),
          sceneValues: episode
              ? (agent, key) => switch (entryOf(agent)) {
                  final e? => slice.agentValueOf(e, key),
                  null => null,
                }
              : slice.agentValue,
          localOf: runtime.world.local,
          anchorOf: runtime.world.anchor,
          runtimeOnly: slice.isRuntimeAgent,
          agentLive: (a) => game.findAgent(a) != null,
          poses: drawn,
        )..applyRenderScales(
          entries.map((ag) => ag.name),
          episode
              ? (agent, key) => switch (entryOf(agent)) {
                  final e? => slice.agentValueOf(e, key),
                  null => null,
                }
              : slice.agentValue,
        );
    if (loadPace() case final p?) await p;
    final particles = await ParticleBinding.create(
      game,
      scene,
      slice: a.slice,
      look: look,
      log: log,
      agents: !drawn ? const [] : (episode ? entries : null),
    );
    return SceneHost._(
      sceneFile,
      scene,
      binding,
      look: look,
      smaa: smaa,
      sliceFxAntiAliasing: fxAntiAliasing,
      sliceAfterEffects: afterEffects,
      particles: particles,
      worldText: WorldTextBinding(
        game,
        scene,
        a.slice,
        look: look,
        log: log,
        agents: !drawn ? const [] : (episode ? entries : null),
        ui: sceneFile.toLowerCase().startsWith('ui_'),
      ),
      drawn: drawn,
      entryOf: entryOf,
      log: log,
    );
  }

  /// The slice GLBs the scene's agents instance (rigs, meshes and their
  /// alternates).
  static Set<String> _glbsOf(Iterable<SliceAgent> entries) => {
    for (final e in entries)
      if (e.json['outputs'] case final Map o) ...[
        if (o['rig'] case final String r) r,
        for (final m in (o['meshes'] as List?) ?? const []) '$m',
        for (final m in (o['altMeshes'] as List?) ?? const []) '$m',
      ],
  };

  /// Whether [prewarm] ran.
  bool warmed = false;

  /// Builds the render pipelines this scene can draw with before it is
  /// shown (`--prewarm`): the look's warm-up frame (LookBinding.prewarm),
  /// with a quad in each particle and text material added for it (and
  /// removed after, last first, so the scene's items keep their order).
  /// Once per host. [width] × [height]: the render size in pixels, when
  /// known.
  Future<void> prewarm({double width = 0, double height = 0}) async {
    if (warmed) return;
    warmed = true;
    if (!drawn) return;
    final l = look;
    // Their materials join the glow mask's alpha path, as the particles'
    // and texts' own do.
    final blended = l?.glow?.blended;
    final materials = <Material>[];
    void join(Material m) {
      materials.add(m);
      blended?.add(m);
    }

    final kit = [
      ...await particleWarmNodes(onMaterial: join),
      ...await textWarmNodes(onMaterial: join),
    ];
    for (final n in kit) {
      scene.add(n);
    }
    try {
      if (l != null) {
        await l.prewarm(scene, width: width, height: height);
      } else {
        await scene.warmUp([
          RenderView(camera: PerspectiveCamera()),
        ], includeOffscreen: true);
      }
    } finally {
      for (final n in kit.reversed) {
        scene.remove(n);
      }
      blended?.removeAll(materials);
    }
  }

  /// Drops the host: its scene and GPU resources go with it.
  void dispose() {
    scene.removeAll();
  }
}

/// Real-time GPU frames in flight before a view re-presents its last image.
const _framesInFlight = 2;

/// An agent's property version: the latest change in its property sets and
/// their parents (the props X, whose parents hold the transient props E and
/// everything below, as `Runtime.properties` reads them). The look and the
/// binding re-read an agent only when it moved. [entry]: the
/// agent's own (episode).
int propertyVersion(Runtime rt, String agent, [SliceAgent? entry]) =>
    rt.agentSet(agent, entry: entry).deepVersion;

/// What each agent's look read through a host's valueOf since the look was
/// last re-read ([LookReads]): its property set and, per key, the value and
/// both key forms' keyClocks when it was read. A key whose clocks (or the
/// store's structClock) moved since is resolved again and compared with
/// what was read: the look is unchanged while every value it read is the
/// same (an agent's properties move all the time, the keys a look reads
/// rarely; and a key's clock moves with a write of it in any set).
final class _LookReads implements LookReads {
  _LookReads(this._entryOf, this._setOf, this._valueNow);
  final SliceAgent? Function(String agent) _entryOf;
  final PropSet Function(String agent, SliceAgent? entry) _setOf;

  /// The host's valueOf without the record (its memo's lookup).
  final Object? Function(
    String agent,
    String key,
    SliceAgent? entry,
    PropSet set,
    PropertyStore store,
    int k,
    int sym,
  )
  _valueNow;
  final _byAgent = <String, _AgentReads>{};

  @override
  void begin(String agent) => _byAgent[agent] = _AgentReads();

  void read(
    String agent,
    PropSet set,
    String key,
    int k,
    int sym,
    Object? value,
  ) {
    final r = _byAgent[agent];
    if (r == null) return;
    final store = set.store;
    if (r.set == null) {
      r
        ..set = set
        ..structClock = store.structClock;
    } else if (!identical(r.set, set)) {
      r.broken = true;
    }
    // The first read: the look keeps what it read then.
    if (r.reads.containsKey(key)) return;
    final kc = store.keyClockOf(k), sc = store.keyClockOf(sym);
    r.list.add(
      r.reads[key] = _KeyRead(
        key,
        k,
        sym,
        kc,
        sc,
        kc.count,
        sc.count,
        value,
        AgentLook.isTextureTransformKey(key)
            ? _KeyRead.uvKey
            : AgentLook.textureInstanceStem(key) != null
            ? _KeyRead.instanceKey
            : _KeyRead.otherKey,
      ),
    );
  }

  @override
  LookReadsChange changed(String agent) {
    final r = _byAgent[agent];
    final set = r?.set;
    if (r == null || r.broken || set == null) return LookReadsChange.other;
    final e = _entryOf(agent);
    if (!identical(_setOf(agent, e), set)) return LookReadsChange.other;
    final store = set.store;
    final structSame = store.structClock == r.structClock;
    var moved = false;
    _moved.clear();
    _movedInstances.clear();
    for (final kr in r.list) {
      final kc = kr.kCell.count, sc = kr.symCell.count;
      if (structSame && kc == kr.kClock && sc == kr.symClock) continue;
      final now = _valueNow(agent, kr.key, e, set, store, kr.k, kr.sym);
      kr
        ..kClock = kc
        ..symClock = sc;
      if (_same(now, kr.value)) continue;
      // The look reads this texture's UV keys (dropTextureTransforms) or
      // instance keys (dropTextureInstances) again; any other key, the
      // whole look.
      switch (kr.kind) {
        case _KeyRead.uvKey:
          _moved.add(AgentLook.textureTransformStem(kr.key)!);
        case _KeyRead.instanceKey:
          _movedInstances.add(AgentLook.textureInstanceStem(kr.key)!);
        default:
          return LookReadsChange.other;
      }
      moved = true;
      kr.value = now;
    }
    r.structClock = store.structClock;
    return moved ? LookReadsChange.textureKeys : LookReadsChange.none;
  }

  final _moved = <String>{};
  final _movedInstances = <String>{};

  @override
  Iterable<String> get movedStems => _moved;

  @override
  Iterable<String> get movedInstanceStems => _movedInstances;

  /// Whether a property value read now is the one read before: numbers of
  /// the same type comparing equal (−0.0 apart from 0.0), equal strings and
  /// bools, and maps and lists of such.
  static bool _same(Object? a, Object? b) {
    if (identical(a, b)) return true;
    if (a is num && b is num) {
      return a.runtimeType == b.runtimeType && a.compareTo(b) == 0;
    }
    if (a is String && b is String) return a == b;
    if (a is bool && b is bool) return a == b;
    if (a is List && b is List) {
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (!_same(a[i], b[i])) return false;
      }
      return true;
    }
    if (a is Map && b is Map) {
      if (a.length != b.length) return false;
      for (final MapEntry(:key, :value) in a.entries) {
        if (!b.containsKey(key) || !_same(value, b[key])) return false;
      }
      return true;
    }
    return false;
  }
}

final class _AgentReads {
  PropSet? set;
  int structClock = 0;
  bool broken = false;
  final reads = <String, _KeyRead>{};

  /// [reads] in read order (iterated every frame the agent moved).
  final list = <_KeyRead>[];
}

final class _KeyRead {
  _KeyRead(
    this.key,
    this.k,
    this.sym,
    this.kCell,
    this.symCell,
    this.kClock,
    this.symClock,
    this.value,
    this.kind,
  );
  final String key;
  final int k, sym;

  /// Both key forms' write counters (their counts are [kClock], [symClock]
  /// when read).
  final KeyClock kCell, symCell;
  int kClock, symClock;
  Object? value;

  /// What reads it: only texture transforms ([uvKey]), only texture
  /// instances ([instanceKey]), or the look otherwise ([otherKey]).
  final int kind;
  static const otherKey = 0, uvKey = 1, instanceKey = 2;
}

/// One memoized answer of a look's valueOf (SceneHost): valid while the set,
/// the store's structClock and both key forms' keyClocks are as recorded.
final class _ValueMemo {
  _ValueMemo(
    this.set,
    this.structClock,
    this.kCell,
    this.symCell,
    this.keyClock,
    this.symClock,
    this.value,
  );
  final PropSet set;
  final KeyClock kCell, symCell;
  final int structClock, keyClock, symClock;
  final Object? value;
}
