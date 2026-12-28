@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show CameraView;
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:test/test.dart';

/// The plan [time] seconds after the [script] of [slice] starts with [command].
FramePlan _plan(String slice, String script, String command, double time) {
  final g = GameSession(slice, timeSeed: fixedTimeSeed, log: (_) {})
    ..controls.focused = true;
  g.bootDebugEntry(g.bootEpisodeSet, script, command);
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
  while (g.clock < time) {
    g.tick();
  }
  return builder.build(source..scene = shown())!;
}

/// Turns Original Game Fixes on until the test ends.
void _correct() {
  final mods = Directory.systemTemp.createTempSync('mods');
  addTearDown(() => mods.deleteSync(recursive: true));
  PlayerMods.root = mods.path;
}

void main() {
  final slice = convertedSlice('ep201_male', season: 's2');
  tearDown(() => PlayerMods.root = null);

  group('the textures of the town', () {
    // The samplers with the mean of small texels and the hard edges of large
    // ones, which no texture of the game asks for.
    int tiles() => [
      for (final p in _plan(slice, 'BeaconTown', '', 2).passes)
        if (p is RenderPassPlan && p.name == 'main')
          for (final d in p.allDraws)
            for (final s in d.pixelResources.samplers.values)
              if (s.minLinear && !s.magLinear) s,
    ].length;

    test('have the filter of the game without the corrections', () {
      expect(tiles(), 0);
    });

    test('of blocks are smooth far away with the corrections', () {
      _correct();
      expect(tiles(), greaterThan(20));
    });
  }, skip: SliceOverlays.playable(slice) ? false : 'no slice');

  final ride = convertedSlice('ep202_male', season: 's2');
  group('the lamps of the entrance to the ride', () {
    // The lamps whose shadows the frame draws.
    int shadows() => _plan(
      ride,
      'WonderlandRideC',
      'LogicSet( "2 - Chose Lukas", true );',
      8.2,
    ).passes.where((p) => p.name.startsWith('localShadow ')).length;

    test('share the sixteen layers without the corrections', () {
      expect(shadows(), 16);
    });

    test('all have a shadow with the corrections', () {
      _correct();
      expect(shadows(), 19);
    });
  }, skip: SliceOverlays.playable(ride) ? false : 'no slice');
}
