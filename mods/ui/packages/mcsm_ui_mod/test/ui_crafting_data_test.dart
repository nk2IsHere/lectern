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
/// mesh, and the screen draws the texture that the item's key gives. S1's
/// confirm prompt shows the recipe's item through a shader override. S2's
/// recipe page shows each item of a recipe on its holder's own material,
/// nine materials of one texture [LOCAL S2 Crafting.lua
/// Crafting_SetRecipeIndex].
void main() {
  registerUiMod();
  final game = Platform.environment['MCSM_GAME'] ?? mcsmPath('converted/game');
  final repo = mcsmRepo();
  final skip = !File('$game/ep101/metadata.yml').existsSync()
      ? 'no Ep101 in $game'
      : repo == null || !Directory('$repo/mods/ui').existsSync()
      ? 'no mods/ui in the repository'
      : false;
  final skip202 =
      skip == false && !File('$game/ep202/metadata.yml').existsSync()
      ? 'no Ep202 in $game'
      : skip;

  /// A new game of [episode] through a game folder of links to the live
  /// one with the pointer to the mod, its crafting scene added.
  (GameSession, void Function()) start(String episode) {
    final modded = Directory.systemTemp.createTempSync('ui_crafting_');
    addTearDown(() => modded.deleteSync(recursive: true));
    for (final e in Directory(game).listSync()) {
      final name = e.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
      if (e is Directory) Link('${modded.path}/$name').createSync(e.path);
    }
    File('${modded.path}/ui.yml').writeAsStringSync('path: $repo/mods/ui\n');
    final g = GameSession(
      '${modded.path}/$episode',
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
    return (g, tick);
  }

  test("the crafting cursor's item key gives the texture it draws", () {
    final (g, tick) = start('ep101_male');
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

  test("the confirm prompt's icon is the recipe's item", () {
    final (g, tick) = start('ep101_male');
    // Crafting.lua puts the item on the icon with a shader override
    // [LOCAL S1 Crafting.lua UpdateCraftableItem].
    g.lua.sm.doString('''
      local confirm = AgentFind("ui_crafting_promptConfirm")
      AgentHide(confirm, false)
      ShaderOverrideTexture(confirm, "ui_crafting_promptIcon",
        "ui_icon_swordStone.d3dtx")
    ''');
    tick();
    expect(
      g.prismUi!.model.get(
        'crafting',
        'ui_crafting_promptConfirm',
        'tex.ui_crafting_promptIcon',
      ),
      'ui_icon_swordStone',
    );
  }, skip: skip);

  test("the recipe page's holders draw each its own item", () {
    final (g, tick) = start('ep202_male');
    // A torch: coal over a stick, the first row the bottom one [LOCAL S2
    // Crafting.lua mDefaultPrefixs].
    g.lua.sm.doString('''
      local page = AgentFind("ui_crafting_recipe")
      AgentHide(page, false)
      local items = {[2] = "ui_icon_stick.d3dtx", [5] = "ui_icon_coal.d3dtx"}
      for i = 1, 9 do
        AgentSetProperty(page, string.format(
          "material_ui_crafting_recipe_recipeHolder%i_M - Diffuse Texture", i),
          items[i] or "")
      end
    ''');
    tick();
    final m = g.prismUi!.model;
    Object? holder(int k) => m.get(
      'crafting',
      'ui_crafting_recipe',
      k == 0
          ? 'tex.ui_crafting_recipeHolder1'
          : 'tex.ui_crafting_recipeHolder1#$k',
    );
    expect(
      [for (var k = 0; k < 9; k++) holder(k)],
      ['', 'ui_icon_stick', '', '', 'ui_icon_coal', '', '', '', ''],
    );
  }, skip: skip202);
}
