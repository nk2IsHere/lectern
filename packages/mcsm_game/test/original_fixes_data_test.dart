@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show CameraView;
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:test/test.dart';

/// The draws of the main pass of [scene] with their plan, [time] seconds after
/// its [script] starts with [command]. The builder has made the frame before
/// too. [pose] is Lua that runs ahead of both and [slice] another episode's
/// slice.
(List<DrawPlan>, FramePlan) _main(
  String scene,
  String script,
  String command,
  double time, {
  String pose = '',
  String? slice,
}) {
  final from = slice ?? _slice;
  final g = GameSession(from, timeSeed: fixedTimeSeed, dt: 1 / 60, log: (_) {})
    ..controls.focused = true;
  g.bootDebugEntry(g.bootEpisodeSet, script, command);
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
  final builder = FrameBuilder(LookPasses(from)..shown = scene);
  while (g.runtime.time < time) {
    g.tick(1 / 60);
  }
  g.runMain(pose);
  builder.build(source);
  g.tick(1 / 60);
  g.runMain(pose);
  final plan = builder.build(source)!;
  final main = plan.passes.whereType<RenderPassPlan>().firstWhere(
    (p) => p.name == 'main',
  );
  return (main.allDraws.toList(), plan);
}

/// The draws of the agents whose names start with [name].
List<DrawPlan> _of(List<DrawPlan> draws, String name) => [
  for (final d in draws)
    if (d.label.startsWith(name)) d,
];

/// [count] floats of the surface's values of [draw] from the float [first].
List<double> _params(FramePlan plan, DrawPlan draw, int first, int count) {
  final block = plan.block(draw.pixelResources.blocks['MaterialParams']!);
  return block.buffer.asFloat32List(block.offsetInBytes + first * 4, count);
}

/// Turns Original Game Fixes on until the test ends.
void _correct() {
  final mods = Directory.systemTemp.createTempSync('mods');
  addTearDown(() => mods.deleteSync(recursive: true));
  PlayerMods.root = mods.path;
}

final _slice = convertedSlice('ep105_male', season: 's1');

