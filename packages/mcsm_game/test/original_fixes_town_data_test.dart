@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show CameraView;
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:test/test.dart';

/// The draws of the main pass of Season Two's first town.
List<DrawPlan> _town(String slice) {
  final g = GameSession(slice, timeSeed: fixedTimeSeed, log: (_) {})
    ..controls.focused = true;
  g.bootDebugEntry(g.bootEpisodeSet, 'BeaconTown', '');
  String? shown() => firstDrawn3dScene(g.runtime.slice, [
    for (final s in g.scenes.active)
      (name: s.name, hidden: s.hidden, renderPriority: s.renderPriority),
  ]);
  final source = RuntimeFrameSource(
    g.runtime,
    cameraView: () {
      final now = g.runtime.camera.current;
      if (now != null) return now;
      final cam = g.scenes.scene(shown() ?? '')?.camera;
      if (cam == null) return null;
      final clip = cameraClipPlanes(g, cam);
      return CameraView(
        cam.name,
        cameraFov(g, cam),
        near: clip.near,
        far: clip.far,
      );
    },
    step: 1 / 30,
  );
  final builder = EffectPasses(ShaderIndex.load(slice)!);
  while (g.clock < 2) {
    g.tick();
  }
  final plan = builder.build(source..scene = shown())!;
  return plan.passes
      .whereType<RenderPassPlan>()
      .firstWhere((p) => p.name == 'main')
      .allDraws
      .toList();
}

void main() {
  final slice = convertedSlice('ep201_male', season: 's2');
  tearDown(() => PlayerMods.root = null);

  group('the textures of the town', () {
    // The samplers with the mean of small texels and the hard edges of large
    // ones, which no texture of the game asks for.
    int tiles() => [
      for (final d in _town(slice))
        for (final s in d.pixelResources.samplers.values)
          if (s.minLinear && !s.magLinear) s,
    ].length;

    test('have the filter of the game without the corrections', () {
      expect(tiles(), 0);
    });

    test('of blocks are smooth far away with the corrections', () {
      final mods = Directory.systemTemp.createTempSync('mods');
      addTearDown(() => mods.deleteSync(recursive: true));
      PlayerMods.root = mods.path;
      expect(tiles(), greaterThan(20));
    });
  }, skip: SliceOverlays.playable(slice) ? false : 'no slice');
}
