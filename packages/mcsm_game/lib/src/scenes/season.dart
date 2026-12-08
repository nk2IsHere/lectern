// What the runtime takes from one season's exe and menu scripts rather than
// from its slice (the slice manifest's `season`): the season's record in
// `seasons.yml` and the presets of the traced exe that its `engine` gives.
// Entries a season lacks make the runtime refuse a slice where it would need
// one.
import 'package:mcsm_chore/mcsm_chore.dart' show EngineRules;
import 'package:mcsm_lua/mcsm_lua.dart' show LuaProfile;
import 'package:mcsm_paths/mcsm_paths.dart';

/// The exe a binding or rule was traced in, with the presets of its engine.
enum GameExe {
  gameApp(
    'GameApp.exe',
    luaProfile: LuaProfile.gameApp,
    engineRules: EngineRules.gameApp,
  ),
  minecraft2(
    'Minecraft2.exe',
    luaProfile: LuaProfile.minecraft2,
    engineRules: EngineRules.minecraft2,
    markupFonts: true,
    linearUiBlend: true,
  );

  const GameExe(
    this.file, {
    required this.luaProfile,
    required this.engineRules,
    this.markupFonts = false,
    this.linearUiBlend = false,
  });

  /// The exe's file name, as a season's `engine` gives it.
  final String file;

  /// The Lua build the exe behaves like (GameApp.exe's patches and old
  /// static MSVC CRT, formats/telltale/lua-runtime.md; Minecraft2.exe's x64
  /// build, formats/s2/lua.md).
  final LuaProfile luaProfile;

  /// Where the exe's engine behaves differently from the other's.
  final EngineRules engineRules;

  /// Text layouts for Lua's queries take `^font:<name>^` markup's fonts, as
  /// the exe's renderer draws them. GameApp.exe's UI text draw, and so its
  /// menus' marked-up texts, keeps the text's own font.
  final bool markupFonts;

  /// The UI scenes blend in linear light through the sRGB view, so a black
  /// fill of alpha a darkens less than a blend of display values does
  /// (formats/s2/frame.md). GameApp.exe's renderer blends display values.
  final bool linearUiBlend;

  /// The traced exe of the file name [file]. Throws an [ArgumentError] that
  /// gives the known ones otherwise.
  static GameExe of(String file) {
    for (final e in values) {
      if (e.file.toLowerCase() == file.toLowerCase()) return e;
    }
    throw ArgumentError.value(
      file,
      'engine',
      'not a traced exe (known: ${[for (final e in values) e.file].join(', ')})',
    );
  }
}

class GameSeason {
  GameSeason._(DeclaredSeason s, Declarations d)
    : name = s.id,
      exe = GameExe.of(s.engine),
      firstEpisodeSet = d.episodesOf(s.id).firstOrNull?.episode,
      beginEpisodePrefix = s.beginEpisodePrefix,
      newGamePlayerChoice = s.newGamePlayerChoice.toDouble(),
      jesseLooks = s.jesseLooks,
      newGameSave = s.newGameSave,
      sliceSeedScript = [
        for (final x in d.slicesOf(s.id))
          if (x.startScript != null) x.startScript!,
      ].firstOrNull,
      menuTextScript = s.menuTextScript,
      sharedStore = s.sharedStore;

  /// The season's id, such as `s1`: the manifest's and the install
  /// folder's name.
  final String name;

  /// The traced exe whose presets the season runs on.
  final GameExe exe;

  LuaProfile get luaProfile => exe.luaProfile;
  EngineRules get engineRules => exe.engineRules;
  bool get markupFonts => exe.markupFonts;
  bool get linearUiBlend => exe.linearUiBlend;

  /// The episode set a slice without one boots: the season's first episode.
  final String? firstEpisodeSet;

  /// Menu_StartEpisode's "Begin Episode" event value before the episode
  /// digit (S1 Menu_Main.lua: `"Minecraft10" .. n`).
  final String? beginEpisodePrefix;

  /// The save slot's "Player Choice" the menu leaves for a new game with
  /// the default male Jesse (PlayerChoice.lua).
  final double newGamePlayerChoice;

  /// The looks of each Jesse the character select offers. Player Choice 1
  /// to [jesseLooks] are the female Jesse's, the next as many the male's
  /// [SRC PlayerChoice.lua, Menu_CharacterSelect.lua of both seasons].
  final int jesseLooks;

  /// The previous season's outcome a new game's slot starts from, the
  /// `exampleGameSave<n>.estore` that S2's save file creator copies; null
  /// where a new game reads the season's own logs ([beginEpisodePrefix]).
  final int? newGameSave;

  /// The script that a slice of one scene boots into from the prologue's
  /// state ([GameSession.boot], S1's treehouse). Null where a scene slice
  /// starts as its own button of the shipped debug menu does.
  final String? sliceSeedScript;

  /// The menu script whose `Menu_Text` gives a menu node's text.
  final String menuTextScript;

  /// The game keeps the player's shared store (`saves/default`), which
  /// predates the stores of each season. Another season keeps a store of its
  /// own beside it, as each exe has a user folder of its own.
  final bool sharedStore;

  static List<GameSeason>? _all;
  static Declarations? _from;

  // alloc-cold: once per isolate and per change of the declarations.
  /// The declared seasons in their order, built once from each
  /// [gameDeclarations].
  static List<GameSeason> get all {
    final d = gameDeclarations();
    if (!identical(d, _from)) {
      _all = [for (final s in d.seasons) GameSeason._(s, d)];
      _from = d;
    }
    return _all!;
  }

  /// The declared season [name], such as `s1`.
  static GameSeason byName(String name) {
    for (final s in all) {
      if (s.name == name) return s;
    }
    throw ArgumentError.value(name, 'season', 'unknown season');
  }

  /// [value] when the season has it; otherwise an [UnsupportedError] naming
  /// [what].
  T need<T>(T? value, String what) =>
      value ?? (throw UnsupportedError('$what is not known for season $name'));
}
