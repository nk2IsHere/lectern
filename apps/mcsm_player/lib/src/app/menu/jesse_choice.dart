// The Jesse of a new playthrough as the menu offers it: the looks each
// season's character select offers, their labels and portraits. The value
// is the save slot's Player Choice, female looks first [SRC PlayerChoice.lua,
// Menu_CharacterSelect.lua, Menu_SaveFileCreator.lua of both seasons].
import 'package:flutter/widgets.dart';
import 'package:mcsm_game/mcsm_game.dart' show GameExe, GameSeason;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

/// The save slot's property that the character select sets
/// [SRC PlayerChoice.lua].
const _property = 'Player Choice';

/// The declared effects in season [season] of the options of the choice
/// whose values are the character select's, in the order of the options.
List<DeclaredEffect> _looks(int season) {
  final d = gameDeclarations();
  final id = d.seasonAt(season)?.id;
  return [
    for (final e in d.effects)
      if (e.season == id && e.property == _property) e,
  ];
}

/// The looks of each Jesse in season [season].
int jesseLooks(int season) => _looks(season).firstOrNull?.values.length ?? 0;

/// The Player Choice values of season [season] in the character select's
/// order, the female Jesse's looks first.
List<int> jesseChoices(int season) =>
    [for (final e in _looks(season)) ...e.values]..sort();

/// The Player Choice a new game leaves without a pick, the default option's
/// new game value, the male Jesse's first look.
int defaultJesse(int season) =>
    _looks(season).map((e) => e.newGame).nonNulls.first;

/// The effect of the option whose looks hold [choice] in [season].
DeclaredEffect _of(int season, int choice) =>
    _looks(season).firstWhere((e) => e.values.contains(choice));

/// The Jesse whose overlay plays [choice], the option that it is a look of,
/// `female` or `male` as a slice's profile has it.
String jesseVoice(int season, int choice) => _of(season, choice).option;

/// [choice] in the words of the game's `PlayerChoice_GetText`, such as
/// `Female 2` or `Male 1`: its option's label without the choice's word and
/// its place among the option's looks.
String jesseLabel(int season, int choice) {
  final e = _of(season, choice);
  final label = gameDeclarations()
      .optionsOf(e.variant)
      .firstWhere((o) => o.option == e.option)
      .label
      .split(' ')
      .first;
  return '$label ${e.values.indexOf(choice) + 1}';
}

/// The character select's portrait of [choice]: S2's
/// `ui_saveFileConfig_appearance<nn>`, S1's `ui_characterSelect_appearance<n>`.
String jessePortrait(int season, int choice) =>
    GameSeason.all[season - 1].exe == GameExe.minecraft2
    ? 'ui_saveFileConfig_appearance${choice.toString().padLeft(2, '0')}'
    : 'ui_characterSelect_appearance$choice';

/// The backdrop of S2's character select, which the panel shows behind
/// the portraits of both seasons.
const jesseBackdrop = 'ui_saveFileConfig_characterBackground';

/// Every season's portraits and their backdrop, for the menu's kit.
final jessePortraits = [
  jesseBackdrop,
  for (var season = 1; season <= GameSeason.all.length; season++)
    for (final c in jesseChoices(season)) jessePortrait(season, c),
];

/// The panel's example of [choice]: its portrait over the character
/// select's backdrop.
Widget jesseExample(int season, int choice) => Stack(
  fit: StackFit.expand,
  children: [
    const UiImage(jesseBackdrop, cover: true),
    Center(
      child: AspectRatio(
        aspectRatio: 1,
        child: UiImage(jessePortrait(season, choice)),
      ),
    ),
  ],
);

/// The Jesse of a playthrough that season [from]'s Jesse [choice] carries
/// into season [to]: the same option and the same look number. S2's save
/// file creator asks for it again; the menu's run from one season into the
/// next does not stop to ask.
int carriedJesse(int choice, {required int from, required int to}) {
  final e = _of(from, choice);
  final into = _looks(to).firstWhere((x) => x.option == e.option);
  return into.values[e.values.indexOf(choice)];
}
