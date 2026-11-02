import 'package:telltale/telltale.dart';

/// What the slicer takes from one season's traced Lua rather than from its
/// data files. S2's entries stay empty until its scripts are traced (S2a):
/// an S2 slice enables no Jesse voice sets and carries no shipped choice
/// logs.
class SliceSeason {
  const SliceSeason._({
    required this.jesseMaleSets,
    required this.choiceLogPrefix,
  });

  /// The resource sets PlayerChoice.lua enables for male Jesse in the
  /// episode numbered [number] (its config prop's `Episode - Number`).
  final List<String> Function(int? number) jesseMaleSets;

  /// ChoiceStats.lua's shipped log names, `<prefix><episode digit><A|B>`
  /// (S1: `generatedLog10`); null when the season's are unknown.
  final String? choiceLogPrefix;

  static List<String> _s1Jesse(int? n) => [
    'JesseMale',
    if (n != null) ...['JesseMale$n', 'JesseMaleChores$n'],
  ];
  static List<String> _none(int? n) => const [];

  static const s1 = SliceSeason._(
    jesseMaleSets: _s1Jesse,
    choiceLogPrefix: 'generatedLog10',
  );
  static const s2 = SliceSeason._(jesseMaleSets: _none, choiceLogPrefix: null);

  static SliceSeason of(GameProfile game) => switch (game.id) {
    GameId.mcsm1 => s1,
    GameId.mcsm2 => s2,
  };
}
