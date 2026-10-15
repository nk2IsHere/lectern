import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui show Image, instantiateImageCodec;
import 'dart:ui' show Canvas, Rect, Size;

import 'package:flutter/widgets.dart' show WidgetsBinding;

import 'package:flutter_scene/scene.dart';
import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_audio_out/mcsm_audio_out.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look_scene/mcsm_look_scene.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:mcsm_slice_scene/mcsm_slice_scene.dart';
import 'package:vector_math/vector_math.dart' show Vector3;

import '../binding/camera.dart';
import '../binding/overlay_view.dart';
import '../binding/particles.dart';
import '../binding/world_text.dart';
import '../binding/scene_binding.dart';
import 'args.dart';
import 'debug/fast_forward.dart';
import 'debug/saves.dart';
import 'scene_host.dart';
import 'scene_hosts.dart';

/// A loaded slice, the game session running S1's Lua on it, and the binding
/// between them. Both modes step it.
class Session {
  Session._(this.game, this._args, this._blank, this._log)
    : runtime = game.runtime;
  final PlayerArgs _args;
  final void Function(String) _log;

  /// Drawn while no 3D scene is shown (nothing: there is no camera).
  final Scene _blank;

  /// Whether the slice is an episode's (a host per 3D scene).
  bool get episode => game.slice.isEpisode;

  /// The 3D scenes' hosts (episode M0 R4): the current one is rendered.
  late final hosts = SceneHosts<SceneHost>(
    load: _loadHost,
    dispose: (h) => h.dispose(),
  );

  Future<SceneHost> _loadHost(String sceneFile) async {
    final h = await SceneHost.load(
      game,
      _args,
      sceneFile,
      episode: episode,
      log: _log,
    );
    h.look?.onLap = (name, ms) => onTiming?.call(name, ms);
    h.look?.shadows?.onLap = (name, ms) => onTiming?.call(name, ms);
    if (_screen case (final w, final hh)) h.look?.setScreen(w, hh);
    return h;
  }

  /// Whether [sceneFile] is a 3D scene the player hosts.
  bool _is3d(String sceneFile) {
    final lower = sceneFile.toLowerCase();
    if (!episode) return lower == game.slice.sceneName?.toLowerCase();
    return game.slice.sceneList.any(
      (s) => s.kind == '3d' && s.name.toLowerCase() == lower,
    );
  }

  /// The 3D scene to show: the first active one (a single-scene slice
  /// always shows its main scene).
  String? _target() {
    if (!episode) return game.slice.sceneName;
    for (final s in game.scenes.active) {
      if (_is3d(s.name)) return s.name;
    }
    return null;
  }

  /// After a game tick: preloads the scenes the game asked for, shows the
  /// current one (loading it now when no preload covered it: the game's
  /// own black-out hides the wait), and drops the hosts of closed scenes.
  Future<void> syncHosts() async {
    for (final r in game.preloadRequests) {
      if (_is3d(r)) hosts.preload(r);
    }
    game.preloadRequests.clear();
    final target = _target();
    final shown = hosts.current;
    final h = await hosts.show(target);
    if (episode && h != null && !identical(h, shown)) {
      runtime.log.add(runtime.time, 'host', {'scene': h.sceneFile});
    }
    hosts.retain({
      for (final s in game.scenes.active)
        if (_is3d(s.name)) s.name,
    });
    if (uiAssets) await _syncUi();
  }

  /// Whether the UI scenes draw from their own assets (REPORT-ui-from-assets
  /// P1): `--ui=assets`, by default when the slice has UI .fscene files.
  late final bool uiAssets =
      _args.ui != 'overlay' &&
      game.slice.sceneList.any((s) => s.kind == 'ui' && s.fscene != null);

  /// The UI scenes' hosts (one per active UI scene with a .fscene), by
  /// lower-cased scene file; each draws over the 3D frame in the exe's
  /// scene order (layer, render priority, activation).
  final _ui = <String, SceneHost>{};
  final _uiLoading = <String, Future<SceneHost>>{};

  Future<void> _syncUi() async {
    final want = <String, String>{};
    for (final sc in game.scenes.active) {
      final info = game.slice.sceneList
          .where((x) => x.name.toLowerCase() == sc.name.toLowerCase())
          .firstOrNull;
      if (info == null || info.kind != 'ui' || info.fscene == null) continue;
      want[sc.name.toLowerCase()] = sc.name;
    }
    for (final MapEntry(:key, value: name) in want.entries) {
      if (_ui.containsKey(key)) continue;
      _ui[key] = await (_uiLoading[key] ??= _loadHost(name));
      _uiLoading.remove(key);
    }
    // UI hosts stay loaded: UI scenes come and go every struggle or popup
    // and are small; only active ones draw.
  }

