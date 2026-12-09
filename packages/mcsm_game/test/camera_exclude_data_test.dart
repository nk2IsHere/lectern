@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show CameraView;
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:test/test.dart';

/// A camera's `Exclude Agents` (formats/telltale/visual/materials.md
/// "Exclude Agents").
void main() {
  // The Admin Cabin's nav camera excludes the west wall's window panes
  // (obj_cabinWindowsAdminCabinB), 0.3 m in front of it: Minecraft2.exe
  // draws the inside through the wall; drawn, the panes are flat green
  // and yellow planes over it.
  final ep204 =
      Platform.environment['MCSM_S2_EP204_SLICE'] ??
      convertedSlice('ep204_male', season: 's2');
  test(
    "the cabin's nav camera leaves its excluded panes out of its view",
    () {
      final (g, source) = _session(
        ep204,
        'UnderneathAdminCabin',
        'LogicSet( kAct, 3 );',
      );
      final builder = EffectPasses(ShaderIndex.load(ep204)!);
      var placed = false, checked = 0;
      for (var i = 0; i < 3600 && checked == 0; i++) {
        g.tick();
        if (!placed) {
          // Jesse where the owner stood (the exe's moment cabin4), once
          // the scene walks.
          final mode = g.lua.sm.doString(
            'return Game_GetMode() ~= nil and Game_GetMode().name or ""',
          );
          if (mode.firstOrNull != 'Navigate') continue;
          g.lua.sm.doString(
            'AgentSetWorldPos(AgentFind("Jesse"), '
            'Vector(5.5186, 0.9706, -0.2601))',
          );
          placed = true;
          continue;
        }
        if (i % 15 != 14) continue;
        source.scene = _shown(g);
        if (source.camera?.agent != 'cam_nav_cabin') continue;
        final plan = builder.build(source);
        if (plan == null) continue;
        final labels = [
          for (final p in plan.passes.whereType<RenderPassPlan>())
            for (final d in p.allDraws) (p.name, d.label),
        ];
        // The other windows' agent draws: the panes are in the view.
        if (!labels.any(
          (l) => l.$2.startsWith('obj_cabinWindowsAdminCabin/'),
        )) {
          continue;
        }
        expect(
          labels.where((l) => l.$2.startsWith('obj_cabinWindowsAdminCabinB/')),
          isEmpty,
        );
        checked++;
      }
      expect(checked, isPositive, reason: 'a nav frame with the windows');
    },
    skip: (overlayGameFile(ep204, 'manifest.json') != null)
        ? false
        : 'no Ep204 slice at $ep204',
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
