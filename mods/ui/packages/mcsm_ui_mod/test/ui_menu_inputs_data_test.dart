@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart';
import 'package:test/test.dart';

/// The inputs of the pause menu that the game's own input maps bind in each
/// season, read by the menu module's inputs bindings with the pause menu
/// open. S1's maps press the selected button with the left click and a
/// pad's A and bind no key to it. S2's maps also press with Enter and Space.
void main() {
  registerUiMod();
  final game = gameDir();
  final repo = mcsmRepo();

  /// The model's codes of `menu`'s item `inputs` for [episode] of
  /// [season], with the pause menu open as the game's pause key opens it.
  Map<String, Set<int>> pauseInputs(String episode, String season) {
    final modded = Directory.systemTemp.createTempSync('ui_menu_inputs');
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
    for (var i = 0; i < 60; i++) {
      g.tick(1 / 30);
    }
    g.runMain('ThreadStart(Menu_Open)');
    for (var i = 0; i < 120; i++) {
      g.tick(1 / 30);
      g.prismUi!.update(g);
    }
    final m = g.prismUi!.model;
    expect(m.get('menu', 'ui_menuPause_background', 'shown'), isTrue);
    Set<int> codes(String key) => {
      for (final c in (m.get('menu', 'inputs', key)! as String).split(','))
        if (c.isNotEmpty) int.parse(c),
    };
    return {
      for (final k in ['press', 'back', 'sides']) k: codes(k),
    };
  }

  String? skipOf(String episode) => !Directory('$game/$episode').existsSync()
      ? 'no $episode in $game'
      : repo == null
      ? 'no repository found from the working directory'
      : null;

  test("S1's pause menu takes the click and A to press, no key", () {
    final i = pauseInputs('ep101_male', 's1');
    print('S1 pause menu inputs: $i');
    expect(i['press'], containsAll([0x330, 0x200]));
    expect(i['press'], isNot(contains(0x0d)));
    expect(i['press']!.where((c) => c < 0x100), isEmpty);
    expect(i['back'], containsAll([0x1b, 0x201]));
    expect(i['sides'], containsAll([0x25, 0x27, 0x20e, 0x20f]));
  }, skip: skipOf('ep101_male'));

  test("S2's pause menu takes Enter, Space, the click and A to press", () {
    final i = pauseInputs('ep201_male', 's2');
    print('S2 pause menu inputs: $i');
    expect(i['press'], containsAll([0x0d, 0x20, 0x330, 0x200]));
    expect(i['back'], containsAll([0x1b, 0x201]));
    expect(i['sides'], containsAll([0x25, 0x27, 0x20e, 0x20f]));
  }, skip: skipOf('ep201_male'));
}
