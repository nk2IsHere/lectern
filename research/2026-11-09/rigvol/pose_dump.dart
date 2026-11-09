// pose_dump.dart <slice> <script> <chore> <time> <agent|*>…: boots the headless
// session as s2_plan_check does, runs to the chore time (STEPS=<n> frames more)
// and prints, per agent, its world matrix and per mesh its bone palette, the
// palette's skinning rows as posed then and whether the mesh is hidden.
import 'dart:convert';
import 'dart:io';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show CameraView;

const _every =
    'if AgentExists("obj_bannersEllie201") and not AgentIsHidden("obj_bannersEllie201") then AgentHide("obj_bannersEllie201", true) AgentSetWorldPos("obj_bannersEllie201", Vector(0, -1000, 0)) end';

void main(List<String> args) {
  final slice = args[0], script = args[1], chore = args[2];
  final want = double.parse(args[3]);
  final names = args.sublist(4);
  late final GameSession g;
  g = GameSession(
    slice,
    log: (_) {},
    time: () => fixedTimeSeed + g.clock.floor(),
  );
  g.bootDebugEntry(g.bootEpisodeSet, script, null);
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
    step: 0.0333333,
  );
  for (var i = 0; i < 20000 && g.runtime.time < 300; i++) {
    g.lua.sm.doString(_every);
    g.tick();
    final at = [
      for (final c in g.runtime.engine.playing)
        if (c.data.name.contains(chore)) c.controller.time,
    ];
    if (at.isNotEmpty && at.first >= want - 1e-4) {
      stderr.writeln('at $at');
      break;
    }
  }
  source.scene = shownName();
  final assets = S2SliceAssets(slice);
  final out = <String, Object?>{};
  for (final a in source.agents) {
    if (!names.contains(a.name) &&
        !(names.contains('*') &&
            a.visible &&
            a.bones != null &&
            a.meshes.isNotEmpty))
      continue;
    final meshes = <String, Object?>{};
    for (final stem in a.meshes) {
      final m = assets.streams(stem);
      if (m == null) continue;
      final pal = m.bones;
      final mats = a.bones?.call(pal);
      meshes[stem] = {
        'palette': pal,
        'skin': mats?.toList(),
        'hidden': a.keys('Mesh $stem - Visible') == false,
      };
    }
    out[a.name] = {
      'world': a.world.toList(),
      'position': a.position,
      'rotation': a.rotation,
      'visible': a.visible,
      'meshes': meshes,
    };
  }
  print(jsonEncode(out));
}
