@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show CameraView;
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:test/test.dart';

const _soft = 'mesh/mesh_cloud_soft';

/// The clouds that the main pass of the free fall draws at two moments, by the
/// labels of their draws with the plan of the second one.
(List<DrawPlan>, FramePlan) _clouds() {
  final g = GameSession(
    _slice,
    timeSeed: fixedTimeSeed,
    dt: 1 / 60,
    log: (_) {},
  )..controls.focused = true;
  g.bootDebugEntry(g.bootEpisodeSet, 'NewWorld', 'LogicSet( kAct, 3 );');
  const scene = 'adv_newWorld.scene';
  final source = RuntimeFrameSource(
    g.runtime,
    cameraView: () {
      final cam = g.scenes.scene(scene)!.camera!;
      final clip = cameraClipPlanes(g, cam);
      return CameraView(
        cam.name,
        cameraFov(g, cam),
        near: clip.near,
        far: clip.far,
      );
    },
    scene: scene,
    step: 1 / 60,
  );
  final builder = FrameBuilder(LookPasses(_slice)..shown = scene);
  while (g.runtime.time < 28) {
    g.tick(1 / 60);
  }
  builder.build(source);
  g.tick(1 / 60);
  final plan = builder.build(source)!;
  final main = plan.passes.whereType<RenderPassPlan>().firstWhere(
    (p) => p.name == 'main',
  );
  return (
    [
      for (final d in main.allDraws)
        if (d.label.startsWith('obj_cloudsNewWorld')) d,
    ],
    plan,
  );
}

final _slice = convertedSlice('ep105_male', season: 's1');

void main() {
  tearDown(() => PlayerMods.root = null);
  final skip = SliceOverlays.playable(_slice) ? false : 'no slice';

  test('the game keeps its clouds without the corrections', () {
    final (draws, _) = _clouds();
    expect(draws, isNotEmpty);
    expect(draws.any((d) => d.pixel!.startsWith(_soft)), isFalse);
  }, skip: skip);

  test('with the corrections each cloud has its shape and its place', () {
    final mods = Directory.systemTemp.createTempSync('mods');
    addTearDown(() => mods.deleteSync(recursive: true));
    PlayerMods.root = mods.path;
    final (draws, plan) = _clouds();
    expect(draws, isNotEmpty);
    for (final d in draws) {
      expect(d.pixel, startsWith(_soft), reason: d.label);
      expect(d.pixelResources.textures['cloud_shape'], isA<ConstantTexture>());
      // A draw that is kept from the first frame has this frame's block too.
      final block = plan.block(d.pixelResources.blocks['CloudSlab']!);
      expect(block.lengthInBytes, 4 * 4 * 6);
      expect(block.any((b) => b != 0), isTrue, reason: d.label);
    }
  }, skip: skip);
}
