@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show CameraView;
import 'package:test/test.dart';

/// The key light's cascades draw the casters of the key light that has
/// them, not of the first key light (formats/s2/lighting.md "The key
/// light's cascades"). Ep202's Wonderland Forest and Spire list the
/// clouds' unshadowed `light_CLD_dir` (group 7) before their shadowing
/// moon or sun key (groups 0 and 3): tested by the clouds' groups, no
/// caster went through, the cascades stayed empty and the key light lit
/// everything, the spire's whole interior.
void main() {
  final slice =
      Platform.environment['MCSM_S2_EP202_SLICE'] ??
      mcsmPath('converted/s2/slices/ep202');
  final skip = File('$slice/manifest.json').existsSync()
      ? false
      : 'no Ep202 slice at $slice';

  test('the forest\'s cascades draw the moon key\'s casters', () {
    late final GameSession g;
    g = GameSession(
      slice,
      log: (_) {},
      time: () => fixedTimeSeed + g.clock.floor(),
    );
    g.bootDebugEntry(
      g.bootEpisodeSet,
      'WonderlandForest',
      'LogicSet( kAct, 2 );',
    );
    g.controls.focused = true;
    final source = RuntimeFrameSource(
      g.runtime,
      cameraView: () {
        final now = g.runtime.camera.current;
        if (now != null) return now;
        final cam = g.scenes.scene(_shown(g) ?? '')?.camera;
        if (cam == null) return null;
        final clip = cameraClipPlanes(g, cam);
        return CameraView(
          cam.name,
          cameraFov(g, cam),
          near: clip.near,
          far: clip.far,
        );
      },
      step: 0.0333333,
    );
    // The scene's first shots, until the cascades draw.
    final builder = FrameBuilder(ShaderIndex.load(slice)!);
    RenderPassPlan? casters;
    for (var i = 0; i < 1800 && casters == null; i++) {
      g.tick();
      if (i % 30 != 29) continue;
      source.scene = _shown(g);
      if (source.scene != 'adv_wonderlandForest.scene') continue;
      casters = builder
          .build(source)
          ?.passes
          .whereType<RenderPassPlan>()
          .where((p) => p.name == 'cascadeShadows')
          .firstOrNull;
    }
    expect(casters, isNotNull, reason: 'the moon key draws cascades');
    expect(casters!.draws, isNotEmpty);
  }, skip: skip);
}

String? _shown(GameSession g) => firstDrawn3dScene(g.runtime.slice, [
  for (final s in g.scenes.active)
    (name: s.name, hidden: s.hidden, renderPriority: s.renderPriority),
]);
