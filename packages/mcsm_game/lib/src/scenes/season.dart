// What the runtime takes from one season's exe and menu scripts rather than
// from its slice (the slice manifest's `season`). Season 2 has its Lua
// profile (Minecraft2.exe's x64 build and VS2015 UCRT); its menu entries
// stay empty until its menus are traced, and the runtime refuses an S2
// slice where it would need one.
import 'package:mcsm_lua/mcsm_lua.dart' show LuaProfile;

class GameSeason {
  const GameSeason._(
    this.name, {
    this.luaProfile,
    this.firstEpisodeSet,
    this.beginEpisodePrefix,
  });

  /// `s1`, `s2`: the manifest's and the install folder's name.
  final String name;

  /// The Lua build the season's exe behaves like (S1: GameApp.exe's
  /// patches and old static MSVC CRT, formats/telltale/lua-runtime.md; S2:
  /// Minecraft2.exe's x64 build, formats/s2/lua.md).
  final LuaProfile? luaProfile;

  /// The episode set a slice without one boots: the season's first episode.
  final String? firstEpisodeSet;

  /// Menu_StartEpisode's "Begin Episode" event value before the episode
  /// digit (S1 Menu_Main.lua: `"Minecraft10" .. n`).
  final String? beginEpisodePrefix;

  static const s1 = GameSeason._(
    's1',
    luaProfile: LuaProfile.gameApp,
    firstEpisodeSet: 'Minecraft101',
    beginEpisodePrefix: 'Minecraft10',
  );
  static const s2 = GameSeason._('s2', luaProfile: LuaProfile.minecraft2);
  static const all = [s1, s2];

  /// The season named [name]; a slice without one is S1's.
  static GameSeason byName(String? name) {
    if (name == null) return s1;
    for (final s in all) {
      if (s.name == name) return s;
    }
    throw ArgumentError.value(name, 'season', 'unknown season');
  }

  /// [value] when the season has it; otherwise an [UnsupportedError] naming
  /// [what] (S2 until its exe and menus are traced).
  T need<T>(T? value, String what) =>
      value ?? (throw UnsupportedError('$what is not known for season $name'));
}