  final _uiNoted = <String>{};
  void _uiNote(String m) {
    if (_uiNoted.add(m)) _log('ui: $m');
  }

  /// Realizes every pending runtime-created agent of the shown hosts
  /// (capture frames).
  Future<bool> settleRuntimeAgents() async {
    var any = false;
    for (final h in [?hosts.current, ..._ui.values]) {
      if (await h.settleRuntimeAgents(game, _args.slice)) any = true;
    }
    return any;
  }

  /// Diagnostics (`MCSM_UI_DUMP=<file>`): each UI host's mesh nodes with
  /// their effective visibility and world position, appended per call.
  void dumpUi(String tag) {
    final path = Platform.environment['MCSM_UI_DUMP'];
    if (path == null) return;
    final b = StringBuffer('== $tag\n');
    for (final MapEntry(:key, value: h) in _ui.entries) {
      final active = game.scenes.active.any(
        (s) => s.name.toLowerCase() == key && !s.hidden,
      );
      b.writeln('-- $key active=$active');
      void walk(Node n, bool vis, String path) {
        final v = vis && n.visible;
        if (n.mesh != null) {
          final t = n.globalTransform.getTranslation();
          final sc = n.globalTransform.getMaxScaleOnAxis();
          b.writeln(
            '  ${v ? 'V' : '-'} $path/${n.name} '
            '(${t.x.toStringAsFixed(2)}, ${t.y.toStringAsFixed(2)}, '
            '${t.z.toStringAsFixed(2)}) s=${sc.toStringAsFixed(2)}',
          );
        }
        for (final c in n.children) {
          walk(c, v, n.name);
        }
      }

      walk(h.binding.root, true, '');
      for (final MapEntry(key: n, value: t) in h.worldText.debugTexts.entries) {
        if (t != null && t.isNotEmpty) b.writeln('  built $n: $t');
      }
      for (final c in h.scene.root.children) {
        if (!c.name.startsWith('text:')) continue;
        b.writeln(
          '  text ${c.name} visible=${c.visible} parts=${[for (final m in c.children) '${m.name}:${m.visible}:${m.renderOrder}']}',
        );
      }
    }
    File(path).writeAsStringSync(b.toString(), mode: FileMode.append);
  }

  /// Capture frames: every text pass finished for this frame's state.
  Future<void> settleTexts() async {
    await worldText?.settle();
    for (final h in _ui.values) {
      await h.worldText.settle();
    }
  }

  /// This frame's UI draws, in scene order (set by [apply]).
  var _uiDraws = <(Scene, Camera)>[];

  /// The current host's scene (rendered), else an empty one.
  Scene get scene => hosts.current?.scene ?? _blank;

  /// The current host's binding.
  SceneBinding? get binding => hosts.current?.binding;

  /// The game's own Lua: S1's scripts on the slice (GameSession.boot).
  final GameSession game;

  /// `--input`'s script, fed before each game tick.
  InputScriptRunner? script;

  /// The run's os.time seed; the route a fast-forward replays; the run's
  /// own recording (real time).
  int seed = 0;
  InputReplay? route;
  InputRecorder? recorder;

  /// Answers struggles and QTEs (fast-forward always; real time when the
  /// panel's toggle is on).
  late final autopilot = Autopilot(game);
  bool autopilotLive = false;

  /// Host step timings (ms) for the frame graph: bridge, particles,
  /// binding, look.
  void Function(String section, double ms)? onTiming;

  /// Fast-forwards the game's logic to [target] along [route] or the
  /// script (debug tools spec R6); the audio bridge and particles resume
  /// from the state it reaches.
  Future<FastForwardResult> fastForward(
    FastForwardTarget target, {
    void Function(double time)? onProgress,
  }) {
    // A script passes the input gate as in a scripted run (a recording sets
    // the gate itself, frame by frame).
    if (route == null && script != null) game.focused = true;
    return fastForwardGame(
      game,
      target,
      route: route,
      script: script,
      autopilot: autopilot,
      onProgress: onProgress,
    );
  }

  /// The audio: a bridge from the runtime into lockstep rendering (capture,
  /// `audio.wav`) or the real-time output, whose clock then paces the runtime.
  AudioBridge? bridge;
  LockstepAudio? lockstep;
  AudioOutput? output;

