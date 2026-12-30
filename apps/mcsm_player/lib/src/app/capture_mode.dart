import 'dart:io';
import 'dart:ui' as ui;

import 'package:mcsm_game/mcsm_game.dart'
    show CameraPose, CameraShift, WindowOp;
import 'package:mcsm_look_scene/mcsm_look_scene.dart' show FrameOutputs;
import 'package:mcsm_paths/mcsm_paths.dart' show mcsmPath;
import 'package:mcsm_ui/mcsm_ui.dart' show UiMotion, UiSettingsExtensions;

import 'capture_range.dart';
import 'capture_ui.dart';
import 'debug/fast_forward.dart';
import 'launch/args.dart';
import 'launch/launcher_settings.dart';
import 'platform/viewport.dart';
import 'session/render_host.dart' show RenderHostHidden;
import 'session/session.dart';

/// Plays the D1 target on a fixed 1/60 s step and writes `frame_<t>.png` at
/// each `--at` time plus `events.jsonl` into the capture directory.
Future<void> runCapture(
  PlayerArgs a, {
  required void Function(String) log,
}) async {
  // A registered output draws captures only when the run asks for its own
  // pictures.
  FrameOutputs.offscreen = true;
  // The mods take the run's own render options (--render-pref).
  UiSettingsExtensions.optionsChanged(a.renderPrefs);
  showLauncherPrompts(LauncherSettings(mcsmPath('launcher.json')));
  final s = await Session.open(a, log: log, startAt: a.startAt);
  // The capture's size is the game's device (the window, WindowOp); the
  // screen inside it follows the game's aspect (screenRect).
  s.sim.post(WindowOp(a.width, a.height));
  ui.Rect screen() => screenRect(
    ui.Size(a.width.toDouble(), a.height.toDouble()),
    1,
    aspect: s.view.aspect,
    force: s.view.forceAspect,
  );
  // S2's back buffer is the window, as the exe's is: FinalResolve
  // letterboxes the 3D view into it, and the shot fills the frame unscaled
  // (1280x720 and 1280x800 give the oracle's 1280 × 720 view).
  s.renderer?.fitWindow(a.width, a.height);
  if (a.freeCamera case final c?) {
    s.renderer?.setCameraShift(CameraShift(free: CameraPose.fromList(c)));
  }
  final out = Directory(a.capture!)..createSync(recursive: true);
  UiMotion.enabled = false;
  // --start-at: the game's logic headless to the target first (along
  // --route, as in real time); the capture, its audio.wav included, starts
  // there.
  if (a.startAt case final at?) {
    final target = FastForwardTarget.parse(at);
    final sw = Stopwatch()..start();
    final r = await s.fastForward(target);
    log(
      'fast-forward to $target: ${r.reached ? 'reached' : 'stopped (${r.why})'} '
      'at ${s.runtime.time.toStringAsFixed(2)} s, ${r.frames} frames in '
      '${(sw.elapsedMilliseconds / 1000).toStringAsFixed(1)} s',
    );
  }
  // Fixed 1/60 s frames; a --route's frames step their recorded dt.
  // MCSM_CAPTURE_DT=<s> steps another fixed dt (1/30: the exe harness's
  // frames, for side-by-sides at its frame rate).
  final dt =
      double.tryParse(Platform.environment['MCSM_CAPTURE_DT'] ?? '') ?? 1 / 60;
  // The UI layer draws with the kit from the first frame on.
  await s.uiKitLoaded;
  await s.modScreensLoaded;
  final frames = CaptureUi(s, a.width, a.height, log: log);
  await captureLoop(
    at: a.at,
    end: a.until ?? double.infinity,
    finished: () => s.finished,
    time: () => s.runtime.time,
    step: () async {
      await s.renderer?.settle();
      await s.step(dt);
    },
    apply: s.apply,
    shoot: (t) async {
      // A frame RenderDelay holds isn't drawn: the exe shows the last one
      // drawn, and so does a shot (the exe's captures of a camera cut's
      // hold repeat the frame before the cut, CameraCutDetector.lua's
      // RenderDelay(4) [ORACLE2 ep201 Beacon Town Alley, the map shop's
      // cs_theSeaTemple_4 and _6]). MCSM_CAPTURE_HELD=state renders a held
      // frame's state.
      final held = !s.presenting;
      if (held) {
        log('frame at $t s is held unrendered in the exe (RenderDelay)');
      }
      final shotHeld =
          held && Platform.environment['MCSM_CAPTURE_HELD'] != 'state';
      final shot = shotHeld
          ? await s.renderer!.lastDrawn()
          : await s.renderer!.finish(dt);
      // The screens over the picture show its frame's UI model, as in real
      // time (RenderHost.paint).
      s.view.showFrame(s.renderer!.doneFrame);
      final path = '${out.path}/frame_${t.toStringAsFixed(2)}.png';
      if (shot != null && FrameOutputs.active) {
        await writeCapturedRange(
          shot,
          path,
          peak: FrameOutputs.output!.peak,
        );
      }
      final image = await frames.compose(shot, screen());
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      final f = File(path)..writeAsBytesSync(png!.buffer.asUint8List());
      log('frame ${f.path} (camera ${s.runtime.camera.current?.agent})');
    },
  );
  // The report and the event log come from the sim before it closes.
  for (final line in await s.sim.captureReport(out.path)) {
    log(line);
  }
  final events = await s.sim.eventsJson();
  final problems = await s.sim.engineProblems();
  frames.dispose();
  await s.close();
  File('${out.path}/events.jsonl').writeAsStringSync(events);
  log(
    'played ${s.runtime.time.toStringAsFixed(2)} s, '
    '${s.runtime.log.lines.length} events, '
    'engine problems: $problems',
  );
}

/// The capture loop. The binding is applied after every step, as in real-time
/// mode, because the Mover anchor moves frame by frame; frames are
/// rendered only at the [at] times. Without an [end] (`--until`) the run
/// stops at its last frame.
Future<void> captureLoop({
  required List<double> at,
  required double end,
  required bool Function() finished,
  required double Function() time,
  required Future<void> Function() step,
  required void Function() apply,
  required Future<void> Function(double t) shoot,
}) async {
  var next = 0;
  while (!finished() && time() < end) {
    if (end.isInfinite && at.isNotEmpty && next >= at.length) return;
    await step();
    apply();
    while (next < at.length && time() >= at[next] - 1e-9) {
      await shoot(at[next++]);
    }
  }
}
