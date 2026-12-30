@Tags(['slicedata'])
library;

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show CameraView;
import 'package:mcsm_vibrant_mod/mcsm_vibrant_mod.dart';
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:test/test.dart';

/// The first frame's plan of Next Time On with the views of its render
/// textures, drawn with [prefs]. The amulet shows its characters in five panes.
FramePlan _planWithViews(Map<String, String> prefs) {
  readLampsAtOnce = true;
  final g = GameSession(
    _slice,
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
  final look = LookPasses(_slice)..prefs = RenderPrefs.fromPrefs(prefs);
  final builder = FrameBuilder(look);
  while (g.runtime.time < 40) {
    g.tick(1 / 60);
    source.scene = shown();
    look.shown = source.scene;
    if (g.runtime.time < 20 || g.frame % 30 != 0) continue;
    final plan = builder.build(source)!;
    if (plan.passes.any((p) => p.name.startsWith('rtt '))) return plan;
  }
  throw StateError('Next Time On drew no render texture');
}

final _slice = convertedSlice('ep102_male', season: 's1');

void main() {
  tearDown(FrameLooks.clear);
  final skip = SliceOverlays.playable(_slice) ? false : 'no slice';

  // The runner keeps the buffers of a pass that draws meshes by its name. Two
  // passes of one frame with the same name write over each other's counts and
  // the GPU then draws clusters that no cull wrote.
  test('each pass that draws meshes has a name of its own', () {
    final names = [
      for (final p in _planWithViews({}).passes.whereType<RenderPassPlan>())
        if (p.allDraws.any((d) => d.geometry is DrawMeshGeometry)) p.name,
    ];
    expect(
      names.where((n) => n.startsWith('occlusion')).length,
      greaterThan(1),
    );
    expect(names.toSet(), hasLength(names.length), reason: '$names');
  }, skip: skip);

  test(
    'a look leaves the panes that show the views as the game blends them',
    () {
      FrameLooks.register(vibrantLook('../../mods/vibrant', data: 'none'));
      final main = _planWithViews({
        FrameLooks.key: vibrantId,
      }).passes.whereType<RenderPassPlan>().firstWhere((p) => p.name == 'main');
      final panes = [
        for (final d in main.allDraws)
          if (d.label.startsWith('fx_medallionOrderReflections/')) d,
      ];
      expect(panes, isNotEmpty);
      expect(panes.every((d) => d.state.blends.first.enabled), isTrue);
    },
    skip: skip,
  );
}
