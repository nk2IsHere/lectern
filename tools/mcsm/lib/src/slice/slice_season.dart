import 'package:mcsm_paths/mcsm_paths.dart';

/// What the slicer takes from one season's traced Lua and exe rather than
/// from its data files, as the season's record in `seasons.yml` gives it
/// (docs/areas/pipeline.md "Season handling").
class SliceSeason {
  SliceSeason._(this._season, {required this.shaders});

  final DeclaredSeason _season;

  /// Whether the slice carries the season's translated shaders (`shaders/`,
  /// areas/s2.md "The look"): a season on Minecraft2.exe draws with its own
  /// SM5 shaders, one on GameApp.exe with our look's.
  final bool shaders;

  /// The resource sets PlayerChoice.lua enables for male Jesse in the
  /// episode numbered [number] (its config prop's `Episode - Number`).
  List<String> jesseMaleSets(int? number) => _season.jesseMaleSetsOf(number);

  /// The shipped choice logs' names before the episode digit,
  /// `<prefix><digit><A|B>`; null when the season's are unknown.
  String? get choiceLogPrefix => _season.choiceLogs;

  /// Files the season loads by a name no string constant holds, walked as
  /// extra roots when the boot has them.
  List<String> extraRoots() =>
      _extraRoots ??= List.unmodifiable(expandNamePatterns(_season.extraRoots));
  List<String>? _extraRoots;

  /// The event stores a new game copies the previous season's choices from,
  /// carried with their pages where the boot has them.
  List<String> previousGameSaves() => _previous ??= List.unmodifiable(
    expandNamePatterns(_season.previousGameSaves),
  );
  List<String>? _previous;

  static final _bySeason = <String, SliceSeason>{};
  static Declarations? _from;

  /// The slicer's tables of [game]'s season, from the declarations.
  static SliceSeason of(GameProfile game) {
    final d = gameDeclarations();
    if (!identical(d, _from)) {
      _bySeason.clear();
      _from = d;
    }
    return _bySeason[game.season] ??= SliceSeason._(
      d.season(game.season) ??
          (throw ArgumentError.value(
            game.season,
            'season',
            'no declared season of this id',
          )),
      shaders: game.engine == TracedExe.minecraft2,
    );
  }
}
