@Tags(['slicedata'])
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show CameraView;
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:test/test.dart';

/// The tunnels' dust from the Cave Wonders Tunnels debug start, built every
/// frame as the player builds it, against the exe's draw of the same
/// moment: one bucket of the dust emitters (153 particles there; where a
/// particle lands is chance), drawn in the main pass's blended list with
/// Particle `s1000 d0`, four 60-byte vertices a particle, blended source
/// alpha over inverse with alpha zeroed, the glow target masked, depth
/// tested greater-equal without writing, no culling (formats/s2/
/// particles.md) [ORACLE2 ep201 Cave Wonders Tunnels, cs_wheresPetra_1
/// 6.933 s: tag pt-mine, eid 3201].
void main() {
  final slice =
      Platform.environment['MCSM_S2_EP201_SLICE'] ??
      convertedSlice('ep201_male', season: 's2');
  final skip =
      (overlayGameFile(slice, 'scenes/adv_caveWondersTunnels.fscene') != null)
      ? false
      : 'no Ep201 slice with the tunnels at $slice';

  test('the tunnels\' dust draws as the exe\'s', () {
    final builder = EffectPasses(ShaderIndex.load(slice)!);
    late final GameSession g;
    g = GameSession(
      slice,
      log: (_) {},
      time: () => fixedTimeSeed + g.clock.floor(),
    );
    g.bootDebugEntry(g.bootEpisodeSet, 'CaveWondersTunnels', null);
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
      cameraView: () => g.runtime.camera.current ?? view(shown() ?? ''),
      step: 0.0333333,
    );
    double? chore() {
      for (final c in g.runtime.engine.playing) {
        if (c.data.name.contains('cs_wheresPetra_1')) {
          return c.controller.time;
        }
      }
      return null;
    }

    FramePlan? plan;
    for (var i = 0; i < 20000 && (chore() ?? 0) < 6.9333 - 1e-4; i++) {
      g.tick();
      plan = builder.build(source..scene = shown());
    }
    expect(chore(), greaterThanOrEqualTo(6.9333 - 1e-4));
    final main = plan!.passes.whereType<RenderPassPlan>().firstWhere(
      (p) => p.name == 'main',
    );
    final dust = main.draws.where((d) => d.label.contains('fx_dustFloat'));
    expect(dust, hasLength(1));
    final d = dust.single;
    // The exe's key s1000 d0, the vertex textures alone, is the app's
    // particle effect with VERTEX_TEXTURE (constant 7) on.
    expect(d.vertex, 'particle/particle.vert');
    expect(d.pixel, 'particle/particle.frag');
    expect(d.constants, [0, 0, 0, 0, 0, 0, 0, 1, 0, 0]);
    final g0 = d.geometry as InlineGeometry;
    expect(g0.stride, 60);
    // The particles' vertices are the frame's bytes of the draw's role.
    final bytes = g0.byRole ? plan.frameBlocks[g0.bytes]! : g0.bytes;
    final n = bytes.length ~/ 240;
    expect(n, inInclusiveRange(120, 180), reason: 'the exe drew 153');
    expect(g0.countIn(plan.frameBlocks), n * 6);
    // Four vertices a particle, the same but for the corner.
    final f = ByteData.sublistView(bytes);
    for (var v = 1; v < 4; v++) {
      for (var i = 0; i < 12; i++) {
        expect(f.getFloat32(v * 60 + i * 4), f.getFloat32(i * 4));
      }
    }
    expect(d.state.cull, 'none');
    expect(d.state.depthWrite, isFalse);
    expect(d.state.depthFunc, 'greaterEqual');
    expect(d.state.blends[0].color, ['srcAlpha', 'invSrcAlpha', 'add']);
    expect(d.state.blends[0].alpha, ['zero', 'zero', 'add']);
    expect(d.state.blends[1].writeMask, 0);
    // After every blended mesh of its layer but those in front of the
    // camera's plane (the exe's last draw there is a mesh).
    expect(main.draws.indexOf(d), greaterThan(main.draws.length - 5));
  }, skip: skip);
}
