@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart';
import 'package:test/test.dart';

import 'plain_game.dart';

/// The play screens' bindings read the hidden UI scenes and change nothing:
/// Ep201's opening frying pan card (ui_fryingPan, shown from 0.1 s to
/// 11.2 s of a new game) is in the UI model with its text and its black
/// fill, and the game's event log and agents' places are those of a game
/// without the UI mod.
void main() {
  registerUiMod();
  final game = Platform.environment['MCSM_GAME'] ?? mcsmPath('converted/game');
  final repo = mcsmRepo();
  final skip = !File('$game/ep201/metadata.yml').existsSync()
      ? 'no Ep201 in $game'
      : repo == null || !Directory('$repo/mods/ui').existsSync()
      ? 'no mods/ui in the repository'
      : false;

  test('the frying pan card binds and the game plays on unchanged', () {
    // A game folder of links to the live one, with the pointer to the mod.
    final modded = Directory.systemTemp.createTempSync('ui_play_');
    addTearDown(() => modded.deleteSync(recursive: true));
    for (final e in Directory(game).listSync()) {
      final name = e.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
      if (e is Directory) Link('${modded.path}/$name').createSync(e.path);
    }
    File('${modded.path}/ui.yml').writeAsStringSync('path: $repo/mods/ui\n');

    GameSession start(String slice) {
      final g = GameSession(slice, log: (_) {}, timeSeed: fixedTimeSeed);
      return g..bootEpisode(g.bootEpisodeSet, choices: 'A');
    }

    final plain = start('${plainGame(game, addTearDown).path}/ep201_male');
    final withUi = start('${modded.path}/ep201_male');
    expect(plain.prismUi, isNull);
    expect(withUi.prismUi, isNotNull);

    var shownTicks = 0;
    String? text;
    double? tint;
    for (var i = 0; i < 400; i++) {
      plain.tick();
      withUi.tick();
      // The player reads the bindings with each frame it extracts.
      final m = (withUi.prismUi!..update(withUi)).model;
      if (m.get('fryingPan', 'ui_fryingPan_fillBackground', 'shown') == true) {
        shownTicks++;
      }
      text ??= m.get('fryingPan', 'ui_fryingPan_text', 'text') as String?;
      tint ??=
          m.get('fryingPan', 'ui_fryingPan_fillBackground', 'tint') as double?;
      if (i % 50 == 49) {
        expect(
          withUi.runtime.log.lines.length,
          plain.runtime.log.lines.length,
          reason: 'event log at tick $i',
        );
        for (final a in plain.scenes.active.expand((s) => s.agents)) {
          final b = withUi.scenes.findAgentIn(a.name, a.scene.name);
          expect(b?.world.$1.toString(), a.world.$1.toString(), reason: a.name);
        }
      }
    }
    expect(
      [
        for (var i = 0; i < plain.runtime.log.lines.length; i++)
          plain.runtime.log.lines[i].toString(),
      ],
      [
        for (var i = 0; i < withUi.runtime.log.lines.length; i++)
          withUi.runtime.log.lines[i].toString(),
      ],
    );
    expect(shownTicks, greaterThan(200));
    expect(text, isNotEmpty);
    expect(tint, 0xFF000000);
  }, skip: skip);
}
