import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show Canvas, Rect;

import 'package:flutter_scene/scene.dart';
import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_audio_out/mcsm_audio_out.dart';
import 'package:mcsm_look/mcsm_look.dart';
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

/// A loaded slice, the game session running S1's Lua on it, and the binding
/// between them. Both modes step it.
class Session {
  Session._(this.scene, this.game, this.binding) : runtime = game.runtime;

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

  /// S1's look (null with `--look=pbr`).
  LookBinding? look;

  /// The particle emitters.
  ParticleBinding? particles;

  /// World-space Text2 agents (the signpost).
  WorldTextBinding? worldText;

  /// After the scene's tick, before its render: the look's shadow maps.
  void beforeRender() => look?.shadows?.render(scene);

  /// The render size (the shadow receivers read sRandomLookup per pixel).
  void setScreen(double width, double height) {
    if (_screen == (width, height)) return;
    _screen = (width, height);
    look?.setScreen(width, height);
  }

  (double, double)? _screen;

  /// Whether the last applied frame is presented: the light composer's
  /// RenderDelay holds frames unrendered after a camera switch (the exe
  /// draws nothing, so the previous frame stays on screen).
  bool presenting = true;
  double _dt = 1 / 60;

  /// [route] (a recording) or [script] (an input script file) replace
  /// `--route`/`--input` (a restart along a chosen route); [noRoute]: none.
  static Future<Session> open(
    PlayerArgs a, {
    required Log log,
    InputReplay? route,
    String? script,
    bool noRoute = false,
  }) async {
    await Scene.initializeStaticResources();
    await Scene.preload();
    final scene = Scene();
    final root = await loadSlice(a.scenePath, nearest: true, log: log);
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
    late final GameSession game;
    game = GameSession(
      a.slice,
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
    // above) during boot.
    game.boot();
    // Capture runs have no window focus to wait for.
    if (a.capture != null) game.focused = true;
    final runtime = game.runtime;
    LookBinding? look;
    if (a.telltaleLook) {
      // The overlay (chores, driver), then the slice's keys and prop chain.
      // The slice never changes, so its answers (and the key Symbols) are
      // memoized; the overlay is read live every frame.
      final symbols = <String, String>{};
      final fromSlice = <(String, String), Object?>{};
      Object? valueOf(String agent, String key) {
        final v = runtime.properties(agent);
        if (v.has(key)) return v[key];
        final sym = symbols[key] ??= symbolOf(key);
        if (v.has(sym)) return v[sym];
        final k = (agent, key);
        if (fromSlice.containsKey(k)) return fromSlice[k];
        return fromSlice[k] = runtime.slice.agentValue(agent, key);
      }

      final scenePeek = SceneLook.read(runtime.slice, valueOf);
      // An agent's look is re-read only when its property sets changed
      // (valueOf reads them, then the slice's static values).
      final frame = LookFrame(
        runtime.slice,
        valueOf,
        versionOf: (agent) => propertyVersion(runtime, agent),
        probes: scenePeek.probeFile == null
            ? null
            : ProbeSet.load(a.slice, scenePeek.probeFile!),
      );
      // Before mount: flutter_scene picks up no material swap after it.
      look = await LookBinding.attach(
        root,
        frame,
        scene: a.glow ? scene : null,
        warn: (m) {
          runtime.log.add(runtime.time, 'warning', {'what': m});
          log(m);
        },
      );
      // S1 blends in display space; the decode runs before tone mapping.
      await installTtLook(scene);
      log('look: ${look.draws} draws in ${look.objects} objects');
    }
    scene.add(root);
    final binding =
        SceneBinding(
          root,
          agents: {for (final ag in runtime.slice.agents) ag.name},
          meshes: {
            for (final ag in runtime.slice.agents)
              ag.name: [
                for (final m in (ag.json['meshes'] as List?) ?? const [])
                  if (m case {'mesh': final String f})
                    f.endsWith('.d3dmesh') ? f.substring(0, f.length - 8) : f,
              ],
          },
          log: (m) => runtime.log.add(runtime.time, 'warning', {'what': m}),
          sceneValues: runtime.slice.agentValue,
          localOf: runtime.world.local,
          anchorOf: runtime.world.anchor,
          runtimeOnly: runtime.slice.isRuntimeAgent,
        )..applyRenderScales(
          runtime.slice.agents.map((ag) => ag.name),
          runtime.slice.agentValue,
        );
    final particles = await ParticleBinding.create(
      game,
      scene,
      slice: a.slice,
      look: look,
      log: log,
    );
    final s = Session._(scene, game, binding)
      ..look = look
      ..particles = particles
      ..worldText = WorldTextBinding(
        game,
        scene,
        a.slice,
        look: look,
        log: (m) => log(m),
      )
      ..debugCamera = switch (a.camera) {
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
          ? InputRecorder(game, seed: seed, slice: a.slice)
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
    s.look?.onLap = (name, ms) => s.onTiming?.call(name, ms);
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

  final Scene scene;
  final Runtime runtime;
  final SceneBinding binding;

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
    paintOverlay(
      canvas,
      rect,
      game.overlay(),
      cursor: showCursor && !game.cursorHidden ? game.cursor : null,
    );
  }

  /// Draw the session cursor (real time; the OS pointer is hidden).
  bool showCursor = false;

  /// The game scene's camera (a chore's Active Camera, else the Lua layer
  /// top) with its FOV × FOV scale, which CameraLens.lua keeps current.
  CameraView? _gameView(GameSession g) {
    final main = g.slice.sceneName;
    final cam = main == null ? null : g.scenes.scene(main)?.camera;
    return cam == null ? null : CameraView(cam.name, cameraFov(g, cam));
  }

  /// Writes the latest chore output into the scene and returns the camera to
  /// render with (null before any camera is active).
  Camera? apply() {
    final rt = runtime;
    final sw = Stopwatch()..start();
    binding.apply(
      rt.states,
      (agent, key) => rt.properties(agent)[key],
      propertyAgents: rt.propertyAgents,
      versionOf: (agent) => propertyVersion(rt, agent),
    );
    onTiming?.call('binding', sw.elapsedMicroseconds / 1000);
    sw.reset();
    final view = _gameView(game);
    final camera =
        debugCamera ?? (view == null ? null : sceneCamera(binding, view));
    // The game's own render skip (RenderDelay, a popped "Chore" camera
    // layer: REPORT-property-restore Q7) and the light composer's hold.
    var shown = game.rendered;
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
    particles?.apply(camera is PerspectiveCamera ? camera : null);
    onTiming?.call('particles', sw.elapsedMicroseconds / 1000);
    worldText?.apply();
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

/// An agent's property version: the latest change in its property sets and
/// their parents (the runtime props X and the transient props E, which
/// `Runtime.properties` reads). The look and the binding re-read an agent
/// only when it moved (perf spec R3).
int propertyVersion(Runtime rt, String agent) {
  final x = rt.agentSet(agent).deepVersion;
  final e = rt.agentTransientSet(agent).deepVersion;
  return x > e ? x : e;
}
