@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

/// Minecraft2.exe's idles move nothing (formats/s2/chores.md "Idles move
/// nothing"): in `cs_hiJack_10` nothing of the cutscene drives Jack's Mover
/// from his turn's end (20.2202 s) to his blocking's return (20.5044 s), and
/// his ArmsOut idles (the style idle chore at −600 and the walk animator's
/// `.anm` at −1000) both key an `absoluteNode` at the origin. The exe keeps
/// him at his place through the gap with both idles playing, frame by frame
/// as `test/fixtures/idles_move_nothing_oracle.json` holds [ORACLE2 ep201
/// Map Shop: research/2026-12-02/idles/jack_gap.txt, idles_fixture.py].
void main() {
  final slice =
      Platform.environment['MCSM_S2_EP201_SLICE'] ??
      convertedSlice('ep201', season: 's2');
  final skip = !(overlayGameFile(slice, 'manifest.json') != null)
      ? 'no Ep201 slice at $slice'
      : false;

  test('Jack keeps his place where his cutscene drives nothing', () {
    final oracle =
        (jsonDecode(
                  File(
                    'test/fixtures/idles_move_nothing_oracle.json',
                  ).readAsStringSync(),
                )
                as Map)['frames']
            as List;
    final g = GameSession(
      slice,
      log: (_) {},
      timeSeed: fixedTimeSeed,
      dt: 1 / 30,
    )..bootDebugEntry('Minecraft201', 'BeaconTownMapShop', null);
    for (var i = 0; i < 90; i++) {
      g.tick();
    }
    String lua(String c) => g.lua.sm.doString(c).join(' ');
    lua('AgentSetProperty("Jack", "Runtime: Visible", true)');
    for (var i = 0; i < 3; i++) {
      g.tick();
    }
    lua('S2T_C = ChorePlay("env_beaconTownMapShop_cs_hiJack_10.chore", 9900)');
    g.tick();
    g.tick();
    lua('ControllerSetTime(S2T_C, 19.9)');
    final idles = <String>{};
    var compared = 0;
    for (var i = 0; i < 24; i++) {
      g.tick();
      final t = double.parse(lua('return ControllerGetTime(S2T_C)'));
      if (t > 20.22 && t < 20.5) {
        final at = g.scenes.findAgent('Jack')!.world.$1;
        final want = oracle.cast<Map>().firstWhere(
          (f) => ((f['t'] as num) - t).abs() < 1e-3,
        );
        final pos = (want['pos'] as List).cast<num>();
        expect(want['hidden'], isFalse);
        expect(at.x, closeTo(pos[0], 0.001), reason: 'Jack x at $t');
        expect(at.y, closeTo(pos[1], 0.001), reason: 'Jack y at $t');
        expect(at.z, closeTo(pos[2], 0.001), reason: 'Jack z at $t');
        compared++;
        for (final l in g.runtime.engine.clipLayers) {
          if (l.agent == 'Jack' && l.controller.contribution > 0) {
            idles.add(l.anm);
          }
        }
        for (final inst in g.runtime.engine.playing) {
          if (inst.data.name == 'skM1_idle_jackArmsOut.chore') {
            idles.add(inst.data.name);
          }
        }
      }
    }
    expect(idles, {'skM1_idle_jackArmsOut.anm', 'skM1_idle_jackArmsOut.chore'});
    expect(compared, greaterThan(5));
  }, skip: skip);
}
