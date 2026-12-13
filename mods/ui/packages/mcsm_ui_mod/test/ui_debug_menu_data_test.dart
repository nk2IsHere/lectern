@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart';
import 'package:test/test.dart';

/// The shipped debug menu with the UI mod: in S1 the pad's Back and F1
/// leave `ui_debug` closed while the session's debug menu is off and open
/// it while it is on. A press closes an open menu either way. S2's never
/// opens.
void main() {
  registerUiMod();
  final game = gameDir();
  final repo = mcsmRepo();

  GameSession session(String episode, String season, {required bool allow}) {
    final modded = Directory.systemTemp.createTempSync('ui_debug_menu');
    addTearDown(() => modded.deleteSync(recursive: true));
    for (final name in {
      episode,
      ?gameDeclarations().overlayOf(episode)?.slice.name,
      season,
    }) {
      Link('${modded.path}/$name').createSync('$game/$name');
    }
    File('${modded.path}/ui.yml').writeAsStringSync('path: $repo/mods/ui\n');
    final g = GameSession('${modded.path}/$episode', timeSeed: fixedTimeSeed)
      ..debugMenuAllowed = allow;
    bootStart(g, {'kind': 'episode'});
    g.controls.focused = true;
    ticks(g, 180);
    return g;
  }

  bool debugOpen(GameSession g) {
    g.runMain('mcsmDebugOpen = SceneIsActive("ui_debug")');
    return g.lua.vm.globals.get('mcsmDebugOpen') == true;
  }

  // The pad's Back as the input map receives it (0x1109 → 0x206) and F1
  // [formats/telltale/engine-api/input.md] [LOCAL S1 UI.lua].
  const back = 0x206, f1 = 0x70;

  void press(GameSession g, int code) {
    g.post(InputEvent(code, 0));
    g.post(InputEvent(code, 1));
    ticks(g, 60);
  }

  String? skipOf(String episode) => !Directory('$game/$episode').existsSync()
      ? 'no $episode in $game'
      : repo == null
      ? 'no repository found from the working directory'
      : null;

  const s1 = 'ep101_male', s2 = 'ep201_male';
  test("S1's debug menu stays closed without developer options", () {
    final g = session(s1, 's1', allow: false);
    for (final code in [back, f1]) {
      press(g, code);
      expect(debugOpen(g), isFalse, reason: 'code $code');
    }
    // The developer options turned on in play open it at the next press.
    g.debugMenuAllowed = true;
    press(g, back);
    expect(debugOpen(g), isTrue);
    // Turned off while the menu is open, a press still closes it.
    g.debugMenuAllowed = false;
    press(g, back);
    expect(debugOpen(g), isFalse);
  }, skip: skipOf(s1));

  test("S1's debug menu opens with developer options", () {
    final g = session(s1, 's1', allow: true);
    press(g, f1);
    expect(debugOpen(g), isTrue);
  }, skip: skipOf(s1));

  // S2's install lacks the DebugMenu resource set, which IsDebugBuild asks
  // for [formats/s2/episodes.md] [LOCAL S2 Utilities.lua].
  test("S2's debug menu does not open, also with developer options", () {
    final g = session(s2, 's2', allow: true);
    g.runMain('mcsmDebugBuild = IsDebugBuild()');
    expect(g.lua.vm.globals.get('mcsmDebugBuild'), isFalse);
    press(g, back);
    expect(debugOpen(g), isFalse);
  }, skip: skipOf(s2));
}

void ticks(GameSession g, int frames) {
  for (var i = 0; i < frames; i++) {
    g.tick(1 / 30);
    g.prismUi!.update(g);
  }
}
