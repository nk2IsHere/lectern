// The Jesse of a new playthrough as the menu offers it: the looks each
// season's character select offers, their labels and portraits. The value
// is the save slot's Player Choice, female looks first [SRC PlayerChoice.lua,
// Menu_CharacterSelect.lua, Menu_SaveFileCreator.lua of both seasons].
import 'package:flutter/widgets.dart';
import 'package:mcsm_game/mcsm_game.dart' show GameSeason;
import 'package:mcsm_ui/mcsm_ui.dart';

/// The looks of each Jesse in season [season].
int jesseLooks(int season) => GameSeason.byName('s$season').jesseLooks;

/// The Player Choice values of season [season] in the character select's
/// order, the female Jesse's looks first.
List<int> jesseChoices(int season) => [
  for (var i = 1; i <= 2 * jesseLooks(season); i++) i,
];

/// The Player Choice a new game leaves without a pick, the male Jesse's
/// first look.
int defaultJesse(int season) =>
    GameSeason.byName('s$season').newGamePlayerChoice.toInt();

bool jesseIsFemale(int season, int choice) => choice <= jesseLooks(season);

/// The Jesse whose overlay plays [choice], `female` or `male` as a slice's
/// profile has it.
String jesseVoice(int season, int choice) =>
    jesseIsFemale(season, choice) ? 'female' : 'male';

/// [choice] in the words of the game's `PlayerChoice_GetText`, such as
/// `Female 2` or `Male 1`.
String jesseLabel(int season, int choice) {
  final n = jesseLooks(season);
  return choice <= n ? 'Female $choice' : 'Male ${choice - n}';
}

/// The character select's portrait of [choice]: S2's
/// `ui_saveFileConfig_appearance<nn>`, S1's `ui_characterSelect_appearance<n>`.
String jessePortrait(int season, int choice) => season == 2
    ? 'ui_saveFileConfig_appearance${choice.toString().padLeft(2, '0')}'
    : 'ui_characterSelect_appearance$choice';

/// The backdrop of S2's character select, which the panel shows behind
/// the portraits of both seasons.
const jesseBackdrop = 'ui_saveFileConfig_characterBackground';

/// Every season's portraits and their backdrop, for the menu's kit.
final jessePortraits = [
  jesseBackdrop,
  for (final season in const [1, 2])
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

/// The S2 Jesse of a playthrough that S1's Jesse [choice] carries into
/// Season Two: the same Jesse and the same look number. S2's save file
/// creator asks for it again; the menu's run from one season into the next
/// does not stop to ask.
int seasonTwoJesse(int choice) {
  final s1 = jesseLooks(1), s2 = jesseLooks(2);
  return choice <= s1 ? choice : s2 + choice - s1;
}
