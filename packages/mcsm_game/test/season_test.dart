import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_lua/mcsm_lua.dart' show LuaProfile;
import 'package:test/test.dart';

void main() {
  test('a slice without a season is S1; S1 has the traced exe values', () {
    expect(GameSeason.byName(null), same(GameSeason.s1));
    expect(GameSeason.s1.luaProfile, LuaProfile.gameApp);
    expect(GameSeason.s1.firstEpisodeSet, 'Minecraft101');
    expect(GameSeason.s1.beginEpisodePrefix, 'Minecraft10');
    expect(() => GameSeason.byName('s9'), throwsArgumentError);
  });

  test("each season's menu texts and store", () {
    expect(GameSeason.s1.menuTextScript, 'Menu.lua');
    expect(GameSeason.s2.menuTextScript, 'MenuUtils.lua');
    expect(GameSeason.s1.sharedStore, isTrue);
    expect(GameSeason.s2.sharedStore, isFalse);
  });

  test('S2 has its Lua profile and new game, and refuses what is not traced '
      'yet', () {
    final s2 = GameSeason.byName('s2');
    expect(
      s2.need(s2.luaProfile, 'the Lua exe profile'),
      LuaProfile.minecraft2,
    );
    expect(s2.firstEpisodeSet, 'Minecraft201');
    expect(s2.newGameSave, 39);
    expect(GameSeason.s1.newGameSave, isNull);
    expect(
      () => s2.need(s2.beginEpisodePrefix, 'the "Begin Episode" event name'),
      throwsUnsupportedError,
    );
  });
}