  /// S1's look (null with `--look=pbr`): the current host's.
  LookBinding? get look => hosts.current?.look;

  /// The particle emitters (the current host's).
  ParticleBinding? get particles => hosts.current?.particles;

  /// World-space Text2 agents (the signpost; the current host's).
  WorldTextBinding? get worldText => hosts.current?.worldText;

  /// After the scene's tick, before its render: the look's view culling,
  /// shadow maps and occlusion buffer (LookBinding.beforeRender; casters out
  /// of [camera]'s view over [viewport] are skipped).
  void beforeRender({Camera? camera, Size? viewport}) {
    if (!drawScene) return;
    look?.beforeRender(
      scene,
      viewProjection: camera == null || viewport == null
          ? null
          : camera.getViewTransform(viewport),
    );
  }

  /// The render size (the shadow receivers read sRandomLookup per pixel).
  void setScreen(double width, double height) {
    if (_screen == (width, height)) return;
    _screen = (width, height);
    for (final h in hosts.all) {
      h.look?.setScreen(width, height);
    }
  }

  (double, double)? _screen;

  /// Whether the last applied frame is presented: the light composer's
  /// RenderDelay holds frames unrendered after a camera switch (the exe
  /// draws nothing, so the previous frame stays on screen).
  bool presenting = true;

  /// Whether the current 3D host is drawn this frame (its scene isn't
  /// hidden); the UI scenes draw either way.
  bool drawScene = true;

  /// The scene to render: the current host's, or an empty one while its
  /// scene is hidden.
  Scene get shownScene => drawScene ? scene : _blank;
  double _dt = 1 / 60;

