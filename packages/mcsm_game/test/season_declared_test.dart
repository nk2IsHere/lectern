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
        (g.newGameSave, g.menuTextScript, g.sharedStore),
        (s.newGameSave, s.menuTextScript, s.sharedStore),
      );
    });
  }

  test('the Jesse choice gives the looks and the new game of 0.3', () {
    // The values that GameSeason and SliceSeason held: S1's three looks of
    // each Jesse and male 1 as 4, S2's six and 7; the male Jesse's sets.
    for (final (season, looks, newGame, male) in [
      ('s1', 3, 4, ['JesseMale', 'JesseMale103', 'JesseMaleChores103']),
      ('s2', 6, 7, ['JesseMale', 'JesseMale103']),
    ]) {
      final m = d.effectOf('jesse', 'male', season)!;
      final f = d.effectOf('jesse', 'female', season)!;
      expect(f.values, [for (var i = 1; i <= looks; i++) i]);
      expect(m.values, [for (var i = looks + 1; i <= 2 * looks; i++) i]);
      expect((m.property, f.property), ('Player Choice', 'Player Choice'));
      expect((m.newGame, f.newGame), (newGame, null));
      expect(m.setsOf(103), male);
      expect(m.setsOf(null), ['JesseMale']);
      expect(f.sets, isEmpty);
    }
    expect(GameSeason.byName('s2').newGameSave, 'exampleGameSave39.estore');
  });

  test('the treehouse\'s start is the prologue\'s exit state', () {
    final tree = d.slice('adv_forestTreehouse')!;
    expect(tree.startScript, 'ForestTreehouse.lua');
    expect(
      [
        for (final r in d.startOf(tree.start!))
          for (final MapEntry(:key, :value) in r.values.entries)
            (r.agent, key, value),
        // The default option's start values, the male Jesse's.
        for (final MapEntry(:key, :value)
            in d.effectOf('jesse', 'male', 's1')!.startValues.entries)
          ('logic_game', key, value),
      ],
      const [
        ('logic_script', 'Script - Current', 'TheEnd'),
        ('logic_script', 'Script - Previous', 'TheEnd'),
        ('logic_game', 'bEnteredTheEnd', true),
        ('logic_saveload', 'Auto Save', false),
        ('logic_saveload', 'Checkpoint Dialog File', 'env_theEnd.dlog'),
        ('logic_saveload', 'Checkpoint Dialog Node', 'cs_orderOfTheStone'),
        ('logic_game', 'logic_genderSFX', 1),
      ],
    );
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
  archive_prefix: ST_
  key: '00'
  engine: Minecraft2.exe
  base: ep301
  menu_text_script: MenuUtils.lua
''');
    File('${mod.path}/slices.yml').writeAsStringSync('''
- name: ep301
  season: s3
  scope: play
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
