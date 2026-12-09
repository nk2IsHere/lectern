@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

/// A mirrored resource's absolute mover is mirrored after its targeted
/// blocking (formats/s2/chores.md "Mirrored movers"): in
/// `cs_petraIntro_3` Petra's mirrored one-step-forward clip takes over from
/// her agent resource's `absoluteNode` at 9.7541 s and goes on from where
/// that key left her, not from its mirror image 4.7 m away.
void main() {
  final slice =
      Platform.environment['MCSM_S2_EP201_SLICE'] ??
      convertedSlice('ep201_male', season: 's2');
  final skip = !(overlayGameFile(slice, 'manifest.json') != null)
      ? 'no Ep201 slice at $slice'
      : false;

  test('Petra steps on from her blocking key', () {
    final g = GameSession(slice, log: (_) {}, timeSeed: fixedTimeSeed)
      ..bootDebugEntry('Minecraft201', 'CaveWondersTunnels', null);
    for (var i = 0; i < 3; i++) {
      g.tick();
    }
    g.lua.sm.doString(
      'S2T_C = ChorePlay("env_caveWondersTunnels_cs_petraIntro_3.chore", 20000)',
    );
    double time() => double.parse(
      g.lua.sm
          .doString('return ControllerGetTime(S2T_C) or -1')
          .first
          .toString(),
    );
    final xs = <(double, double)>[];
    for (var i = 0; i < 2000 && time() < 10.2; i++) {
      g.tick();
      if (time() > 9.6) {
        xs.add((time(), g.scenes.findAgent('Petra')!.world.$1.x));
      }
    }
    expect(xs.first.$1, lessThan(9.7541));
    expect(xs.last.$1, greaterThan(9.7541));
    for (final (t, x) in xs) {
      expect(x, closeTo(-2.37, 0.05), reason: 'Petra at $t');
    }
  }, skip: skip);
}
