@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show CameraView;
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:test/test.dart';

/// `Render 3D Alpha`'s depth pre-draw (formats/s2/frame.md "Render 3D
/// Alpha's depth pre-draw").
void main() {
  // A translucent batch of an agent with 3D Alpha draws its depth alone
  // (depth/prez, no colour) ahead of the agent's colour draws in the main
  // pass, so only its nearest surface shows: the spire's glass floor hid
  // the faces of the blocks under its top in Minecraft2.exe, where the
  // port drew them through it as a pale sliver.
  final ep202 =
      Platform.environment['MCSM_S2_EP202_SLICE'] ??
      convertedSlice('ep202_male', season: 's2');
  test(
    'the spire\'s 3D Alpha meshes draw their depth before their colour',
    () {
      final (g, source) = _session(
        ep202,
        'WonderlandSpire',
        'LogicSet( kAct, 3 );',
      );
      final builder = EffectPasses(ShaderIndex.load(ep202)!);
      // 3D Alpha agents of the spire with blended batches.
      const glass = {
        'adv_wonderlandSpire_meshesCCage',
        'adv_wonderlandSpire_meshesCDecor',
        'adv_wonderlandSpire_meshesCWater',
      };
      var checked = 0;
      for (var i = 0; i < 1800 && checked == 0; i++) {
        g.tick();
        if (i % 30 != 29) continue;
        source.scene = _shown(g);
        if (source.scene != 'adv_wonderlandSpire.scene') continue;
        final main = builder
            .build(source)
            ?.passes
            .whereType<RenderPassPlan>()
            .where((p) => p.name == 'main')
            .firstOrNull;
        if (main == null) continue;
        final draws = main.draws;
        for (var k = 0; k < draws.length; k++) {
          final d = draws[k];
          final agent = d.label.split('/').first;
          if (!glass.contains(agent) || !d.state.blends.first.enabled) {
            continue;
          }
          // The agent's pre-draws come first, at sub-index 0.
          final pre = draws.indexWhere(
            (p) => p.label == d.label && p.vertex.startsWith('depth/prez'),
          );
          expect(pre, isNonNegative, reason: '${d.label} has a pre-draw');
          expect(pre, lessThan(k), reason: '${d.label}: depth first');
          final s = draws[pre].state;
          expect(s.depthWrite, isTrue);
          expect(s.depthFunc, 'greaterEqual');
          expect([for (final b in s.blends) b.writeMask], [0, 0]);
          expect(d.state.depthWrite, isFalse);
          checked++;
        }
      }
      expect(checked, isPositive, reason: 'a 3D Alpha glass draw in view');
    },
    skip: (overlayGameFile(ep202, 'manifest.json') != null)
        ? false
        : 'no Ep202 slice at $ep202',
  );
}

/// A session of [slice] from its debug start [script], and its frames'
/// source.
(GameSession, RuntimeFrameSource) _session(
  String slice,
  String script,
  String? command,
) {
  late final GameSession g;
  g = GameSession(
    slice,
    log: (_) {},
    time: () => fixedTimeSeed + g.clock.floor(),
  );
  g.bootDebugEntry(g.bootEpisodeSet, script, command);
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
  return (g, source);
}

String? _shown(GameSession g) => firstDrawn3dScene(g.runtime.slice, [
  for (final s in g.scenes.active)
    (name: s.name, hidden: s.hidden, renderPriority: s.renderPriority),
]);
