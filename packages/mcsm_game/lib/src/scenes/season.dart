// What the runtime takes from one season's exe and menu scripts rather than
// from its slice (the slice manifest's `season`). Season 2 has its Lua
// profile (Minecraft2.exe's x64 build and VS2015 UCRT) and the new game
// its menus start (formats/s2/new-game.md); entries it lacks make the
// runtime refuse an S2 slice where it would need one.
import 'package:mcsm_chore/mcsm_chore.dart' show EngineRules;
import 'package:mcsm_lua/mcsm_lua.dart' show LuaProfile;

/// The exe a binding or rule was traced in.
enum GameExe { gameApp, minecraft2 }

class GameSeason {
  const GameSeason._(
    this.name, {
    required this.exe,
    this.luaProfile,
    required this.engineRules,
    this.firstEpisodeSet,
    this.beginEpisodePrefix,
    required this.newGamePlayerChoice,
    required this.jesseLooks,
    this.newGameSave,
    this.sliceSeedScript,
    this.markupFonts = false,
    this.linearUiBlend = false,
    required this.menuTextScript,
    this.sharedStore = false,
  });

  /// `s1`, `s2`: the manifest's and the install folder's name.
  final String name;

  /// The season's exe.
  final GameExe exe;

  /// The Lua build the season's exe behaves like (S1: GameApp.exe's
  /// patches and old static MSVC CRT, formats/telltale/lua-runtime.md; S2:
  /// Minecraft2.exe's x64 build, formats/s2/lua.md).
  final LuaProfile? luaProfile;

  /// Where the season's exe's engine behaves differently from the other's.
  final EngineRules engineRules;

  /// The episode set a slice without one boots: the season's first episode.
  final String? firstEpisodeSet;

  /// Menu_StartEpisode's "Begin Episode" event value before the episode
  /// digit (S1 Menu_Main.lua: `"Minecraft10" .. n`).
  final String? beginEpisodePrefix;

  /// The save slot's "Player Choice" the menu leaves for a new game with
  /// the default male Jesse: S1's male 1 is choice 4 (PlayerChoice.lua,
  /// three looks per gender), S2's is choice 7 (six per gender,
  /// `choice > kChoicesPerGender` is male).
  final double newGamePlayerChoice;

  /// The looks of each Jesse the character select offers. Player Choice 1
  /// to [jesseLooks] are the female Jesse's, the next as many the male's
  /// [SRC PlayerChoice.lua, Menu_CharacterSelect.lua of both seasons].
  final int jesseLooks;

  /// The previous season's outcome a new game's slot starts from: S2's
  /// save file creator copies `exampleGameSave<n>.estore` (Start Now: 39,
  /// Menu_SaveFileCreator.lua); null where a new game reads the season's
  /// own logs (S1's menu, [beginEpisodePrefix]).
  final int? newGameSave;

  /// The script that a slice of one scene boots into from the prologue's
  /// state ([GameSession.boot], S1's treehouse). Null where a scene slice
  /// starts as its own button of the shipped debug menu does.
  final String? sliceSeedScript;

  /// Text layouts for Lua's queries take `^font:<name>^` markup's fonts, as
  /// the season's renderer draws them (S2's; S1's UI text draw, and so its
  /// menus' marked-up texts, keeps the text's own font).
  final bool markupFonts;

  /// The UI scenes blend in linear light through the sRGB view, so a black
  /// fill of alpha a darkens less than a blend of display values does
  /// (formats/s2/frame.md). S1's renderer blends display values.
  final bool linearUiBlend;

  /// The menu script whose `Menu_Text` gives a menu node's text (S1's
  /// Menu.lua, S2's MenuUtils.lua).
  final String menuTextScript;

  /// The game keeps the player's shared store (`saves/default`), which
  /// predates the stores of each season. Another season keeps a store of its
  /// own beside it, as each exe has a user folder of its own.
  final bool sharedStore;

  static const s1 = GameSeason._(
    's1',
    exe: GameExe.gameApp,
    luaProfile: LuaProfile.gameApp,
    engineRules: EngineRules.gameApp,
    firstEpisodeSet: 'Minecraft101',
    beginEpisodePrefix: 'Minecraft10',
    newGamePlayerChoice: 4,
    jesseLooks: 3,
    sliceSeedScript: 'ForestTreehouse.lua',
    menuTextScript: 'Menu.lua',
    sharedStore: true,
  );
  static const s2 = GameSeason._(
    's2',
    exe: GameExe.minecraft2,
    luaProfile: LuaProfile.minecraft2,
    engineRules: EngineRules.minecraft2,
    firstEpisodeSet: 'Minecraft201',
    newGamePlayerChoice: 7,
    jesseLooks: 6,
    newGameSave: 39,
    markupFonts: true,
    linearUiBlend: true,
    menuTextScript: 'MenuUtils.lua',
  );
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
