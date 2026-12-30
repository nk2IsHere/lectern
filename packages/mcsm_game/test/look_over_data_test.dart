@Tags(['slicedata'])
library;

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show CameraView;
import 'package:mcsm_vibrant_mod/mcsm_vibrant_mod.dart';
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:test/test.dart';

/// The glass and the metals that a look draws over the opaque sets of real
/// scenes.
void main() {
  tearDown(FrameLooks.clear);

  /// The plan of the debug scene [script] of [slice] after [at] seconds.
  FramePlan plan(String slice, String script, double at, {String? command}) {
    FrameLooks.register(vibrantLook('../../mods/vibrant', data: 'none'));
    readLampsAtOnce = true;
    final g = GameSession(
      slice,
      timeSeed: fixedTimeSeed,
      dt: 1 / 60,
      log: (_) {},
    )..controls.focused = true;
    g.bootDebugEntry(g.bootEpisodeSet, script, command);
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

    while (g.runtime.time < at) {
      g.tick(1 / 60);
    }
    final source = RuntimeFrameSource(g.runtime, cameraView: view, step: 1 / 60)
      ..scene = shown();
    final builder = FrameBuilder(
      LookPasses(slice)
        ..prefs = RenderPrefs.fromPrefs({FrameLooks.key: vibrantId}),
    );
    builder.look.shown = source.scene;
    return builder.build(source)!;
  }

  List<DrawPlan> drawsOf(FramePlan plan, String pass) => [
    for (final p in plan.passes)
      if (p is RenderPassPlan && p.name == pass) ...p.allDraws,
  ];

  final ep101 = convertedSlice('ep101_male', season: 's1');
  final ep102 = convertedSlice('ep102_male', season: 's1');
  String? skipOf(String s) =>
      SliceOverlays.playable(s) ? null : 'no slice at $s';
  const over = 'mesh/mesh_sunlit_over';

  test('the panes behind others draw ahead of the nearest ones', () {
    final frame = plan(ep101, 'TownFair', 2, command: 'LogicSet( kAct, 2 );');
    final draws = drawsOf(frame, 'main_over');
    final glass = [
      for (final (i, d) in draws.indexed)
        if (d.pixel == '$over.KIND_1.frag') i,
    ];
    expect(glass, isNotEmpty);
    for (final i in glass) {
      expect(draws[i - 1].pixel, '$over.KIND_3.frag');
      expect(draws[i - 1].label, '${draws[i].label} behind');
      expect(draws[i].pixelResources.textures, contains('over_panes'));
    }
    expect(
      [for (final d in drawsOf(frame, 'over_panes')) d.label],
      [for (final i in glass) '${draws[i].label} depth'],
    );
    final names = [for (final p in frame.passes) p.name];
    expect(names.indexOf('over_panes'), lessThan(names.indexOf('main_over')));
  }, skip: skipOf(ep101));

  test('a gold door without a light map mirrors the scene', () {
    final frame = plan(ep102, 'SorenCourtyard', 3);
    final mirrors = [
      for (final d in drawsOf(frame, 'main_over'))
        if (d.pixel == '$over.KIND_2.frag') d.label,
    ];
    expect(mirrors, contains(startsWith('obj_doorSorenCourtyard')));
  }, skip: skipOf(ep102));
}
