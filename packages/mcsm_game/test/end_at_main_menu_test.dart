@Tags(['slicedata'])
library;

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

/// A run that the game-wide main menu started ends where the game returns
/// to its own main menu (the pause menu's Main Menu); any other run goes on
/// into the slice's menu as before.
void main() {
  final slice = convertedSlice('ep101_male');
  final skip =
      (overlayGameFile(slice, 'manifest.json') != null) ||
          (overlayGameFile(slice, 'metadata.yml') != null)
      ? false
      : 'no Ep101 at $slice';

  String? endAfterMainMenu({required bool mainMenu}) {
    final g = GameSession(slice, timeSeed: fixedTimeSeed);
    bootStart(g, {'kind': 'episode', if (mainMenu) 'mainMenu': true});
    for (var i = 0; i < 30; i++) {
      g.tick(1 / 30);
    }
    g.runMain('SubProject_Switch("Menu", "Menu_Main.lua")');
    for (var i = 0; i < 5; i++) {
      g.tick(1 / 30);
    }
    return g.sliceEnded;
  }

  test('the pause menu\'s Main Menu ends a run of the main menu', () {
    expect(endAfterMainMenu(mainMenu: true), 'Menu_Main.lua');
    expect(endAfterMainMenu(mainMenu: false), isNull);
  }, skip: skip);
}
