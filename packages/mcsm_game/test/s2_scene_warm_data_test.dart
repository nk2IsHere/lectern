@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show CameraView;
import 'package:test/test.dart';

/// The scene warm-up the player runs when a scene comes on screen
/// (S2FrameBuilder.sceneDraws): it lists the draws of every agent with
/// meshes, hidden ones too, as the exe reads a whole scene in its blocking
/// open, and leaves the frames it is run before unchanged; the frame after
/// it has no agent left to prepare.
void main() {
  final slice =
      Platform.environment['MCSM_S2_SLICE'] ??
      mcsmPath('converted/s2/slices/adv_orderHallTreasureRoom201');
  final skip = !File('$slice/manifest.json').existsSync()
      ? 'no S2 slice at $slice'
      : false;

  test('every agent warms, hidden ones too, and the frame is the same', () {
    late final GameSession g;
    g = GameSession(
      slice,
      log: (_) {},
      time: () => fixedTimeSeed + g.clock.floor(),
    );
    g.bootDebugEntry(g.bootEpisodeSet, 'OrderHallTreasureRoom201', null);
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

    List<({String name, bool hidden, int renderPriority})> scenes() => [
      for (final s in g.scenes.active)
        (name: s.name, hidden: s.hidden, renderPriority: s.renderPriority),
    ];
    String? shown() => firstDrawn3dScene(g.runtime.slice, scenes());
    final source = S2RuntimeFrameSource(
      g.runtime,
      cameraView: () =>
          g.runtime.camera.current ??
          switch (shown()) {
            final n? => view(n),
            null => null,
          },
      step: 0.0333333,
    );
    for (var i = 0; i < 90; i++) {
      g.tick();
    }
    source.scene = shown();
    expect(source.camera, isNotNull, reason: 'a camera shows');

    final index = S2ShaderIndex.load(slice)!;
    final warmed = S2FrameBuilder(index);
    final plain = S2FrameBuilder(index);
    final draws = warmed.sceneDraws(source);
    final agents = {for (final d in draws) d.label.split('/').first};
    final hidden = {
      for (final a in source.agents)
        if (!a.visible && a.meshes.isNotEmpty) a.name,
    };
    expect(hidden, isNotEmpty, reason: 'the scene has hidden agents');
    final drawsHidden = hidden.intersection(agents);
    expect(drawsHidden, isNotEmpty, reason: 'hidden agents warm: $hidden');

    String json(S2FramePlan p) =>
        jsonEncode(planToJson(p, (bytes) => base64.encode(bytes)));
    final a = warmed.build(source)!;
    final b = plain.build(source)!;
    expect(json(a), json(b), reason: 'the warm-up leaves the frame alone');
    expect(warmed.potentialDraws, isEmpty, reason: 'nothing left to prepare');
    expect(plain.potentialDraws, isNotEmpty);
  }, skip: skip);
}
