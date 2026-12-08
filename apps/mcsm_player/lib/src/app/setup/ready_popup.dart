// The popup that says that a season's first episode became playable during
// the first conversion, over the setup and over the main page.
import 'package:flutter/widgets.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

import 'setup_texts.dart';

/// The first episodes of [seasons] in words, such as `Season One, Episode
/// 1`.
String firstEpisodes(List<int> seasons) =>
    [for (final s in seasons) '${seasonName(s)}, Episode 1'].join(' and ');

/// The names of [seasons] in their order, joined by and.
String _seasonNames(List<int> seasons) =>
    (seasons.toList()..sort()).map(seasonName).join(' and ');

/// The message of the popup over the setup for the first episodes of
/// [seasons].
String readyMessage(List<int> seasons) {
  final ready = seasons.length > 1
      ? 'The first episodes of ${_seasonNames(seasons)} are'
      : '${firstEpisodes(seasons)} is';
  return '$ready ready to play. The conversion goes on while you play. The '
      'main menu shows how far it is.';
}

/// The popup over the setup. Main Menu opens the main menu and Stay Here
/// closes the popup over the tab that shows.
Widget setupReadyPopup(
  List<int> seasons, {
  required VoidCallback onMenu,
  required VoidCallback onStay,
}) => FocusScope(
  autofocus: true,
  child: UiPopup(
    header: 'Ready to Play',
    message: readyMessage(seasons),
    buttons: [
      UiPopupButton('Main Menu', onMenu),
      UiPopupButton('Stay Here', onStay),
    ],
    onBack: onStay,
    backLabel: 'Stay Here',
  ),
);

/// The header and message of the main page's popup for the first episodes
/// of [seasons] that became playable while the menu shows.
({String header, String message}) menuReadyText(List<int> seasons) => (
  header: 'Ready to Play',
  message: seasons.length > 1
      ? 'The first episodes of ${_seasonNames(seasons)} are ready to play.'
      : '${firstEpisodes(seasons)} is ready to play. The rest of '
            '${seasonName(seasons.single)} follows while you play.',
);
