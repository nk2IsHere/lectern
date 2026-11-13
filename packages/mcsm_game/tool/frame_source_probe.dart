/// `frame_source_probe.dart --slice=<dir> --at=<t>,…`: the renderer's frame
/// source over a headless session of [slice]'s seed scene (as the D1 capture
/// boots it), listed at each time: the camera, and per drawn agent its
/// meshes, whether it has a skeleton and its world position. The renderer
/// merge's M2 step 1 reads S1 through it.
library;

import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show CameraView;

String? _opt(List<String> args, String name) {
  for (final a in args) {
    if (a.startsWith('--$name=')) return a.substring(name.length + 3);
  }
  return null;
}

void main(List<String> args) {
  final slice = _opt(args, 'slice');
  final at = _opt(args, 'at');
  if (slice == null || at == null) {
    stdout.writeln('usage: frame_source_probe.dart --slice=<dir> --at=<t>,…');
    return;
  }
  final g = GameSession(slice, timeSeed: fixedTimeSeed, dt: 1 / 60, log: (_) {})
    ..boot()
    ..controls.focused = true;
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

  String? shown() => firstDrawn3dScene(g.runtime.slice, [
    for (final s in g.scenes.active)
      (name: s.name, hidden: s.hidden, renderPriority: s.renderPriority),
  ]);
  final source = RuntimeFrameSource(
    g.runtime,
    cameraView: () => switch (shown()) {
      final n? => view(n),
      null => null,
    },
    scene: shown(),
  );
  for (final t in [for (final s in at.split(',')) double.parse(s)]..sort()) {
    while (g.runtime.time < t) {
      g.tick(1 / 60);
    }
    source.scene = shown();
    final cam = source.camera;
    stdout.writeln(
      't ${g.runtime.time.toStringAsFixed(2)} scene ${source.scene} camera '
      '${cam?.agent} fov ${cam?.fovDegrees.toStringAsFixed(1)}',
    );
    var drawn = 0, meshes = 0, skinned = 0;
    for (final a in source.agents) {
      if (!a.visible || a.meshes.isEmpty) continue;
      drawn++;
      meshes += a.meshes.length;
      if (a.bones != null) skinned++;
      if (drawn <= 12) {
        stdout.writeln(
          '  ${a.name}: ${a.meshes.join(' ')}${a.bones != null ? ' (skeleton)' : ''} '
          'at ${a.position.map((v) => v.toStringAsFixed(2)).join(',')}',
        );
      }
    }
    stdout.writeln(
      '  $drawn drawn agents, $meshes meshes, $skinned with a skeleton',
    );
  }
}
