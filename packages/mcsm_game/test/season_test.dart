import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_lua/mcsm_lua.dart' show LuaProfile;
import 'package:test/test.dart';

void main() {
  test('S1 has the traced exe values', () {
    expect(GameSeason.byName('s1'), same(GameSeason.all.first));
    expect(GameSeason.byName('s1').luaProfile, LuaProfile.gameApp);
    expect(GameSeason.byName('s1').firstEpisodeSet, 'Minecraft101');
    expect(() => GameSeason.byName('s9'), throwsArgumentError);
  });

  test("each season's menu texts and store", () {
    expect(GameSeason.byName('s1').menuTextScript, 'Menu.lua');
    expect(GameSeason.byName('s2').menuTextScript, 'MenuUtils.lua');
    expect(GameSeason.byName('s1').sharedStore, isTrue);
    expect(GameSeason.byName('s2').sharedStore, isFalse);
  });

  test('S2 has its Lua profile and new game, and S1 refuses the new game '
      'save that it lacks', () {
    final s2 = GameSeason.byName('s2');
    expect(
      s2.need(s2.luaProfile, 'the Lua exe profile'),
      LuaProfile.minecraft2,
    );
    expect(s2.firstEpisodeSet, 'Minecraft201');
    expect(s2.newGameSave, 'exampleGameSave39.estore');
    expect(GameSeason.byName('s1').newGameSave, isNull);
    expect(
      () => GameSeason.byName(
        's1',
      ).need(GameSeason.byName('s1').newGameSave, 'the new game save'),
      throwsUnsupportedError,
    );
  });
}
