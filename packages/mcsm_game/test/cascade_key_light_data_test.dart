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

/// The key light's cascades (formats/s2/lighting.md "The key light's
/// cascades").
void main() {
  // They draw the casters of the key light that has them, not of the first
  // key light. Ep202's Wonderland Forest and Spire list the clouds'
  // unshadowed `light_CLD_dir` (group 7) before their shadowing moon or sun
  // key (groups 0 and 3): tested by the clouds' groups, no caster went
  // through, the cascades stayed empty and the key light lit everything,
  // the spire's whole interior.
  final ep202 =
      Platform.environment['MCSM_S2_EP202_SLICE'] ??
      convertedSlice('ep202', season: 's2');
  test(
    'the forest\'s cascades draw the moon key\'s casters',
    () {
      final (g, source) = _session(
        ep202,
        'WonderlandForest',
        'LogicSet( kAct, 2 );',
      );
      final builder = EffectPasses(ShaderIndex.load(ep202)!);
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
    },
    skip: (overlayGameFile(ep202, 'manifest.json') != null)
        ? false
        : 'no Ep202 slice at $ep202',
  );

  // A cascade's blurs take the cascade as BufferSimple's sIndex (its row of
  // the cascades buffer) and write the view of its own atlas layer. With
  // the key light off for the first frames the treasure room's prop lights
  // take the low layers and keep them, and the cascades come in later ones.
  final room =
      Platform.environment['MCSM_S2_SLICE'] ??
      convertedSlice('adv_orderHallTreasureRoom201', season: 's2');
  test(
    'the cascades\' blurs read their own row in any atlas layer',
    () {
      final (g, source) = _session(room, 'OrderHallTreasureRoom201', null);
      final builder = EffectPasses(ShaderIndex.load(room)!);
      FramePlan? frames(bool keyOn) {
        g.lua.sm.doString(
          'AgentSetProperty("light_ENV_D_KEY", "EnvLight - Enabled", $keyOn)',
        );
        FramePlan? plan;
        for (var i = 0; i < 3; i++) {
          g.tick();
          source.scene = _shown(g);
          plan = builder.build(source);
        }
        return plan;
      }

      for (var i = 0; i < 120; i++) {
        g.tick();
      }
      frames(false);
      final plan = frames(true)!;
      // Members count 4-byte scalars.
      final sIndex = builder.index.members[11]!['sIndex']!.offset * 4;
      final layers = <int, int>{};
      for (final d in plan.passes.whereType<DispatchPlan>()) {
        final m = RegExp(r'^cascadeBlur C(\d) \dV$').firstMatch(d.name);
        if (m == null) continue;
        final cascade = int.parse(m[1]!);
        final simple = d.resources.blocks['BufferSimple']!;
        expect(
          ByteData.sublistView(simple).getUint32(sIndex, Endian.little),
          cascade,
          reason: '${d.name} reads its own row',
        );
        layers[cascade] = (d.resources.storage['u0']! as ImageRef).layer;
      }
      expect(layers.keys, containsAll([0, 1, 2, 3]));
      expect(
        [for (final e in layers.entries) e.key != e.value].contains(true),
        isTrue,
        reason: 'a cascade in another layer than its index: $layers',
      );
    },
    skip: File('$room/manifest.json').existsSync()
        ? false
        : 'no S2 slice at $room',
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
