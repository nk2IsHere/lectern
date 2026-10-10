import 'dart:io';

import 'package:flutter_scene/scene.dart';
import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_audio_out/mcsm_audio_out.dart';
import 'package:mcsm_runtime/d1.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:mcsm_slice_scene/mcsm_slice_scene.dart';

import '../binding/camera.dart';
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

  static Future<Session> open(PlayerArgs a, {required Log log}) async {
    await Scene.initializeStaticResources();
    await Scene.preload();
    final scene = Scene();
    final root = await loadSlice(a.scenePath, nearest: true, log: log);
    scene.add(root);
    final runtime = Runtime(SliceIndex(a.slice));
    final binding = SceneBinding(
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
    );
    final driver = runtime.scheduler.start(() => runD1(runtime));
    final s = Session._(scene, runtime, binding, driver);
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

  /// One runtime frame, then the audio bridge (and, in capture, the audio up
  /// to the new runtime time).
  Future<void> step(double dt) async {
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
    return view == null ? null : sceneCamera(binding, view);
  }
}
