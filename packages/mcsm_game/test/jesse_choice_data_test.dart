@Tags(['slicedata'])
library;

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

/// A new playthrough's Jesse reaches the game as each season's character
/// select leaves it: `PlayerChoice_Set` writes the slot's Player Choice,
/// and the episode's own PlayerChoice.lua dresses Jesse from it when the
/// scene sets its player (`OnSetPlayer`).
void main() {
  String q(GameSession g, String expr) {
    final r = g.lua.sm.doString('return tostring($expr)');
    return r.isEmpty ? '?' : r.first;
  }

  String slotChoice(GameSession g) => q(
    g,
    'PropertyGet(BundleGetResource(SaveLoad_GetSlot(), '
    '"metadata_slot.prop"), "Player Choice")',
  );

  /// Ticks [g] until Jesse's texture property [key] names a file, at most
  /// [seconds] of game time, then one second more for the scene's set up
  /// of its player. Returns the file, or null.
  String? jesseTexture(GameSession g, String key, {double seconds = 20}) {
    final crc = symbolOfLua(key);
    double? until;
    while (g.runtime.time < (until ?? seconds)) {
      g.tick(1 / 30);
      if (until == null && g.agentProps('Jesse').get(crc) != null) {
        until = g.runtime.time + 1;
      }
    }
    return switch (g.agentProps('Jesse').get(crc)?.value) {
      {'file': final String file} => file,
      _ => null,
    };
  }

  group('S2', () {
    final slice = '${gameDir()}/ep201_male';
    final ready = (overlayGameFile(slice, 'manifest.json') != null);
    const skin =
        'material_skM1_jesse201_head_skM1_jesse201_skinA_M - Diffuse Texture';

    test('a new game with male Jesse 3 (choice 9) dresses Jesse in look C', () {
      final g = GameSession(slice, log: (_) {}, timeSeed: fixedTimeSeed);
      g.bootEpisode(g.bootEpisodeSet, jesse: 9);
      expect(slotChoice(g), '9');
      expect(jesseTexture(g, skin), 'skM1_jesse201_skinC.d3dtx');
      expect(
        g.runtime.properties('logic_game')['logic_genderSFX'],
        1.0,
        reason: 'choices 7 to 12 are male (PlayerChoice.lua OnLogicReady)',
      );
    }, skip: !ready);

    test('a new game without a pick keeps the slot\'s own Player Choice', () {
      final g = GameSession(slice, log: (_) {}, timeSeed: fixedTimeSeed);
      g.bootEpisode(g.bootEpisodeSet);
      expect(slotChoice(g), '7');
      expect(jesseTexture(g, skin), 'skM1_jesse201_skinA.d3dtx');
    }, skip: !ready);

    // The female head has no nose of its own. PlayerChoice.lua shows her
    // nose's mesh and her short sleeves for choices 1 to 6
    // (PlayerChoice_SetGenderSpecificMesh).
    for (final (layer, choice, female) in [
      ('ep201_male', '7', false),
      ('ep201_female', '1', true),
    ]) {
      final root = '${gameDir()}/$layer';
      test('a debug start of $layer dresses its own Jesse', () {
        final g = GameSession(root, log: (_) {}, timeSeed: fixedTimeSeed)
          ..bootDebugEntry(
            'Minecraft201',
            'BeaconTown.lua',
            "LogicSet('1 - Jump To Beacontown Freewalk', true)",
          );
        expect(slotChoice(g), choice);
        expect(jesseTexture(g, skin), 'skM1_jesse201_skinA.d3dtx');
        for (final (mesh, visible) in [
          ('nose', female),
          ('armLeftShortSleeves', female),
          ('armLeftDefault', !female),
        ]) {
          expect(
            g
                .agentProps('Jesse')
                .get(symbolOfLua('Mesh skM1_jesse201_$mesh - Visible'))
                ?.value,
            visible,
            reason: mesh,
          );
        }
        expect(
          g.runtime.properties('logic_game')['logic_genderSFX'],
          female ? 0.0 : 1.0,
        );
      }, skip: overlayGameFile(root, 'manifest.json') == null);
    }
  });

  group('S1', () {
    final slice = '${gameDir()}/ep101_male';
    final ready = (overlayGameFile(slice, 'manifest.json') != null);
    const texture = 'skM1_jesse - Texture';

    test('a new game with male Jesse 3 (choice 6) takes texture B', () {
      final g = GameSession(slice, log: (_) {}, timeSeed: fixedTimeSeed);
      g.bootEpisode(g.bootEpisodeSet, jesse: 6);
      expect(slotChoice(g), '6');
      // Jesse first shows in the treehouse, at 114.4 s.
      expect(jesseTexture(g, texture, seconds: 130), 'skM1_jesseB.d3dtx');
    }, skip: !ready);

    // The menu's New Game with Female 3 boots her layer with choice 3.
    final female = '${gameDir()}/ep101_female';
    test('a new game with female Jesse 3 (choice 3) on her layer', () {
      final g = GameSession(female, log: (_) {}, timeSeed: fixedTimeSeed);
      g.bootEpisode(g.bootEpisodeSet, jesse: 3);
      expect(slotChoice(g), '3');
      expect(jesseTexture(g, texture, seconds: 130), 'skM1_jesseB.d3dtx');
      expect(g.runtime.properties('logic_game')['logic_genderSFX'], 0.0);
    }, skip: overlayGameFile(female, 'manifest.json') == null);

    test('a new game without a pick keeps the default male Jesse 1', () {
      final g = GameSession(slice, log: (_) {}, timeSeed: fixedTimeSeed);
      g.bootEpisode(g.bootEpisodeSet);
      expect(slotChoice(g), '4');
    }, skip: !ready);
  });
}
