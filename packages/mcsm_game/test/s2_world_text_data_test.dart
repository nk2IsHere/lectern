@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show CameraView;
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:test/test.dart';

/// BeaconTown's opening credits from its debug start, the frame built as
/// the player builds it: the credits are WorldXYZ Text2 agents of the 3D
/// scene, which Minecraft2.exe draws in FX_PostColor's render pass after
/// its full-screen draw, tested against the scene's depth, the font pages
/// read through sRGB views (formats/s2/frame.md "3D scene texts")
/// [ORACLE2 ep201 BeaconTown opening credits, cs_radarTalk_1 4.533 s:
/// pass 68, eids 2863–2886].
void main() {
  final slice =
      Platform.environment['MCSM_S2_EP201_SLICE'] ??
      convertedSlice('ep201_male', season: 's2');
  final skip = (overlayGameFile(slice, 'scenes/adv_beaconTown.fscene') != null)
      ? false
      : 'no Ep201 slice with BeaconTown at $slice';

  test('the credits draw after FX_PostColor, depth-tested', () {
    final builder = EffectPasses(ShaderIndex.load(slice)!);
    late final GameSession g;
    g = GameSession(
      slice,
      log: (_) {},
      time: () => fixedTimeSeed + g.clock.floor(),
    );
    g.bootDebugEntry(g.bootEpisodeSet, 'BeaconTown', null);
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
      cameraView: () => switch (shown()) {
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
    double? chore() {
      for (final c in g.runtime.engine.playing) {
        if (c.data.name.contains('cs_radarTalk_1')) return c.controller.time;
      }
      return null;
    }

    // The intro's timed choice runs out on its own; "Telltale Games
    // presents" shows from 3.6 s of the chore.
    for (var i = 0; i < 40000 && (chore() ?? 0) < 4.5; i++) {
      g.tick();
    }
    expect(chore(), greaterThanOrEqualTo(4.5), reason: 'cs_radarTalk_1');
    final plan = builder.build(source..scene = shown())!;
    final pass = plan.passes.whereType<RenderPassPlan>().singleWhere(
      (p) => p.name == 'postColor',
    );
    final labels = [for (final d in pass.draws) d.label];
    expect(labels.first, 'postColor');
    final credits = [
      for (final d in pass.draws)
        if (d.label.startsWith('openingCredits01_telltalePresents ')) d,
    ];
    expect(credits, isNotEmpty, reason: '$labels');
    // Each page's shadows, then each page's glyphs.
    expect(credits.first.label, endsWith('shadows p0'));
    expect(credits.last.label, contains('glyphs'));
    expect(pass.depth, isNotNull, reason: 'the scene depth is bound');
    for (final d in credits) {
      expect(d.state.depthTest, isTrue, reason: d.label);
      expect(d.state.depthWrite, isFalse, reason: d.label);
      expect(d.state.depthFunc, 'greaterEqual', reason: d.label);
    }
  }, skip: skip);
}
