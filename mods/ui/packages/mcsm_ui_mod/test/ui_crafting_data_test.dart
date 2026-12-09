@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart';
import 'package:test/test.dart';

/// S1's crafting cursor carries the held item's picture: Crafting.lua sets
/// it with the cursor's material key "ui_crafting_cursor - Texture" [LOCAL
/// S1 Crafting.lua SetCursorFromItem], the texture of the cursor's own
/// mesh, and the screen draws the texture that the item's key gives.
void main() {
  registerUiMod();
  final game = Platform.environment['MCSM_GAME'] ?? mcsmPath('converted/game');
  final repo = mcsmRepo();
  final skip = !File('$game/ep101/metadata.yml').existsSync()
      ? 'no Ep101 in $game'
      : repo == null || !Directory('$repo/mods/ui').existsSync()
      ? 'no mods/ui in the repository'
      : false;

  test("the crafting cursor's item key gives the texture it draws", () {
    // A game folder of links to the live one, with the pointer to the mod.
    final modded = Directory.systemTemp.createTempSync('ui_crafting_');
    addTearDown(() => modded.deleteSync(recursive: true));
    for (final e in Directory(game).listSync()) {
      final name = e.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
      if (e is Directory) Link('${modded.path}/$name').createSync(e.path);
    }
    File('${modded.path}/ui.yml').writeAsStringSync('path: $repo/mods/ui\n');
    final g = GameSession(
      '${modded.path}/ep101_male',
      log: (_) {},
      timeSeed: fixedTimeSeed,
    );
    g.bootEpisode(g.bootEpisodeSet, choices: 'A');
    void tick() {
      g.tick();
      g.prismUi!.update(g);
    }

    tick();
    g.lua.sm.doString('MenuUtils_AddScene("ui_crafting.scene")');
    tick();
    Object? key() => g.prismUi!.model.get(
      'crafting',
      'ui_crafting_cursor',
      'tex.ui_crafting_cursor',
    );
    for (final item in ['ui_icon_stick.d3dtx', 'ui_icon_cobblestone.d3dtx']) {
      g.lua.sm.doString('''
        local cursor = AgentFind("ui_crafting_cursor")
        AgentHide(cursor, false)
        AgentSetProperty(cursor, "ui_crafting_cursor - Texture", "$item")
      ''');
      tick();
      expect(key(), item.replaceAll('.d3dtx', ''));
    }
  }, skip: skip);
}
