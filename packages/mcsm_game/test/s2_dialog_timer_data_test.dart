@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show CameraView, keyOf;
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:test/test.dart';

/// The treasure room's first timed choice from its debug start, its frame
/// built as the player builds it: DialogChoices.lua plays
/// `ui_dialog_timer.chore`, which grows the two masks over the bar's ends
/// (Render Axis Scale, the right one's x negative), and the bar shrinks
/// only because its fill (`Render After Post-Effects`) draws in the dialog
/// view's later render list, after the masks have written their depth and
/// after the texts, and the mirrored right mask culls front faces
/// (formats/s2/frame.md "UI scene views", formats/s2/shaders.md "Draw
/// states") [ORACLE2 first choice: eids 3285–3367].
void main() {
  final slice =
      Platform.environment['MCSM_S2_SLICE'] ??
      convertedSlice('adv_orderHallTreasureRoom201', season: 's2');
  final manifest = overlayGameFile(slice, 'manifest.json');
  final skip = manifest == null
      ? 'no S2 slice at $slice'
      : !manifest.readAsString().contains('ui_dialog.scene')
      ? 'the S2 slice lacks the added scenes (--add-scenes)'
      : false;

  test('the timer\'s fill draws after its masks, the right mask mirrored', () {
    final builder = EffectPasses(ShaderIndex.load(slice)!);
    late final GameSession g;
    g = GameSession(
      slice,
      log: (_) {},
      time: () => fixedTimeSeed + g.clock.floor(),
    );
    g.bootDebugEntry(g.bootEpisodeSet, 'OrderHallTreasureRoom201', null);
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

    List<({String name, bool hidden, int renderPriority})> scenes() => [
      for (final s in g.scenes.active)
        (name: s.name, hidden: s.hidden, renderPriority: s.renderPriority),
    ];
    String? shown() => firstDrawn3dScene(g.runtime.slice, scenes());
    final source = RuntimeFrameSource(
      g.runtime,
      cameraView: () =>
          g.runtime.camera.current ??
          switch (shown()) {
            final n? => view(n),
            null => null,
          },
      step: 0.0333333,
      uiScenes: () => uiSceneViews(g.runtime.slice, scenes(), view),
      textOf: (name) => switch (g.scenes.findAgent(name)) {
        final a? => g.textOf(a),
        null => null,
      },
    );

    // Two seconds into the timer's four: the masks cover part of the bar.
    double? timer() {
      for (final c in g.runtime.engine.playing) {
        if (c.data.name == 'ui_dialog_timer.chore') return c.controller.time;
      }
      return null;
    }

    for (var i = 0; i < 20000 && (timer() ?? 0) < 2; i++) {
      g.tick();
    }
    expect(timer(), greaterThanOrEqualTo(2), reason: 'the first choice');
    final scale = g
        .agentProps('ui_dialog_timerMask1')
        .get(keyOf('Render Axis Scale'))
        ?.value;
    expect((scale as List).first, greaterThan(4), reason: 'the masks grew');

    final plan = builder.build(source..scene = shown())!;
    // A draw that no effect takes is not drawn at all.
    expect(
      builder.warnings.where((w) => w.contains('no effect draws')),
      isEmpty,
    );
    final pass = plan.passes.whereType<RenderPassPlan>().singleWhere(
      (p) => p.name.startsWith('ui ') && p.name.endsWith(' cam_ui_dialog'),
    );
    final labels = [for (final d in pass.draws) d.label];
    int last(bool Function(String) f) => labels.lastIndexWhere(f);
    final masks = last((l) => l.startsWith('ui_dialog_timerMask'));
    final glyphs = last((l) => l.endsWith(' glyphs p0'));
    final background = last((l) => l.startsWith('ui_dialog_timerBackground/'));
    final fill = labels.indexWhere((l) => l.startsWith('ui_dialog_timerFill/'));
    expect(masks, isNot(-1), reason: '$labels');
    expect(glyphs, isNot(-1), reason: '$labels');
    expect(background, lessThan(masks), reason: '$labels');
    expect(fill, greaterThan(masks), reason: '$labels');
    expect(fill, greaterThan(glyphs), reason: '$labels');
    // The right mask's chore scales it by a negative x: mirrored, it culls
    // front faces, as the exe's render scale does, and so still draws.
    for (final d in pass.draws) {
      if (!d.label.startsWith('ui_dialog_timerMask')) continue;
      expect(d.state.depthWrite, isTrue, reason: d.label);
      final right = d.label.startsWith('ui_dialog_timerMask2');
      expect(d.state.cull, right ? 'front' : 'back', reason: d.label);
    }
  }, skip: skip);
}
