import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_scene/scene.dart';
import 'package:mcsm_look_scene/mcsm_look_scene.dart' show AgentBounds;
import 'package:mcsm_slice_scene/mcsm_slice_scene.dart';

import 'args.dart';
import 'session.dart';

/// Plays the D1 target on a fixed 1/60 s step and writes `frame_<t>.png` at
/// each `--at` time plus `events.jsonl` into the capture directory.
Future<void> runCapture(PlayerArgs a, {required Log log}) async {
  AgentBounds.enabled = a.cull != 'off';
  final s = await Session.open(a, log: log)
    ..setScreen(a.width.toDouble(), a.height.toDouble());
  final out = Directory(a.capture!)..createSync(recursive: true);
  const dt = 1 / 60;
  Camera? camera;
  await captureLoop(
    at: a.at,
    end: a.until ?? double.infinity,
    finished: () => s.finished,
    time: () => s.runtime.time,
    step: () => s.step(dt),
    apply: () => camera = s.apply(),
    shoot: (t) async {
      final cam = camera;
      if (cam == null) {
        log('no active camera at $t s');
        return;
      }
      if (!s.presenting) {
        // The exe shows the frame before the camera switch here; capture
        // renders this frame's state and flags it.
        log('frame at $t s is held unrendered in the exe (RenderDelay)');
      }
      // Agents the game created this frame are realized, then bound.
      if (await s.settleRuntimeAgents()) camera = s.apply() ?? cam;
      await s.settleTexts();
      s.dumpUi('t=$t');
      Future<File> shoot(String suffix) async {
        final image = await renderOffscreen(
          s.shownScene,
          cam,
          a.width,
          a.height,
          2,
          // Casters out of the camera's view are skipped, as in real time.
          beforeRender: () => s.beforeRender(
            camera: cam,
            viewport: ui.Size(a.width.toDouble(), a.height.toDouble()),
          ),
          afterRender: s.drawOverlay,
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
  await s.close();
  if (s.lockstep case final l?) {
    log(
      'audio.wav: ${l.wav!.frames} frames (${(l.wav!.frames / 48000).toStringAsFixed(3)} s); audio problems: ${l.engine.problems}',
    );
  }
  File(
    '${out.path}/events.jsonl',
  ).writeAsStringSync(s.runtime.log.toJsonLines());
  {
    final g = s.game;
    // The coverage report: every engine name the Lua called, bound or stub.
    final cov = g.apiCalls.entries.where((e) => e.value > 0).toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    File('${out.path}/coverage.txt').writeAsStringSync(
      [
        'called ${cov.length} (bound ${cov.where((e) => g.apiBound.contains(e.key)).length})',
        for (final e in cov)
          '${g.apiBound.contains(e.key) ? 'B' : '-'} ${e.value.toString().padLeft(6)} ${e.key}',
      ].join('\n'),
    );
  }
  log(
    'played ${s.runtime.time.toStringAsFixed(2)} s, '
    '${s.runtime.log.lines.length} events, '
    'engine problems: ${s.runtime.engine.problems.length}',
  );
}

/// The capture loop. The binding is applied after every step, as in real-time
/// mode, because the Mover anchor (0x7daf10) moves frame by frame; frames are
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
