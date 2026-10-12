import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show Canvas, Paint, Rect;

import 'package:flutter_scene/scene.dart';
import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_audio_out/mcsm_audio_out.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_look_scene/mcsm_look_scene.dart';
import 'package:mcsm_runtime/d1.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:mcsm_slice_scene/mcsm_slice_scene.dart';
import 'package:vector_math/vector_math.dart' show Vector3;

import '../binding/camera.dart';
import '../binding/overlay.dart';
import '../binding/scene_binding.dart';
import 'args.dart';

/// A loaded slice, its runtime with the D1 driver started, and the binding
/// between them. Both modes step it.
class Session {
  Session._(this.scene, this.runtime, this.binding, this.driver);

  /// The audio: a bridge from the runtime into lockstep rendering (capture,
  /// `audio.wav`) or the real-time output, whose clock then paces the runtime.
  AudioBridge? bridge;
  LockstepAudio? lockstep;
  AudioOutput? output;

  /// S1's look (null with `--look=pbr`).
  LookBinding? look;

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

  static Future<Session> open(PlayerArgs a, {required Log log}) async {
    await Scene.initializeStaticResources();
    await Scene.preload();
    final scene = Scene();
    final root = await loadSlice(a.scenePath, nearest: true, log: log);
    final runtime = Runtime(SliceIndex(a.slice));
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
      final frame = LookFrame(
        runtime.slice,
        valueOf,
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
      scene
        ..toneMapping = ToneMappingMode.linear
        ..exposure = 1
        ..environment = EnvironmentMap.empty();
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
          runtimeOnly: runtime.slice.isRuntimeAgent,
        )..applyRenderScales(
          runtime.slice.agents.map((ag) => ag.name),
          runtime.slice.agentValue,
        );
    final driver = runtime.scheduler.start(
      () => runD1(
        runtime,
        pick: switch (a.choice) {
          (final i, final t) => D1Pick(i, t),
          null => null,
        },
      ),
    );
    final s = Session._(scene, runtime, binding, driver)
      ..look = look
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
      );
    }
    return s;
  }

  final Scene scene;
  final Runtime runtime;
  final SceneBinding binding;
  final Task driver;

  bool get finished => driver.isDone;

  /// `--camera`'s debug view, rendered instead of the runtime's camera.
  Camera? debugCamera;

  /// One runtime frame, then the audio bridge (and, in capture, the audio up
  /// to the new runtime time).
  Future<void> step(double dt) async {
    _dt = dt;
    await runtime.tick(dt);
    bridge?.update();
    lockstep?.advanceTo(runtime.time);
  }

  /// Seconds the real-time runtime should be at: the audible time when audio
  /// plays (spec "Data flow per frame"), else null (wall clock).
  double? get audioTime => output?.clock.now();

  Future<void> close() async {
    lockstep?.wav?.close();
    await output?.dispose();
  }

  /// Draws the UI overlay (`ui_overlay`'s fade) over the scene in [rect].
  void drawOverlay(Canvas canvas, Rect rect) {
    final p = runtime.properties('ui_overlay');
    final c = overlayColor((k) => p[k]);
    if (c != null) canvas.drawRect(rect, Paint()..color = c);
  }

  /// Writes the latest chore output into the scene and returns the camera to
  /// render with (null before any camera is active).
  Camera? apply() {
    final rt = runtime;
    binding.apply(
      rt.states,
      (agent, key) => rt.properties(agent)[key],
      propertyAgents: rt.propertyAgents,
    );
    final view = rt.camera.current;
    final camera =
        debugCamera ?? (view == null ? null : sceneCamera(binding, view));
    if (look case final l?) {
      l.update(activeCamera: view?.agent, dt: _dt, camera: camera);
      final c = l.composer;
      final shown = c == null || c.consumeFrame();
      if (!shown && presenting) {
        rt.log.add(rt.time, 'held', {'frames': c.renderHold + 1});
      }
      presenting = shown;
    }
    return camera;
  }
}
