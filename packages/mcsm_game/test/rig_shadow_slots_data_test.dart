@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show CameraView;
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:test/test.dart';

/// Each cinematic rig draws its self-shadow into a slot's texture, the
/// slots given in the order the rigs' members are met, and a member's
/// main-pass draw reads its own rig's (formats/s2/lighting.md "Cinematic
/// rig shadows"). A rig coming into view moves the later rigs a slot on;
/// their members' draws, kept from the frame before, must follow.
void main() {
  final slice =
      Platform.environment['MCSM_S2_SLICE'] ??
      convertedSlice('adv_orderHallTreasureRoom201', season: 's2');
  final skip = !(overlayGameFile(slice, 'manifest.json') != null)
      ? 'no S2 slice at $slice'
      : false;

  test('a member reads its own rig\'s shadow while other rigs come and '
      'go', () {
    late final GameSession g;
    g = GameSession(
      slice,
      log: (_) {},
      time: () => fixedTimeSeed + g.clock.floor(),
    );
    g.bootDebugEntry(g.bootEpisodeSet, 'OrderHallTreasureRoom201', null);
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
    // To a shot of Jesse, Axel and Olivia, each under a rig of their own.
    for (var i = 0; i < 480; i++) {
      g.tick();
    }
    source.scene = _shown(g);
    final builder = EffectPasses(ShaderIndex.load(slice)!);

    // A few frames each time, so the draws are kept ones when the slots
    // move: a member standing still keeps its draws from frame to frame.
    Map<String, String> frames() {
      var rigs = const <String, String>{};
      for (var i = 0; i < 4; i++) {
        g.tick();
        rigs = _rigOf(builder.build(source)!);
      }
      return rigs;
    }

    final all = frames();
    expect(
      all.values.toSet(),
      containsAll(['cinShadow0', 'cinShadow1', 'cinShadow2']),
      reason: 'three rigs draw a self-shadow in the shot: $all',
    );
    // The second slot's rig leaves; each rig keeps its slot, so the third's
    // members go on reading their own rig's shadow in the third slot.
    final second = [
      for (final e in all.entries)
        if (e.value == 'cinShadow1') e.key,
    ];
    final third = all.entries.firstWhere((e) => e.value == 'cinShadow2').key;
    void hide(bool hidden) {
      for (final agent in second) {
        g.lua.sm.doString('AgentHide("$agent", $hidden)');
      }
    }

    hide(true);
    final without = frames();
    expect(without.keys.toSet().intersection(second.toSet()), isEmpty);
    expect(without[third], 'cinShadow2');
    // It comes back to its own slot, and the third keeps its.
    hide(false);
    final back = frames();
    expect(back.keys, containsAll(second));
    for (final agent in second) {
      expect(back[agent], 'cinShadow1', reason: agent);
    }
    expect(back[third], 'cinShadow2');
  }, skip: skip);
}

String? _shown(GameSession g) => firstDrawn3dScene(g.runtime.slice, [
  for (final s in g.scenes.active)
    (name: s.name, hidden: s.hidden, renderPriority: s.renderPriority),
]);

/// Each rig-shadowed agent's slot texture in [plan], checked on the way:
/// every main-pass draw of the agent reads the texture its rig's pass
/// (`cinShadow <k>`, into `cinShadow<k>`) drew the agent into.
Map<String, String> _rigOf(FramePlan plan) {
  final drawnInto = <String, String>{};
  for (final p in plan.passes.whereType<RenderPassPlan>()) {
    if (!p.name.startsWith('cinShadow ')) continue;
    final target = p.name.replaceFirst(' ', '');
    for (final d in p.draws) {
      drawnInto[d.label.split('/').first] = target;
    }
  }
  final main = plan.passes.whereType<RenderPassPlan>().firstWhere(
    (p) => p.name == 'main',
  );
  final lit = <String>{};
  for (final d in main.draws) {
    final agent = d.label.split('/').first;
    final own = drawnInto[agent];
    if (own == null) continue;
    final read = d.pixelResources.textures['Sampler_sEVSMShadow1'];
    if (read == null) continue;
    expect(
      (read as TargetTexture).target,
      own,
      reason: '${d.label} reads its own rig\'s shadow',
    );
    lit.add(own);
  }
  expect(
    lit,
    drawnInto.values.toSet(),
    reason: 'a member of every rig draws in the main pass',
  );
  return drawnInto;
}
