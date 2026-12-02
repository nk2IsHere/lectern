@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_player/src/app/debug/game_info.dart';

final _slice =
    Platform.environment['MCSM_SLICE'] ??
    convertedSlice('adv_forestTreehouse', season: 's1');

/// The panel's live info: what the game is doing right now.
void main() {
  test(
    'info: scenes, playing chores, agents on stage, Lua threads, '
    'dialogs, input',
    () {
      final g = GameSession(_slice, log: (_) {}, timeSeed: fixedTimeSeed)
        ..boot()
        ..controls.focused = true;
      for (var i = 0; i < 90; i++) {
        g.tick(1 / 30);
      }
      final info = {for (final s in gameInfo(g)) s.title: s.lines};
      expect(
        info.keys,
        containsAll([
          'Scenes',
          'Chores',
          'Agents',
          'Scripts',
          'Dialogs',
          'Choices',
          'Facts',
          'Input',
        ]),
      );
      expect(info['Scenes'], contains(startsWith('adv_forestTreehouse.scene')));
      expect(
        info['Chores'],
        contains(contains('env_forestTreehouse_cs_treeHouse_1.chore')),
      );
      expect(info['Agents'], contains(startsWith('Jesse')));
      // Threads say where they are in the game's Lua.
      expect(info['Scripts'], isNotEmpty);
      expect(info['Scripts'], contains(contains('.lua:')));
      expect(info['Dialogs'], contains(startsWith('env_forestTreehouse.dlog')));
      expect(info['Input'], isNotEmpty);
      // The first timed choice (~25 s), by the line before it.
      for (var i = 90; i < 30 * 30; i++) {
        g.tick(1 / 30);
      }
      final later = {for (final s in gameInfo(g)) s.title: s.lines};
      expect(
        later['Choices'],
        contains(allOf(contains('→ silence (timer)'), contains('offered: '))),
      );
      // The new game's own LogicSet values, by name (symbols.json).
      expect(info['Facts'], contains('logic_game · logic_genderSFX = 1'));
    },
    skip: (overlayGameFile(_slice, 'manifest.json') != null)
        ? false
        : 'no slice',
  );
}