  /// [route] (a recording) or [script] (an input script file) replace
  /// `--route`/`--input` (a restart along a chosen route); [noRoute]: none.
  /// [start] replaces `--start` (the panel's Continue: `kind`, `save`).
  static Future<Session> open(
    PlayerArgs a, {
    required Log log,
    InputReplay? route,
    String? script,
    bool noRoute = false,
    Map<String, Object?>? start,
  }) async {
    await Scene.initializeStaticResources();
    await Scene.preload();
    // Distinct dev-log lines once each (a free-walk ScriptError repeats
    // every frame).
    final seen = <String>{};
    // The route: a recording (.jsonl) replays frame by frame; an input
    // script (.json) runs as --input does.
    var replay = route;
    // A chosen route replaces the command line's.
    final chosen = route != null || script != null || noRoute;
    var scriptPath = chosen ? script : a.input;
    if (!chosen && a.route != null) {
      if (a.route!.endsWith('.jsonl')) {
        replay = InputReplay.file(a.route!);
      } else {
        scriptPath = a.route;
      }
    }
    // os.time: fixed in capture runs; in real time the run's seed (a route's,
    // --seed, else the start epoch) plus the game clock, so a recording
    // replays the same random numbers (debug tools spec R4).
    final seed = a.capture != null
        ? a.seed
        : (replay?.seed ??
              (a.seedGiven
                  ? a.seed
                  : DateTime.now().millisecondsSinceEpoch ~/ 1000));
    // How the run starts (save/load spec R3). A replayed route's start
    // reopens its store snapshot read-only; a live start plays on the user
    // store (--saves) and records a snapshot of it for its replays; a route
    // from before starts were recorded keeps the store in memory.
    var runStart = start ?? replay?.start;
    final replayed = runStart?['store'] != null;
    final UserStore? store;
    if (replayed) {
      store = UserStore(runStart!['store']! as String, writable: false);
    } else if (replay != null && start == null) {
      store = null;
    } else {
      final live = a.saves;
      store = live == null ? null : UserStore(live);
      runStart = {
        // The chosen start's fields (a save, a debug button's script and
        // command), recorded for replays.
        ...?runStart,
        'kind': ?runStart?['kind'] ?? a.start,
        if (live != null)
          'store': snapshotStore(
            live,
            root: '${Directory(live).absolute.parent.path}/snapshots',
          ),
      };
    }
    late final GameSession game;
    game = GameSession(
      a.slice,
      store: store,
      log: (m) {
        if (seen.add(m)) log('dev: $m');
      },
      time: a.capture == null ? () => seed + game.clock.floor() : () => a.seed,
      dt: 1 / 60,
      // Real time preloads on worker isolates (perf spec R4); captures keep
      // the synchronous loads.
      preload: a.capture == null,
    );
    // Boot after the assignment: RandomSeed reads os.time (the closure
    // above) during boot. An episode slice starts a new game (the
    // prologue, episode M0 R8) unless --start says otherwise.
    final kind =
        runStart?['kind'] as String? ??
        (game.slice.isEpisode ? 'episode' : 'treehouse');
    runStart = {...?runStart, 'kind': kind};
    bootRun(game, runStart);
    // Capture runs have no window focus to wait for.
    if (a.capture != null) game.focused = true;
    final runtime = game.runtime;
    final s = Session._(game, a, Scene(), log);
    // A single-scene slice's host is built now, before the first tick, as
    // the scene always was; an episode's hosts follow the game's scenes.
    if (!s.episode) await s.syncHosts();
    s.debugCamera = switch (a.camera) {
      null => null,
      final c => PerspectiveCamera(
        // The Telltale frame mirrored into flutter_scene's (z → −z).
        position: Vector3(c.eye[0], c.eye[1], -c.eye[2]),
        target: Vector3(c.target[0], c.target[1], -c.target[2]),
        up: Vector3(0, 1, 0),
        fovRadiansY: c.fovDegrees * math.pi / 180,
        fovNear: cameraNear,
        fovFar: cameraFar,
      ),
    };
    s
      ..seed = seed
      ..autopilotLive = a.autopilot
      ..route = replay
      ..recorder = a.capture == null
          ? InputRecorder(game, seed: seed, slice: a.slice, start: runStart)
          : null;
    if (scriptPath case final path?) {
      s.script = InputScriptRunner(
        game,
        InputScript.parse(File(path).readAsStringSync()),
      );
    }
    if (a.audio) {
      void warn(String m) {
        runtime.log.add(runtime.time, 'warning', {'what': m});
        log('warning at ${runtime.time.toStringAsFixed(2)} s: $m');
      }

      final audio = SliceAudio.load(a.slice);
      final AudioSink sink;
      if (a.capture != null) {
        final samples = SliceSamples(a.slice);
        final engine = AudioEngine(
          audio.banks,
          audio.mixer(log: warn),
          samples.waveform,
          voices: samples.voice,
          log: warn,
        );
        Directory(a.capture!).createSync(recursive: true);
        sink = s.lockstep = LockstepAudio(
          engine,
          wav: WavWriter('${a.capture}/audio.wav'),
        );
      } else {
        sink = s.output = await AudioOutput.start(a.slice, log: warn);
      }
      s.bridge = AudioBridge(
        runtime,
        audio.banks,
        sink,
        symbols: audio.symbols,
        log: warn,
        // Only agents of open scenes (the pause menu's music agent exists
        // only while its scene is open).
        agentLive: (n) => game.scenes.findAgent(n)?.alive ?? false,
        // Each module is its scene's entry (episode slices share names).
        entryLive: game.scenes.isLive,
        scenes: GameAudioScenes(game),
      );
    }
    // The look's sub-laps and the slice's lazy loads reach the profiler with
    // the other sections.
    game.slice.onLoad = (kind, name, ms) => s.onTiming?.call('load.$kind', ms);
    // The preload pool's jobs: time queued by priority, and time on a worker.
    game.onJobStats = (st) {
      s.onTiming?.call('job.wait.${st.priority.name}', st.waitMs);
      s.onTiming?.call('job.run', st.runMs);
    };
    // A frame that waited on a load the preloader didn't cover (only when
    // preloading: captures load synchronously and log nothing extra).
    if (game.slice.jobs != null) {
      game.slice.onHitch = (kind, name, ms) {
        s.onTiming?.call('hitch.$kind', ms);
        runtime.log.add(runtime.time, 'hitch', {
          'what': '$kind $name',
          'ms': (ms * 100).round() / 100,
        });
      };
    }
    return s;
  }

  final Runtime runtime;

  /// A game session runs until `--until`, the window closes, or the game
  /// opens a scene the slice lacks (its end; REPORT-sp4f-montage Q6).
  bool get finished => game.sliceEnded != null;

  /// `--camera`'s debug view, rendered instead of the runtime's camera.
  Camera? debugCamera;

