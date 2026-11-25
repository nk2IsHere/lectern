@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

final _slice =
    Platform.environment['MCSM_EP101_SLICE'] ??
    convertedSlice('ep101', season: 's1');
final _rowlessSlice =
    Platform.environment['MCSM_EP203_SLICE'] ??
    convertedSlice('ep203', season: 's2');

/// The shipped debug menu (DebugMenu.lua, Episode_Init's buttons): listed
/// from the game's own Lua, and a button pressed as DebugMenu_OnPressButton
/// does it (its command by DoString, Callback_DebugMenuLoadScript, then
/// LoadScript of its script).
void main() {
  test('the debug menu: Episode 1\'s buttons, and a press of one', () {
    final entries = GameSession(
      _slice,
      timeSeed: fixedTimeSeed,
    ).debugMenuEntries();
    expect(entries.where((e) => e.script == null).map((e) => e.text), [
      'Act 1',
      'Act 2',
      'Act 3',
    ]);
    final combat = entries.firstWhere((e) => e.text == 'Wilderness Combat');
    expect(combat.script, 'Wilderness');
    expect(combat.command, 'LogicSet( "1 - Told Reuben to Run", true );');
    expect(entries.where((e) => e.script != null), hasLength(23));

    // A store's prefs naming the menu as the current sub-project (left
    // there after a played episode's end) still list this slice's buttons.
    final other = GameSession(_slice, timeSeed: fixedTimeSeed);
    other.prefs.setLocal(symbolOfLua('Current SubProject'), 'String', 'Menu');
    expect(other.debugMenuEntries().map((e) => e.text), [
      for (final e in entries) e.text,
    ]);

    final g = GameSession(_slice, timeSeed: fixedTimeSeed)
      ..bootDebugEntry('Minecraft101', combat.script!, combat.command)
      ..controls.focused = true;
    for (var i = 0; i < 300; i++) {
      g.tick(1 / 30);
    }
    expect(g.currentScript, 'Wilderness.lua');
    String q(String e) => g.lua.sm.doString('return tostring($e)').first;
    // Wilderness() in debug: the button's flag starts the scene at
    // cs_combatBegins, then clears it.
    expect(q('LogicGet("1 - Told Reuben to Run")'), 'false');
    expect(
      g.runtime.log.lines.where(
        (l) =>
            l['type'] == 'chore_start' &&
            '${l['file']}'.contains('cs_combatBegins'),
      ),
      isNotEmpty,
    );
    expect(
      q('AgentGetProperty("logic_script", "Script - Previous")'),
      'DebugMenu',
    );
  }, skip: File('$_slice/manifest.json').existsSync() ? false : 'no slice');

  test(
    'the debug menu of S2: buttons without a row',
    () {
      // DebugMenu_AddButton(column, text, script, command) in S2's
      // DebugMenu.lua; read as S1's five arguments, every button's script was
      // its command and the buttons without one were dropped.
      final entries = GameSession(
        _rowlessSlice,
        timeSeed: fixedTimeSeed,
      ).debugMenuEntries();
      final maze = entries.firstWhere((e) => e.text == 'Prison Maze');
      expect(maze.script, 'PrisonMaze.lua');
      expect(maze.command, "LogicSet('bEnteredPrisonMaze', false)");
      final recap = entries.firstWhere((e) => e.text == 'Previously On');
      expect((recap.script, recap.command), ('PreviouslyOn.lua', null));
      expect(maze.row, recap.row + 1);
    },
    skip: File('$_rowlessSlice/manifest.json').existsSync()
        ? false
        : 'no slice',
  );
}
