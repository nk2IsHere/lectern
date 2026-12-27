@Tags(['slicedata'])
library;

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show CameraView;
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:test/test.dart';

/// The runner keeps the buffers of a pass that draws meshes by its name. Two
/// passes of one frame with the same name write over each other's counts and
/// the GPU then draws clusters that no cull wrote.
void main() {
  test(
    'each pass that draws meshes has a name of its own in a frame with '
    'the views of render textures',
    () {
      final slice = convertedSlice('ep102_male', season: 's1');
      readLampsAtOnce = true;
      final g = GameSession(
        slice,
        timeSeed: fixedTimeSeed,
        dt: 1 / 60,
        log: (_) {},
      )..controls.focused = true;
      g.bootDebugEntry(g.bootEpisodeSet, 'NextTimeOn', null);
      String? shown() => firstDrawn3dScene(g.runtime.slice, [
        for (final s in g.scenes.active)
          (name: s.name, hidden: s.hidden, renderPriority: s.renderPriority),
      ]);
      final source = RuntimeFrameSource(
        g.runtime,
        cameraView: () {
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
        step: 1 / 60,
      );
      final look = LookPasses(slice), builder = FrameBuilder(look);
      var views = 0;
      while (g.runtime.time < 40 && views == 0) {
        g.tick(1 / 60);
        source.scene = shown();
        look.shown = source.scene;
        if (g.runtime.time < 20 || g.frame % 30 != 0) continue;
        final passes = builder
            .build(source)!
            .passes
            .whereType<RenderPassPlan>()
            .where(
              (p) => p.allDraws.any((d) => d.geometry is DrawMeshGeometry),
            );
        final names = [for (final p in passes) p.name];
        views = names.where((n) => n.startsWith('rtt ')).length;
        if (views == 0) continue;
        expect(
          names.where((n) => n.startsWith('occlusion')),
          hasLength(greaterThan(1)),
        );
        expect(names.toSet(), hasLength(names.length), reason: '$names');
      }
      expect(views, greaterThan(1), reason: 'the scene draws its textures');
    },
    skip: SliceOverlays.playable(convertedSlice('ep102_male'))
        ? false
        : 'no slice',
  );
}
