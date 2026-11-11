import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_scene/scene.dart';
import 'package:mcsm_game/mcsm_game.dart' show WindowOp;
import 'package:mcsm_look_scene/mcsm_look_scene.dart' show AgentBounds;
import 'package:mcsm_slice_scene/mcsm_slice_scene.dart';

import 'debug/fast_forward.dart';
import 'launch/args.dart';
import 'platform/viewport.dart';
import 'session/session.dart';

/// Plays the D1 target on a fixed 1/60 s step and writes `frame_<t>.png` at
/// each `--at` time plus `events.jsonl` into the capture directory.
Future<void> runCapture(PlayerArgs a, {required Log log}) async {
  AgentBounds.enabled = a.cull != 'off';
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
  s.setScreen(screen().width, screen().height);
  // S2's back buffer is the window, as the exe's is: FinalResolve
  // letterboxes the 3D view into it, and the shot fills the frame unscaled
  // (1280x720 and 1280x800 give the oracle's 1280 × 720 view).
  s.s2?.fitWindow(a.width, a.height);
  final out = Directory(a.capture!)..createSync(recursive: true);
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
  Camera? camera;
  await captureLoop(
    at: a.at,
    end: a.until ?? double.infinity,
    finished: () => s.finished,
    time: () => s.runtime.time,
    step: () async {
      await s.s2?.settle();
      await s.step(dt);
    },
    apply: () => camera = s.apply(),
    shoot: (t) async {
      final cam = camera;
      // S2's frame draws its UI scenes without a 3D camera (the pause menu).
      if (cam == null && s.s2 == null) {
        log('no active camera at $t s');
        return;
      }
      // A frame RenderDelay holds isn't drawn: the exe shows the last one
      // drawn, and so does an S2 shot (the exe's captures of a camera cut's
      // hold repeat the frame before the cut, CameraCutDetector.lua's
      // RenderDelay(4) [ORACLE2 ep201 Beacon Town Alley, the map shop's
      // cs_theSeaTemple_4 and _6]); S1's renders this frame's state and
      // flags it. MCSM_CAPTURE_HELD=state renders an S2 held frame's state.
      final held = !s.presenting;
      if (held) {
        log('frame at $t s is held unrendered in the exe (RenderDelay)');
      }
      final shotHeld =
          held && Platform.environment['MCSM_CAPTURE_HELD'] != 'state';
      // Agents the game created since the last shot are realized, then
      // bound; the binding then asks for the meshes their "D3D Mesh" names
      // (the hint dots' ui_dot), which are realized and bound in turn. A
      // capture's frames give the loads no time between shots, so without
      // this a dot drew its fresh mesh unbound and unlit (both its sets, the
      // touch one too) where real time draws it right a frame later.
      for (var i = 0; i < 8 && await s.settleRuntimeAgents(); i++) {
        camera = s.apply() ?? cam;
      }
      await s.settleTexts();
      await s.settleTextures();
      s.dumpUi('t=$t');
      Future<File> shoot(String suffix) async {
        final vp = screen();
        s.setScreen(vp.width, vp.height);
        final image = s.s2 != null
            ? await _s2Shot(s, vp, a.width, a.height, dt, held: shotHeld)
            : await renderOffscreen(
                s.shownScene,
                cam!,
                a.width,
                a.height,
                2,
                // Casters out of the camera's view are skipped, as in real time.
                beforeRender: () =>
                    s.beforeRender(camera: cam, viewport: vp.size),
                afterRender: s.drawOverlay,
                viewport: vp,
              );
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        return File('${out.path}/frame_${t.toStringAsFixed(2)}$suffix.png')
          ..writeAsBytesSync(png!.buffer.asUint8List());
      }

      // --cull=ab/aa: the same state drawn unculled first, then culled (ab)
      // or unculled again (aa, the control).
      if (a.cull == 'ab' || a.cull == 'aa') {
        AgentBounds.enabled = false;
        await shoot('.nocull');
        AgentBounds.enabled = a.cull == 'ab';
      }
      final f = await shoot('');
      log('frame ${f.path} (camera ${s.runtime.camera.current?.agent})');
    },
  );
  // The report and the event log come from the sim before it closes.
  for (final line in await s.sim.captureReport(out.path)) {
    log(line);
  }
  final events = await s.sim.eventsJson();
  final problems = await s.sim.engineProblems();
  await s.close();
  File('${out.path}/events.jsonl').writeAsStringSync(events);
  log(
    'played ${s.runtime.time.toStringAsFixed(2)} s, '
    '${s.runtime.log.lines.length} events, '
    'engine problems: $problems',
  );
}

/// S2's picture of this frame in [vp] of a [w]×[h] frame, the UI overlay
/// over it; with [held], the last frame drawn.
Future<ui.Image> _s2Shot(
  Session s,
  ui.Rect vp,
  int w,
  int h,
  double dt, {
  bool held = false,
}) async {
  final shot = held ? await s.s2!.lastDrawn() : await s.s2!.finish(dt);
  final rec = ui.PictureRecorder();
  final canvas = ui.Canvas(rec)
    ..drawRect(
      ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
      ui.Paint()..color = const ui.Color(0xFF000000),
    );
  if (shot != null) {
    canvas.drawImageRect(
      shot,
      ui.Rect.fromLTWH(0, 0, shot.width.toDouble(), shot.height.toDouble()),
      ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
      ui.Paint(),
    );
  }
  s.drawOverlay(canvas, vp);
  return rec.endRecording().toImage(w, h);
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
