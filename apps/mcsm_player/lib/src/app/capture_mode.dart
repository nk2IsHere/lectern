import 'dart:io';
import 'dart:ui' as ui;

import 'package:mcsm_slice_scene/mcsm_slice_scene.dart';

import 'args.dart';
import 'session.dart';

/// Plays the D1 target on a fixed 1/60 s step and writes `frame_<t>.png` at
/// each `--at` time plus `events.jsonl` into the capture directory.
Future<void> runCapture(PlayerArgs a, {required Log log}) async {
  final s = await Session.open(a, log: log);
  final out = Directory(a.capture!)..createSync(recursive: true);
  const dt = 1 / 60;
  final end = a.until ?? double.infinity;
  var next = 0;
  while (!s.finished && s.runtime.time < end) {
    await s.step(dt);
    while (next < a.at.length && s.runtime.time >= a.at[next] - 1e-9) {
      final t = a.at[next++];
      final camera = s.apply();
      if (camera == null) {
        log('no active camera at $t s');
        continue;
      }
      final image = await renderOffscreen(s.scene, camera, a.width, a.height, 2);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      final f = File('${out.path}/frame_${t.toStringAsFixed(2)}.png')
        ..writeAsBytesSync(png!.buffer.asUint8List());
      log('frame ${f.path} (camera ${s.runtime.camera.current?.agent})');
    }
  }
  File('${out.path}/events.jsonl').writeAsStringSync(s.runtime.log.toJsonLines());
  log(
    'played ${s.runtime.time.toStringAsFixed(2)} s, '
    '${s.runtime.log.lines.length} events, '
    'engine problems: ${s.runtime.engine.problems.length}',
  );
}
