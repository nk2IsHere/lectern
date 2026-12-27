@Tags(['slicedata'])
library;

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart';
import 'package:test/test.dart';

/// The end of an episode without the pages that ask to go online for the
/// stats.
void main() {
  setUpAll(registerUiMod);
  for (final (season, slice, script, episode, page, after) in const [
    (
      's1', 'ep101_male', 'NextTimeOn', 'Minecraft101', //
      'ui_popupSplash_popupOption1_button', 'ui_credits.scene',
    ),
    (
      's2', 'ep202_male', 'OrderHallTreasureRoom', 'Minecraft202', //
      'ui_stats_statsDescription', 'ui_creditsClosing.scene',
    ),
  ]) {
    final dir = convertedSlice(slice, season: season);
    test('$season goes on to its credits without the offline page', () {
      final g = GameSession(
        dir,
        timeSeed: fixedTimeSeed,
        dt: 1 / 30,
        log: (_) {},
      )..controls.focused = true;
      g.bootDebugEntry(g.bootEpisodeSet, script, null);
      while (g.runtime.time < 3) {
        g.tick();
      }
      g.lua.sm.doString(
        'require("Menu_EndEpisode.lua") '
        'ThreadStart(function() Menu_EndEpisode("$episode") end)',
      );
      final from = g.runtime.time;
      while (g.runtime.time - from < 8) {
        g.tick();
        final a = g.scenes.findAgent(page);
        expect(a == null || a.hidden || a.scene.hidden, isTrue);
      }
      expect(g.scenes.scene(after)?.hidden, isFalse);
    }, skip: SliceOverlays.playable(dir) ? false : 'no slice');
  }
}
