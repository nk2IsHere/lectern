@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart';
import 'package:prismarine_ui/prismarine_ui.dart';
import 'package:test/test.dart';

/// The pause menu of each season with the UI mod: Escape opens the screen
/// `pause` with the game's texts and prefs in the game's menu mode, a pref
/// takes its value at once and Resume Game closes the menu, also while it
/// still opens.
void main() {
  registerUiMod();
  final game = gameDir();
  final repo = mcsmRepo();

  /// A session of [episode] of [season] with the UI mod, a few seconds into
  /// its opening and with its window focused.
  GameSession session(String episode, String season) {
    final modded = Directory.systemTemp.createTempSync('ui_pause');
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

  Object? lua(GameSession g, String expr) {
    g.runMain('mcsmPauseValue = $expr');
    return g.lua.vm.globals.get('mcsmPauseValue');
  }

  bool inMenu(GameSession g) => lua(g, 'Game_GetMode() == eModeMenu') == true;

  void escape(GameSession g, [int frames = 90]) {
    g.post(InputEvent(0x1b, 0));
    g.post(InputEvent(0x1b, 1));
    ticks(g, frames);
  }

  void send(GameSession g, String item, String action, [Object? value]) =>
      g.prismUi!.post(UiEvent('pause', item, action, value));

  String? skipOf(String episode) => !Directory('$game/$episode').existsSync()
      ? 'no $episode in $game'
      : repo == null
      ? 'no repository found from the working directory'
      : null;

  for (final (episode, season) in [
    ('ep101_male', 's1'),
    ('ep201_male', 's2'),
  ]) {
    test("$season's pause menu is the screen pause", () {
      final g = session(episode, season);
      final m = g.prismUi!.model;
      expect(m.isOpen('pause'), isFalse);
      escape(g, 120);
      expect(inMenu(g), isTrue);
      expect(m.isOpen('pause'), isTrue);
      expect(m.get('pause', 'texts', 'label_resumegame'), 'Resume Game');
      expect(m.get('pause', 'prefs', 'Enable Subtitles'), isA<bool>());
      // No Lua menu is pushed.
      expect(lua(g, 'Menu_GetCurrentMenu() == nil'), isTrue);
      send(g, 'Subtitle Size', 'pref', 1.0);
      ticks(g, 2);
      expect(lua(g, 'GetPreferences()["Subtitle Size"]'), 1.0);
      expect(m.get('pause', 'prefs', 'Subtitle Size'), 1.0);
      send(g, 'menu', 'resume');
      ticks(g, 120);
      expect(m.isOpen('pause'), isFalse);
      expect(inMenu(g), isFalse);
    }, skip: skipOf(episode));

    test("$season's Resume Game while the menu opens closes it once open", () {
      final g = session(episode, season);
      final m = g.prismUi!.model;
      escape(g, 2);
      send(g, 'menu', 'resume');
      ticks(g, 180);
      expect(m.isOpen('pause'), isFalse);
      expect(inMenu(g), isFalse);
    }, skip: skipOf(episode));

    test("$season's Main Menu and Exit Game end the episode", () {
      final g = session(episode, season)..endAtMainMenu = true;
      escape(g, 120);
      send(g, 'menu', 'mainMenu');
      ticks(g, 120);
      expect(g.sliceEnded, isNotNull);
      final q = session(episode, season);
      escape(q, 120);
      send(q, 'menu', 'exit');
      ticks(q, 30);
      expect(q.sliceEnded, GameSession.sliceEndQuit);
    }, skip: skipOf(episode));

    test("$season's Escape still closes the menu by the game's own path", () {
      final g = session(episode, season);
      escape(g, 120);
      expect(g.prismUi!.model.isOpen('pause'), isTrue);
      escape(g, 120);
      expect(g.prismUi!.model.isOpen('pause'), isFalse);
      expect(inMenu(g), isFalse);
    }, skip: skipOf(episode));
  }
}

void ticks(GameSession g, int frames) {
  for (var i = 0; i < frames; i++) {
    g.tick(1 / 30);
    g.prismUi!.update(g);
  }
}
