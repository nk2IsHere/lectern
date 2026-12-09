@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show CameraView;
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:test/test.dart';

/// The recap from its debug start, its frames built as the player builds
/// them: `env_orderHallTreasureRoom_intro_cs_Enter_16` keys the sky's
/// `obj_skydomeSunA - Texture` (obj_skydomeSoluna's legacy texture key, the
/// runtime name of its material's `Material - Diffuse Texture`) from the sun
/// to the moon at 24.24 s, and the exe draws the moon over the town fair at
/// night from then on (formats/s2/materials.md "Legacy materials")
/// [ORACLE2 ep201 new game, the recap's town fair at night].
void main() {
  final slice =
      Platform.environment['MCSM_S2_EP201_SLICE'] ??
      convertedSlice('ep201_male', season: 's2');
  final skip = (overlayGameFile(slice, 'manifest.json') != null)
      ? false
      : 'no Ep201 slice at $slice';

  test('the recap\'s sky draws the moon once cs_Enter_16 keys it', () {
    final builder = EffectPasses(ShaderIndex.load(slice)!);
    late final GameSession g;
    g = GameSession(
      slice,
      log: (_) {},
      time: () => fixedTimeSeed + g.clock.floor(),
    );
    g.bootDebugEntry(g.bootEpisodeSet, 'PreviouslyOnMC201', null);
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

    String? shown() => firstDrawn3dScene(g.runtime.slice, [
      for (final s in g.scenes.active)
        (name: s.name, hidden: s.hidden, renderPriority: s.renderPriority),
    ]);
    final source = RuntimeFrameSource(
      g.runtime,
      cameraView: () =>
          g.runtime.camera.current ??
          switch (shown()) {
            final n? => view(n),
            null => null,
          },
      step: 0.0333333,
    );
    double? shot() {
      for (final c in g.runtime.engine.playing) {
        if (c.data.name.contains('cs_Enter_16')) return c.controller.time;
      }
      return null;
    }

    // The sky textures the Soluna's draws bind in a frame built now.
    Set<String> sky() {
      final plan = builder.build(source..scene = shown())!;
      return {
        for (final p in plan.passes.whereType<RenderPassPlan>())
          for (final d in p.draws)
            if (d.label.startsWith('obj_skydomeSoluna'))
              for (final t in d.pixelResources.textures.values)
                if (t is FileTexture && t.stem.startsWith('obj_skydome'))
                  t.stem,
      };
    }

    // Frames built from before the key (the shot before the town fair's),
    // so the builder holds the agent's keys from then when the chore
    // changes the key.
    for (var i = 0; i < 20000 && (shot() ?? 0) < 23.5; i++) {
      g.tick();
    }
    while ((shot() ?? 0) < 24.0) {
      g.tick();
      sky();
    }
    expect(sky(), isNot(contains('obj_skydomeMoonA')));
    while ((shot() ?? 0) < 24.6) {
      g.tick();
      sky();
    }
    expect(sky(), {'obj_skydomeMoonA'});
  }, skip: skip);
}