  /// One runtime frame, then the audio bridge (and, in capture, the audio up
  /// to the new runtime time).
  Future<void> step(double dt) async {
    _dt = dt;
    script?.beforeTick();
    if (autopilotLive) autopilot.beforeTick();
    game.tick(dt);
    // The game's scene changes reach the hosts before anything draws.
    if (episode) await syncHosts();
    final sw = Stopwatch()..start();
    // On the raw frame dt, paused or not (REPORT-particles §4).
    particles?.step(dt);
    onTiming?.call('particles', sw.elapsedMicroseconds / 1000);
    sw.reset();
    bridge?.update();
    onTiming?.call('bridge', sw.elapsedMicroseconds / 1000);
    lockstep?.advanceTo(runtime.time);
  }

  /// Seconds the real-time runtime should be at: the audible time when audio
  /// plays (spec "Data flow per frame"), else null (wall clock).
  double? get audioTime => output?.clock.now();

  Future<void> close() async {
    game.stopPreloading();
    lockstep?.wav?.close();
    await output?.dispose();
  }

  /// Draws the UI overlay over the scene in [rect]: with a game session its
  /// overlay model (texts, timer, fade, cursor); else `ui_overlay`'s fade.
  void drawOverlay(Canvas canvas, Rect rect) {
    // The 3D scene rendered: its view culling ends (LookBinding.afterRender).
    hosts.current?.look?.afterRender();
    // The UI scenes over the 3D frame, each with its own camera.
    for (final (scene, camera) in _uiDraws) {
      // As the 3D painter does: update right before the render, so meshes
      // the text passes built since apply() are drawn.
      scene.update(_dt);
      final paced = scene.pacedFrameCount;
      scene.render(camera, canvas, viewport: rect);
      if (scene.pacedFrameCount != paced) onTiming?.call('paced.ui', 1);
    }
    final drawn = showCursor && !game.cursorHidden;
    // With the UI's assets the cursor is S1's own texture (REPORT-ui-traces
    // (d)); the placeholder ring otherwise.
    final look = uiAssets ? game.cursorLook : null;
    paintOverlay(
      canvas,
      rect,
      game.overlay(),
      cursor: drawn && look == null ? game.cursor : null,
      meshes: uiAssets,
      texts: !uiAssets,
    );
    if (drawn && look != null) {
      if (_cursorImage(look.texture) case final image?) {
        paintCursor(
          canvas,
          rect,
          game.cursor,
          look,
          image,
          WidgetsBinding
              .instance
              .platformDispatcher
              .views
              .first
              .devicePixelRatio,
        );
      }
    }
  }

  /// The cursor textures by stem, decoded from the slice's PNGs on first
  /// use (null: missing).
  final _cursorImages = <String, ui.Image?>{};
  final _cursorLoading = <String>{};

  ui.Image? _cursorImage(String stem) {
    if (_cursorImages.containsKey(stem)) return _cursorImages[stem];
    if (_cursorLoading.add(stem)) {
      () async {
        ui.Image? image;
        final f = File('${_args.slice}/textures/$stem.png');
        if (f.existsSync()) {
          final codec = await ui.instantiateImageCodec(await f.readAsBytes());
          image = (await codec.getNextFrame()).image;
        } else {
          _uiNote('cursor texture $stem: not in the slice');
        }
        _cursorImages[stem] = image;
      }();
    }
    return null;
  }

  /// Draw the session cursor (real time; the OS pointer is hidden).
  bool showCursor = false;

  /// Applies each active UI host (its binding and look, its own camera) and
  /// orders the draws as the exe's frame loop does (0x482ba0: by Scene
  /// Render Layer, then render priority, then activation; hidden scenes are
  /// skipped).
  void _applyUi() {
    final rt = runtime;
    final draws = <(int, int, int, Scene, Camera)>[];
    for (final (i, sc) in game.scenes.active.indexed) {
      final h = _ui[sc.name.toLowerCase()];
      if (h == null || sc.hidden) continue;
      h.binding.apply(
        rt.states,
        (agent, key) => rt.properties(agent)[key],
        propertyAgents: [
          ...rt.propertyAgents,
          ...game.visibilityChanged,
          if (!h.applied) ...h.binding.agentNames,
        ],
        versionOf: (agent) => propertyVersion(rt, agent),
      );
      h.applied = true;
      h.syncRuntimeAgents(game, _args.slice);
      h.applyTextures(game);
      final cam = sc.camera;
      if (cam == null) {
        _uiNote('${sc.name}: no camera');
        continue;
      }
      final view = _cameraView(game, cam);
      final camera = sceneCamera(h.binding, view);
      if (camera == null) {
        _uiNote('${sc.name}: camera ${cam.name} has no node');
        continue;
      }
      h.look?.update(activeCamera: view.agent, dt: _dt, camera: camera);
      h.worldText.apply(camera: camera);
      final layer = switch (game.slice.agentValue(
        sc.name,
        'Scene Render Layer',
      )) {
        final num n => n.toInt(),
        _ => 0,
      };
      draws.add((layer, sc.renderPriority, i, h.scene, camera));
    }
    draws.sort((a, b) {
      final l = a.$1.compareTo(b.$1);
      if (l != 0) return l;
      final p = a.$2.compareTo(b.$2);
      return p != 0 ? p : a.$3.compareTo(b.$3);
    });
    _uiDraws = [for (final d in draws) (d.$4, d.$5)];
  }

