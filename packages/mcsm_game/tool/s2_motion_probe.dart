/// Prints, tick by tick through a debug start, the shown camera's motion
/// blur keys, its movement since the last tick and whether FX_MotionBlur
/// runs (post_rules.dart), for checking the blur's cuts and thresholds.
///
/// ```
/// dart run tool/s2_motion_probe.dart <slice> --script=PreviouslyOnMC201
///     --chore=cs_Enter_16 [--from=10] [--to=20] [--dt=0.0333333]
/// ```
library;

import 'dart:io';
import 'dart:math' as math;

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_look/src/render/builder/post_rules.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show CameraView;

String? _opt(List<String> args, String name) {
  for (final a in args) {
    if (a.startsWith('--$name=')) return a.substring(name.length + 3);
  }
  return null;
}

Future<void> main(List<String> args) async {
  final slice = args.firstWhere((a) => !a.startsWith('-'));
  final chore = _opt(args, 'chore') ?? 'cs_Enter_16';
  final from = double.parse(_opt(args, 'from') ?? '0');
  final to = double.parse(_opt(args, 'to') ?? '64');
  final dt = double.parse(_opt(args, 'dt') ?? '0.0333333');
  late final GameSession g;
  g = GameSession(
    slice,
    log: (_) {},
    time: () => fixedTimeSeed + g.clock.floor(),
  );
  g.bootDebugEntry(
    g.bootEpisodeSet,
    _opt(args, 'script') ?? 'PreviouslyOnMC201',
    null,
  );
  g.controls.focused = true;
  CameraView? view(String name) {
    final cam = g.scenes.scene(name)?.camera;
    if (cam == null) return null;
    final clip = cameraClipPlanes(g, cam);
    return CameraView(
      cam.name,
      cameraFov(g, cam),
      near: clip.near,
      far: clip.far,
    );
  }

  String? shownName() => firstDrawn3dScene(g.runtime.slice, [
    for (final s in g.scenes.active)
      (name: s.name, hidden: s.hidden, renderPriority: s.renderPriority),
  ]);
  final source = S2RuntimeFrameSource(
    g.runtime,
    cameraView: () =>
        g.runtime.camera.current ??
        switch (shownName()) {
          final n? => view(n),
          null => null,
        },
    step: dt,
  );
  List<double>? lastP, lastQ;
  for (var i = 0; i < 20000 && g.runtime.time < 400; i++) {
    g.tick();
    source.scene = shownName();
    final cam = source.camera;
    final at = [
      for (final c in g.runtime.engine.playing)
        if (c.data.name.contains(chore)) c.controller.time,
    ];
    if (cam == null || at.isEmpty) continue;
    final t = at.first;
    final k = cam.keys;
    final moved = lastP == null
        ? 0.0
        : math.sqrt(
            math.pow(lastP[0] - cam.position[0], 2) +
                math.pow(lastP[1] - cam.position[1], 2) +
                math.pow(lastP[2] - cam.position[2], 2),
          );
    final turned = lastQ == null ? 0.0 : turnDegrees(lastQ, cam.rotation);
    lastP = cam.position;
    lastQ = cam.rotation;
    if (t < from) continue;
    if (t > to) break;
    final choice = PostChoice.of(
      source.sceneKeys,
      k,
      const RenderPrefs(),
      moved: moved,
      turnedDegrees: turned,
    );
    stdout.writeln(
      '${g.runtime.time.toStringAsFixed(3)} $chore ${t.toStringAsFixed(3)} '
      '${cam.agent} moved ${moved.toStringAsFixed(3)} '
      'turned ${turned.toStringAsFixed(2)} '
      'on ${k('FX Motion Blur Enabled')} delay ${k('FX Delay Motion Blur')} '
      'int ${k('FX Motion Blur Intensity')} '
      'mth ${k('FX Motion Blur Movement Threshold Enabled')}/'
      '${k('FX Motion Blur Movement Threshold')} '
      'rth ${k('FX Motion Blur Rotation Threshold Enabled')}/'
      '${k('FX Motion Blur Rotation Threshold')} '
      'blur ${choice.motionBlur}',
    );
  }
}
