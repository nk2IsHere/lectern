// GameSeason from the base declarations: the traced exe's presets by the
// season's engine, and the treehouse's start as seedSliceEntry writes it.

import 'dart:io';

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
      final (exe, lua, rules, minecraft2Look) = engines[s.engine]!;
      expect((g.exe, g.luaProfile, g.engineRules), (exe, lua, rules));
      expect(
        (g.markupFonts, g.linearUiBlend),
        (minecraft2Look, minecraft2Look),
      );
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

  test('a mod\'s season on Minecraft2.exe takes its presets', () {
    final mod = Directory.systemTemp.createTempSync('season_mod');
    addTearDown(() {
      useDeclarations(null);
      mod.deleteSync(recursive: true);
    });
    File('${mod.path}/seasons.yml').writeAsStringSync('''
- id: s3
  label: Season Three
  title: A Story
  exe: Story.exe
  archives: ST_
  key: '00'
  engine: Minecraft2.exe
  base: ep301
  new_game_player_choice: 7
  jesse_looks: 6
  menu_text_script: MenuUtils.lua
''');
    File('${mod.path}/slices.yml').writeAsStringSync('''
- name: ep301
  season: s3
  purpose: play
  episode: Story301
''');
    useDeclarations(
      Declarations.fromFolders([
        '${mcsmRepo()!}/${Declarations.baseFolder}',
        mod.path,
      ]),
    );
    final s3 = GameSeason.byName('s3');
    expect(
      (s3.exe, s3.luaProfile, s3.linearUiBlend),
      (GameExe.minecraft2, LuaProfile.minecraft2, true),
    );
    expect(s3.firstEpisodeSet, 'Story301');
    expect(GameSeason.all, hasLength(3));
  });
}
