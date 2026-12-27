@Tags(['slicedata'])
library;

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

/// A transient key that a cut of a chore registers holds until the chore goes,
/// also while the cut gives nothing. The agent then takes its Location Info.
void main() {
  final slice = convertedSlice('ep101_male', season: 's1');

  test("Axel's bottle stands at its Location Info after the chore "
      '[ORACLE ep101 Backstage cs_fancyPotion_7]', () {
    const bottle = 'obj_bottleIvorBad';
    final g = GameSession(
      slice,
      timeSeed: fixedTimeSeed,
      dt: 1 / 30,
      log: (_) {},
    )..controls.focused = true;
    g.bootDebugEntry(g.bootEpisodeSet, 'TownFairHallBackstage', null);
    while (g.runtime.time < 3) {
      g.tick();
    }
    void at(double x, double y, double z) {
      final w = g.runtime.world.worldOf(bottle).storage;
      expect(w[12], closeTo(x, 1e-3));
      expect(w[13], closeTo(y, 1e-3));
      expect(w[14], closeTo(z, 1e-3));
    }

    g.lua.sm.doString('''
      zzChore = ChorePlay("env_townFairHallBackstage_cs_fancyPotion_7.chore", 200)
      ControllerSetTime(zzChore, 10)
    ''');
    g
      ..tick()
      ..tick();
    at(-19.574, 1.002, 0.282);
    for (var i = 0; i < 45; i++) {
      g.tick();
    }
    at(-19.217, 1.002, 0.044);
  }, skip: SliceOverlays.playable(slice) ? false : 'no slice');
}
