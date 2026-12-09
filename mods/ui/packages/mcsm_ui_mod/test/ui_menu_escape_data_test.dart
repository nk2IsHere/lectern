@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart';
import 'package:test/test.dart';

/// Escape in the pause menu of each season with the UI mod's menu module.
/// Escape opens the pause menu in play, goes back one page from Gameplay and
/// from Settings, closes only the Main Menu popup and closes the menu from
/// the pause list.
void main() {
  registerUiMod();
  final game = gameDir();
  final repo = mcsmRepo();

  /// A session of [episode] of [season] with the UI mod, a few seconds into
  /// its opening and with its window focused.
  GameSession session(String episode, String season) {
    final modded = Directory.systemTemp.createTempSync('ui_menu_escape');
    addTearDown(() => modded.deleteSync(recursive: true));
    for (final name in {
      episode,
      ?gameDeclarations().overlayOf(episode)?.slice.name,
      season,
    }) {
      Link('${modded.path}/$name').createSync('$game/$name');
    }
    File('${modded.path}/ui.yml').writeAsStringSync('path: $repo/mods/ui\n');
    final g = GameSession('${modded.path}/$episode', timeSeed: fixedTimeSeed);
    bootStart(g, {'kind': 'episode'});
    g.controls.focused = true;
    ticks(g, 180);
    return g;
  }

  /// The page on top of the menus, empty outside the pause menu, and
  /// `popup` while a dialog box shows.
  String page(GameSession g) {
    g.runMain('''
      local menu = Menu_GetCurrentMenu()
      if rawget(_G, "DialogBox_IsActive") and DialogBox_IsActive() then
        mcsmEscapePage = "popup"
      elseif Game_GetMode() == eModeMenu and menu and menu.agent then
        mcsmEscapePage = AgentGetName(menu.agent)
      else
        mcsmEscapePage = ""
      end
    ''');
    return '${g.lua.vm.globals.get('mcsmEscapePage')}';
  }

  /// Presses and releases Escape and plays [frames] frames after it.
  void escape(GameSession g, [int frames = 90]) {
    g.post(InputEvent(0x1b, 0));
    g.post(InputEvent(0x1b, 1));
    ticks(g, frames);
  }

  /// Starts the game's global [name] as a thread and plays [frames] frames.
  void call(GameSession g, String name, [int frames = 90]) {
    g.runMain('ThreadStart($name)');
    ticks(g, frames);
  }

  String? skipOf(String episode) => !Directory('$game/$episode').existsSync()
      ? 'no $episode in $game'
      : repo == null
      ? 'no repository found from the working directory'
      : null;

  test("Escape goes back one page of S1's pause menu", () {
    final g = session('ep101_male', 's1');
    expect(page(g), '');
    escape(g, 120);
    expect(page(g), 'ui_menuPause');
    call(g, 'Menu_Options');
    expect(page(g), 'ui_menu_options');
    call(g, 'Menu_Gameplay');
    expect(page(g), 'ui_menuGameplay');
    escape(g);
    expect(page(g), 'ui_menu_options');
    escape(g);
    expect(page(g), 'ui_menuPause');
    call(g, 'Menu_Pause_ReturnToMainPopup');
    expect(page(g), 'ui_popup_reference');
    escape(g);
    expect(page(g), 'ui_menuPause');
    escape(g, 120);
    expect(page(g), '');
  }, skip: skipOf('ep101_male'));

  test("Escape goes back one page of S2's pause menu", () {
    final g = session('ep201_male', 's2');
    expect(page(g), '');
    escape(g, 120);
    expect(page(g), 'ui_menuPause');
    call(g, 'Menu_Options');
    expect(page(g), 'ui_menuSettings');
    call(g, 'Menu_Gameplay');
    expect(page(g), 'ui_menuSettingsGameplay');
    escape(g);
    expect(page(g), 'ui_menuSettings');
    escape(g);
    expect(page(g), 'ui_menuPause');
    call(g, 'Menu_Pause_ReturnToMainPopup');
    expect(page(g), 'popup');
    escape(g);
    expect(page(g), 'ui_menuPause');
    escape(g, 120);
    expect(page(g), '');
  }, skip: skipOf('ep201_male'));
}

void ticks(GameSession g, int frames) {
  for (var i = 0; i < frames; i++) {
    g.tick(1 / 30);
    g.prismUi!.update(g);
  }
}