void main() {
  tearDown(() => PlayerMods.root = null);
  final skip = SliceOverlays.playable(_slice) ? false : 'no slice';

  group('the clouds of the free fall', () {
    const soft = 'mesh/mesh_cloud_soft';
    (List<DrawPlan>, FramePlan) clouds() {
      final (draws, plan) = _main(
        'adv_newWorld.scene',
        'NewWorld',
        'LogicSet( kAct, 3 );',
        28,
      );
      return (_of(draws, 'obj_cloudsNewWorld'), plan);
    }

    test('stay as the game draws them without the corrections', () {
      final (draws, _) = clouds();
      expect(draws, isNotEmpty);
      expect(draws.any((d) => d.pixel!.startsWith(soft)), isFalse);
    });

    test('have their shape and their place with the corrections', () {
      _correct();
      final (draws, plan) = clouds();
      expect(draws, isNotEmpty);
      for (final d in draws) {
        expect(d.pixel, startsWith(soft), reason: d.label);
        expect(
          d.pixelResources.textures['cloud_shape'],
          isA<ConstantTexture>(),
        );
        // A draw that is kept from the first frame has this frame's block too.
        final block = plan.block(d.pixelResources.blocks['CloudSlab']!);
        expect(block.lengthInBytes, 4 * 4 * 6);
        expect(block.any((b) => b != 0), isTrue, reason: d.label);
      }
    });
  }, skip: skip);

  group('the shaft of sunlight in the fortress', () {
    // The camera stands beside the shaft and looks at it.
    List<DrawPlan> shafts() => _of(
      _main(
        'adv_jungleFortress.scene',
        'JungleFortress',
        '',
        1,
        pose: '''
local camera = AgentGetName(SceneGetCamera(SceneGetBottomScene()))
local shaft = AgentGetWorldPos('obj_sunbeamJungleFortressA')
AgentSetWorldPos(camera, shaft + Vector(0, -2, 7))
AgentSetWorldRot(camera, Vector(-16, 180, 0))''',
      ).$1,
      'obj_sunbeamJungleFortressA',
    );

    test('adds all its faces without the corrections', () {
      final draw = shafts().single;
      expect((draw.state.stencil, draw.stencilRef), (null, 0));
    });

    test('lights a pixel once with the corrections', () {
      _correct();
      final draw = shafts().single, stencil = draw.state.stencil!;
      expect((stencil.func, stencil.passOp), ('notEqual', 'replace'));
      expect(draw.stencilRef, greaterThan(0));
    });
  }, skip: skip);

  final badlands = convertedSlice('ep107_male', season: 's1');
  group('the outline of a zombie', () {
    // The metres of the hull behind its mesh, the least and the most.
    List<double> push() {
      final (draws, plan) = _main(
        'adv_badlandsTownExcavated.scene',
        'BadlandsTownExcavated',
        '',
        1,
        pose: "AgentSetProperty('ZombieJesse', 'Render Toon Outline', true)",
        slice: badlands,
      );
      final hull = _of(
        draws,
        'ZombieJesse/',
      ).firstWhere((d) => d.vertex.startsWith('mesh/outline_hull'));
      return _params(plan, hull, 2, 2);
    }

    test('is as far behind as in the game without the corrections', () {
      expect(push(), [0, 0]);
    });

    test('stays close to the zombie with the corrections', () {
      _correct();
      expect(push(), [closeTo(0.04, 1e-6), closeTo(0.3, 1e-6)]);
    });
  }, skip: SliceOverlays.playable(badlands) ? false : 'no slice');

  final mansion = convertedSlice('ep106_male', season: 's1');
  group('the panes of the kitchen window', () {
    List<(String, List<double>)> panes() {
      final (draws, plan) = _main(
        'adv_creepyMansionExterior.scene',
        'CreepyMansionExterior',
        '',
        1,
        pose: '''
local camera = AgentGetName(SceneGetCamera(SceneGetBottomScene()))
local pane = AgentGetWorldPos('obj_glassWindowSingleA')
AgentSetWorldPos(camera, pane + Vector(0, 1, 5))
AgentSetWorldRot(camera, Vector(10, 180, 0))''',
        slice: mansion,
      );
      return [
        for (final d in _of(draws, 'obj_glassWindowSingle'))
          (d.vertex, _params(plan, d, 38 * 4, 4)),
      ];
    }

    test('draw as boxes without the corrections', () {
      final draws = panes();
      expect(draws, isNotEmpty);
      for (final (vertex, _) in draws) {
        expect(vertex, isNot(startsWith('mesh/mesh_thin_box')));
      }
    });

    test('draw without their rims with the corrections', () {
      _correct();
      final draws = panes();
      expect(draws, isNotEmpty);
      for (final (vertex, side) in draws) {
        expect(vertex, startsWith('mesh/mesh_thin_box'));
        expect(side, [0, 0, 1, 0]);
      }
    });
  }, skip: SliceOverlays.playable(mansion) ? false : 'no slice');

  group('the textures of the desert', () {
    // How the draws read their first texture, those of blocks and the others.
    (Set<(bool, bool)>, Set<(bool, bool)>) filters() {
      final (draws, _) = _main(
        'adv_badlandsOutskirts.scene',
        'BadlandsOutskirts',
        '',
        6,
        slice: badlands,
      );
      final tiles = <(bool, bool)>{}, others = <(bool, bool)>{};
      for (final d in draws) {
        final texture = d.pixelResources.textures['diffuse_map'];
        final sampler = d.pixelResources.samplers[0];
        if (texture is! FileTexture || sampler == null) continue;
        (isBlockTile(texture.stem) ? tiles : others).add((
          sampler.minLinear,
          sampler.magLinear,
        ));
      }
      return (tiles, others);
    }

    const nearest = (false, false), smoothFar = (true, false);

    test('have the nearest texel without the corrections', () {
      final (tiles, others) = filters();
      expect(tiles, {nearest});
      expect(others, {nearest});
    });

    test('of blocks are smooth far away with the corrections', () {
      _correct();
      final (tiles, others) = filters();
      expect(tiles, {smoothFar});
      expect(others, {nearest});
    });
  }, skip: SliceOverlays.playable(badlands) ? false : 'no slice');
}