  /// The game scene's camera (a chore's Active Camera, else the Lua layer
  /// top) with its FOV × FOV scale, which CameraLens.lua keeps current.
  CameraView? _gameView(GameSession g) {
    final shown = hosts.current?.sceneFile;
    final cam = shown == null ? null : g.scenes.scene(shown)?.camera;
    return cam == null ? null : _cameraView(g, cam);
  }

  /// [cam]'s view: FOV × FOV scale and its own clip planes.
  static CameraView _cameraView(GameSession g, GameAgent cam) {
    final clip = cameraClipPlanes(g, cam);
    return CameraView(
      cam.name,
      cameraFov(g, cam),
      near: clip.near,
      far: clip.far,
    );
  }

  /// Writes the latest chore output into the scene and returns the camera to
  /// render with (null before any camera is active).
  Camera? apply() {
    final rt = runtime;
    final host = hosts.current;
    if (host == null) {
      presenting = false;
      return null;
    }
    final binding = host.binding;
    final sw = Stopwatch()..start();
    // Agents whose visibility the game changed (AgentHide reaches no runtime
    // property view) are re-applied too.
    final changed = [
      ...rt.propertyAgents,
      ...game.visibilityChanged,
      if (episode && !host.applied) ...binding.agentNames,
    ];
    binding.apply(
      rt.states,
      (agent, key) => rt.properties(agent)[key],
      propertyAgents: changed,
      versionOf: (agent) => propertyVersion(rt, agent),
    );
    host.syncRuntimeAgents(game, _args.slice);
    host.applyTextures(game);
    onTiming?.call('binding', sw.elapsedMicroseconds / 1000);
    sw.reset();
    final view = _gameView(game);
    final camera =
        debugCamera ?? (view == null ? null : sceneCamera(binding, view));
    // The game's own render skip (RenderDelay, a popped "Chore" camera
    // layer: REPORT-property-restore Q7) and the light composer's hold keep
    // the previous frame; a host is shown only once applied. A hidden scene
    // (SceneHide: the pause menu, EndScene's black-out) only isn't drawn:
    // the UI scenes still render over a cleared frame (REPORT-ui-traces (b)).
    var shown = game.rendered && (!episode || host.applied);
    drawScene =
        !(episode && (game.scenes.scene(host.sceneFile)?.hidden ?? false));
    host.applied = true;
    if (look case final l?) {
      l.update(activeCamera: view?.agent, dt: _dt, camera: camera);
      final c = l.composer;
      final composed = c == null || c.consumeFrame();
      if (!composed && presenting) {
        rt.log.add(rt.time, 'held', {'frames': c.renderHold + 1});
      }
      shown = shown && composed;
    }
    onTiming?.call('look', sw.elapsedMicroseconds / 1000);
    sw.reset();
    if (uiAssets) _applyUi();
    game.visibilityChanged.clear();
    particles?.apply(camera is PerspectiveCamera ? camera : null);
    onTiming?.call('particles', sw.elapsedMicroseconds / 1000);
    worldText?.apply(camera: camera is PerspectiveCamera ? camera : null);
    presenting = shown;
    return camera;
  }
}

/// The game's scenes for the audio bridge's pause rules (REPORT-pause-audio).
class GameAudioScenes implements AudioScenes {
  GameAudioScenes(this.game);
  final GameSession game;

  @override
  String? sceneOf(String agent) => game.scenes.findAgent(agent)?.scene.name;

  @override
  double timeScale(String scene) =>
      game.scenes.sceneExact(scene)?.timeScale ?? 1;

  @override
  String? get bottom => game.scenes.bottomScene?.name;

  @override
  bool drifting(String scene) =>
      game.musicDrift.any((d) => d.toLowerCase() == scene.toLowerCase());
}
