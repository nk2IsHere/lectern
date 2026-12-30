@Tags(['slicedata'])
library;

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show CameraView;
import 'package:mcsm_vibrant_mod/mcsm_vibrant_mod.dart';
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:test/test.dart';

/// The shadow maps that a scene with the light of a look keeps.
void main() {
  tearDown(FrameLooks.clear);

  final ep102 = convertedSlice('ep102_male', season: 's1');

  test('a pose that holds for one frame does not draw the kept maps anew', () {
    FrameLooks.register(vibrantLook('../../mods/vibrant', data: 'none'));
    readLampsAtOnce = true;
    final g = GameSession(
      ep102,
      timeSeed: fixedTimeSeed,
      dt: 1 / 60,
      log: (_) {},
    )..controls.focused = true;
    g.bootDebugEntry(g.bootEpisodeSet, 'EllieCourtyard', null);
    String? shown() => firstDrawn3dScene(g.runtime.slice, [
      for (final s in g.scenes.active)
        (name: s.name, hidden: s.hidden, renderPriority: s.renderPriority),
    ]);
    CameraView? view() {
      final cam = g.scenes.scene(shown() ?? '')?.camera;
      if (cam == null) return null;
      final clip = cameraClipPlanes(g, cam);
      return CameraView(
        cam.name,
        cameraFov(g, cam),
        near: clip.near,
        far: clip.far,
      );
    }

    final source = RuntimeFrameSource(
      g.runtime,
      cameraView: view,
      step: 1 / 60,
    );
    final look = LookPasses(ep102)
      ..prefs = RenderPrefs.fromPrefs({FrameLooks.key: vibrantId});
    final builder = FrameBuilder(look);
    while (g.runtime.time < 12) {
      g.tick(1 / 60);
      source.scene = shown();
    }
    final drawn = <String, int>{};
    for (var i = 0; i < 100; i++) {
      // Every second frame has the poses of the one before.
      if (i.isEven) g.tick(1 / 60);
      source.scene = shown();
      look.shown = source.scene;
      final plan = builder.build(source)!;
      if (i < 40) continue;
      for (final p in plan.passes.whereType<RenderPassPlan>()) {
        final face = p.name.startsWith('lamps ')
            ? int.parse(p.name.substring(6))
            : null;
        final name = face == null
            ? p.name
            : face < 48
            ? 'lamps still'
            : 'lamps moving';
        drawn[name] = (drawn[name] ?? 0) + 1;
      }
    }
    // The layers of what moves are new in each frame. Those of what stands still
    // are drawn again now and then.
    expect(drawn['sun_moves'], 60);
    expect(drawn['sun_near'] ?? 0, lessThan(8));
    expect(drawn['sun_far'] ?? 0, lessThan(8));
    expect(drawn['lamps moving'], greaterThan(300));
    expect(drawn['lamps still'] ?? 0, lessThan(60));
  }, skip: SliceOverlays.playable(ep102) ? null : 'no slice at $ep102');
}
