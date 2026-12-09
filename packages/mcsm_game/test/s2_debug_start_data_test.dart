@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

/// A debug start's previous season (formats/s2/new-game.md "A debug
/// start"): the slot holds the save file creator's Start Now copy of
/// exampleGameSave39 and its choices are in the logic before the button's
/// script runs, as the exe harness's debug start has them (the order hall's
/// armour stand plays Magnus).
void main() {
  final slice =
      Platform.environment['MCSM_S2_EP201_SLICE'] ??
      convertedSlice('ep201_male', season: 's2');
  final skip = !(overlayGameFile(slice, 'manifest.json') != null)
      ? 'no Ep201 slice at $slice'
      : false;

  test('the slot holds Start Now\'s S1 choices and the logic has them', () {
    final g = GameSession(slice, log: (_) {}, timeSeed: fixedTimeSeed)
      ..bootDebugEntry('Minecraft201', 'OrderHallTreasureRoomNight201', null);
    for (var i = 0; i < 3; i++) {
      g.tick();
    }
    final out = g.lua.sm.doString('''
      local n = EventLog_GetLogName()
      local q = QueryEventLog(n, {{tag = "Previous Game Data Begin"}})
      local e = QueryEventLog(n, {{tag = "Executing Dialog Node"}})
      return tostring(q and #q), tostring((e and #e or 0) > 0),
        tostring(LogicGet("Episode 103 - Chose Magnus")),
        tostring(LogicGet("Episode 105 - Demolished Ivor's House")),
        tostring(LogicGet("Episode 101 - Build Choice String"))
    ''');
    // [ORACLE2 ep201 Order Hall Treasure Room: true, false, nil]
    expect(out, ['1', 'true', 'true', 'false', 'nil']);
  }, skip: skip);
}
