// The base declarations against GameSeason and the scene slices' start:
// each value must come out the same.

import 'package:mcsm_chore/mcsm_chore.dart' show EngineRules;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_lua/mcsm_lua.dart' show LuaProfile;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

void main() {
  final d = Declarations.read(root: mcsmRepo()!);
  const engines = {
    'GameApp.exe': (
      GameExe.gameApp,
      LuaProfile.gameApp,
      EngineRules.gameApp,
      false,
    ),
    'Minecraft2.exe': (
      GameExe.minecraft2,
      LuaProfile.minecraft2,
      EngineRules.minecraft2,
      true,
    ),
  };

  test('the seasons are those of GameSeason', () {
    expect(
      [for (final s in d.seasons) s.id],
      [for (final g in GameSeason.all) g.name],
    );
  });

  for (final g in GameSeason.all) {
    test('season ${g.name}', () {
      final s = d.season(g.name)!;
      final (exe, lua, rules, s2Look) = engines[s.engine]!;
      expect((g.exe, g.luaProfile, g.engineRules), (exe, lua, rules));
      expect((g.markupFonts, g.linearUiBlend), (s2Look, s2Look));
      expect(g.firstEpisodeSet, d.episodesOf(s.id).first.episode);
      expect(
        (g.beginEpisodePrefix, g.newGamePlayerChoice, g.jesseLooks),
        (s.beginEpisodePrefix, s.newGamePlayerChoice.toDouble(), s.jesseLooks),
      );
      expect(
        (g.newGameSave, g.menuTextScript, g.sharedStore),
        (s.newGameSave, s.menuTextScript, s.sharedStore),
      );
      expect(
        g.sliceSeedScript,
        [
          for (final x in d.slicesOf(s.id))
            if (x.startScript != null) x.startScript,
        ].firstOrNull,
      );
    });
  }

  test('the treehouse\'s start is seedSliceEntry\'s', () {
    final tree = d.slice('adv_forestTreehouse')!;
    expect([
      for (final v in d.startOf(tree.start!)) (v.agent, v.key, v.value),
    ], sliceEntryValues);
  });
}
