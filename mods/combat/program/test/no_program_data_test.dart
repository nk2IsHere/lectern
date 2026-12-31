@Tags(['slicedata'])
library;

import 'package:combat_program/combat.dart' show combatMod, combatTable;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart';
import 'package:test/test.dart';

import 'places.dart';
import 'street.dart';

/// The mod is on and its program did not start, as in a debug build.
void main() {
  setUpAll(() {
    registerUiMod();
    GameExtensions.unregister(combatMod);
  });

  for (final (place, node) in [
    (wilderness, 'cs_combatBegins'),
    (horde, 'cs_fightSetup'),
    (town, 'cs_fightZombies'),
    (cave, 'cs_radarRuns'),
  ]) {
    test('the fights of ${place.script} are those of the game', () {
      errors.clear();
      final g = sessionIn(place, node, at: 4);
      while (g.clock < 25) {
        g.tick(1 / 60);
      }
      expect(errors, isEmpty);
      expect(g.lua.vm.globals.get(combatTable), isNull);
    }, skip: noPlace(place));
  }
}
