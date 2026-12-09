@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart';
import 'package:test/test.dart';

import 'plain_game.dart';

/// Ep203's recap through a game folder whose stack holds the repository's
/// UI mod: the screen `present` mirrors ui_previouslyOn agent by agent
/// while the recap's cutscene fades it, the game plays on as it does
/// without the mod, and a snapshot restored mid-card gives the same items.
void main() {
  registerUiMod();
  final game = gameDir();
  const episode = 'ep203_male';
  final repo = mcsmRepo();
  final skip = !Directory('$game/$episode').existsSync()
      ? 'no $episode in $game'
      : repo == null
      ? 'no repository found from the working directory'
      : false;

  late final Directory modded;
  setUpAll(() {
    if (skip != false) return;
    // A game folder of links to the live overlays and a pointer to the mod.
    modded = Directory.systemTemp.createTempSync('ui_present_game');
    for (final name in [episode, 'ep203', 's2']) {
      Link('${modded.path}/$name').createSync('$game/$name');
    }
    File('${modded.path}/ui.yml').writeAsStringSync('path: $repo/mods/ui\n');
  });
  tearDownAll(() {
    if (skip == false) modded.deleteSync(recursive: true);
  });

  GameSession start(String slice) {
    final g = GameSession(slice, timeSeed: fixedTimeSeed)..setDevice(1280, 720);
    g.bootDebugEntry(g.bootEpisodeSet, 'PreviouslyOn.lua', null);
    return g;
  }

  void play(GameSession g, double until) {
    while (g.runtime.time < until) {
      g.tick(1 / 30);
      g.prismUi?.update(g);
    }
  }

  Object? value(GameSession g, String item, String key) =>
      g.prismUi!.model.get('present', item, key);

  List<String> log(GameSession g) => [
    for (final l in g.runtime.log.lines) jsonEncode(l),
  ];

  test('the recap card is mirrored while its cutscene fades it, and the '
      'game plays as without the mod', () {
    final plain = start('${plainGame(game, addTearDown).path}/$episode');
    play(plain, 8);
    final g = start('${modded.path}/$episode');
    expect(g.prismUi, isNotNull);
    play(g, 1);
    expect(g.prismUi!.model.isOpen('present'), isTrue);
    expect(value(g, 'ui_previouslyOn_titleLogo', 'shown'), isTrue);
    final logoAlpha = value(g, 'ui_previouslyOn_titleLogo', 'matAlpha');
    expect(logoAlpha, isA<double>());
    expect(logoAlpha! as double, inExclusiveRange(0, 1));
    expect(value(g, 'ui_previouslyOn_text', 'text'), isNotEmpty);
    expect(value(g, 'ui_previouslyOn_fillBackground', 'diffuse'), 0xFF000000);
    play(g, 3);
    expect(value(g, 'ui_previouslyOn_titleLogo', 'matAlpha'), 1.0);
    expect(value(g, 'ui_previouslyOn_fillForeground', 'alpha'), lessThan(0.1));
    play(g, 8);
    expect(log(g), log(plain));
  }, skip: skip);

  test('a snapshot restored mid-card gives the same items', () {
    final straight = start('${modded.path}/$episode');
    play(straight, 3);
    final reg = gameSnapRegistry();
    final bytes = straight.writeSnapshot(reg);
    final restored =
        GameSession('${modded.path}/$episode', timeSeed: fixedTimeSeed)
          ..setDevice(1280, 720)
          ..readSnapshot(reg, bytes);
    restored.prismUi!.update(restored);
    play(straight, 4);
    play(restored, 4);
    final a = straight.prismUi!.model.screens['present']!.items;
    final b = restored.prismUi!.model.screens['present']!.items;
    expect(b.keys, a.keys);
    for (final k in a.keys) {
      expect(b[k]!.values, a[k]!.values, reason: k);
    }
  }, skip: skip);
}
