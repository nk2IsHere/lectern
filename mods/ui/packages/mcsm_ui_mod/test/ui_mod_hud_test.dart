@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart';
import 'package:test/test.dart';

import 'plain_game.dart';

/// The treehouse's opening fade (ui_overlay, alpha 1 to 0 over 3.68 s of
/// env_forestTreehouse_cs_treeHouse_1) with and without the UI mod: with
/// the mod the HUD screen draws it and the plain overlay leaves it out, so
/// S1's frame is faded once.
void main() {
  registerUiMod();
  final game = gameDir();
  const episode = 'adv_forestTreehouse';
  final repo = mcsmRepo();
  final skip = !Directory('$game/$episode').existsSync()
      ? 'no treehouse in $game'
      : repo == null
      ? 'no repository found from the working directory'
      : false;

  /// The session at 1 s of [slice]'s seed scene, as D1 boots it.
  GameSession at1s(String slice, {String? scene}) {
    final g = GameSession(slice, timeSeed: fixedTimeSeed);
    scene == null ? g.boot() : g.bootDebugEntry('Minecraft201', scene, null);
    while (g.clock < 1) {
      g.tick();
      g.prismUi?.update(g);
    }
    return g;
  }

  test('the opening fade is drawn once', () {
    final plain = at1s('${plainGame(game, addTearDown).path}/$episode');
    expect(plain.prismUi, isNull);
    final alpha = plain.overlay().fade![3];
    expect(alpha, inInclusiveRange(0.5, 0.95));

    final modded = Directory.systemTemp.createTempSync('ui_mod_hud');
    addTearDown(() => modded.deleteSync(recursive: true));
    for (final name in [episode, 's1']) {
      Link('${modded.path}/$name').createSync('$game/$name');
    }
    File('${modded.path}/ui.yml').writeAsStringSync('path: $repo/mods/ui\n');
    final g = at1s('${modded.path}/$episode');
    final m = g.prismUi!.model;
    expect(m.replaced, contains('ui_overlay.scene'));
    expect(m.get('hud', 'ui_overlay', 'shown'), isTrue);
    expect(m.get('hud', 'fade', 'a'), alpha);
    expect(g.overlay().fade, isNull);
    expect(g.overlay().paused, isFalse);
  }, skip: skip);

  test("the player's hearts are bound with the player", () {
    for (final (slice, base, season, scene) in [
      (episode, null, 's1', null),
      ('ep201_male', 'ep201', 's2', 'OrderHallTreasureRoomNight201'),
    ]) {
      if (!Directory('$game/$slice').existsSync()) continue;
      final modded = Directory.systemTemp.createTempSync('ui_mod_hearts');
      addTearDown(() => modded.deleteSync(recursive: true));
      for (final name in [slice, ?base, season]) {
        Link('${modded.path}/$name').createSync('$game/$name');
        final yml = File('$game/$name.yml');
        if (yml.existsSync()) yml.copySync('${modded.path}/$name.yml');
      }
      File('${modded.path}/ui.yml').writeAsStringSync('path: $repo/mods/ui\n');
      final m = at1s('${modded.path}/$slice', scene: scene).prismUi!.model;
      expect(m.get('health', 'player', 'hearts'), isA<double>(), reason: slice);
    }
  }, skip: skip);
}
