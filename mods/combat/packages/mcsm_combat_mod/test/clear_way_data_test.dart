@Tags(['slicedata'])
library;

import 'dart:typed_data';

import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:test/test.dart';

import 'calls.dart';

import 'frames.dart';
import 'horde.dart';

/// What the camera of a fight leaves out before the player.
void main() {
  setUpAll(registerHorde);

  Float32List rowsOf(FramePlan plan, DrawPlan d, String block) {
    final had = d.pixelResources.blocks[block]!;
    final all = plan.frameBlocks[had] ?? had;
    return all.buffer.asFloat32List(all.offsetInBytes, all.length ~/ 4);
  }

  Iterable<DrawPlan> drawsOf(FramePlan plan, String pass) sync* {
    for (final p in plan.passes.whereType<RenderPassPlan>()) {
      if (p.name == pass) yield* p.allDraws;
    }
  }

  /// The mark of the alpha test of each set that the lens sees.
  Map<String, double> cutsOf(FramePlan plan) => {
    for (final d in drawsOf(plan, 'main'))
      if (d.pixelResources.blocks.containsKey('ViewInfo'))
        d.label: rowsOf(plan, d, 'MaterialParams')[2],
  };

  test('the leaves before the player give way for the time of a fight', () {
    final g = inHorde();
    addTearDown(g.dispose);
    final kHearts = symbolOfLua('Health - Current');
    void run(double seconds) {
      for (var i = 0; i < seconds * 60; i++) {
        g.tick(1 / 60);
        if (fightOf(g) case final f?) {
          g.propsOf(f.player.live).set(kHearts, 10.0);
        }
      }
    }

    final f = fightOf(g)!;
    run(1);
    final plan = frameOf(g, hordeSlice), cuts = cutsOf(plan);
    final leaves = {
      for (final e in cuts.entries)
        if (e.value > 0 && e.key.contains('Foliage')) e.key: e.value,
    };
    expect(leaves, isNotEmpty);
    expect(leaves.values.toSet(), {2.0});
    // What the player and the others hold is cut out too, and stays whole.
    final held = [
      for (final e in cuts.entries)
        if (e.value > 0 && !e.key.contains('Foliage')) e.key,
    ];
    for (final n in held) {
      final a = g.scenes.findAgent(n.split('/').first)!;
      var figure = false;
      for (GameAgent? at = a; at != null; at = at.parent) {
        figure = figure || at.data.skeleton != null;
      }
      expect(cuts[n], figure ? 1 : anyOf(1, 2), reason: n);
    }
    // The way goes from the camera to the chest of the player.
    final view = rowsOf(plan, drawsOf(plan, 'main').first, 'ViewInfo');
    expect(view.length, 12);
    expect(view[7], closeTo(f.values.camera.clear, 1e-6));
    final c = f.follow;
    expect(view[4], closeTo(f.x - c.x, 0.05));
    expect(view[5], closeTo(f.y + 1.15 - c.y, 0.05));
    expect(-view[6], closeTo(f.z - c.z, 0.05));
    final depth = view[4] * view[0] + view[5] * view[1] + view[6] * view[2];
    expect(depth, greaterThan(1.5));
    // No leaf is on the first part of the way in the whole frame.
    expect(f.values.camera.clearNear, inExclusiveRange(0.4, 0.7));
    expect(view[8], closeTo(depth * f.values.camera.clearNear, 1e-4));
    expect(view[9], closeTo(view[8] / 5, 1e-4));
    // The depth ahead of the frame has the same holes.
    final ahead = [
      for (final d in drawsOf(plan, 'occlusion'))
        if (d.pixelResources.blocks.containsKey('TtPrepassInfo')) d,
    ];
    expect(ahead, isNotEmpty);
    for (final d in ahead) {
      expect(rowsOf(plan, d, 'TtPrepassInfo'), view, reason: d.label);
    }
    // The game's own camera has every leaf again.
    within(g, () => f.end(g));
    final after = frameOf(g, hordeSlice);
    expect(rowsOf(after, drawsOf(after, 'main').first, 'ViewInfo')[9], 0);
    expect(cutsOf(after).values.toSet(), isNot(contains(2.0)));
  }, skip: noHorde);
}
