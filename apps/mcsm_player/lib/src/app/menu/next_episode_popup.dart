// The popup over the main menu at the end of an episode, which asks before
// the next episode starts: the player may stop between episodes.
import 'package:flutter/widgets.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

import '../setup/setup_texts.dart' show seasonName;
import 'episode_pages.dart' show episodeTitles, plainTitle;
import 'game_menu.dart';

/// Offers [next], the episode after the one that ended, over the menu of
/// [menu] once it shows: its kit may still load, for at most 600 frames
/// while [still] holds. Next Episode starts it as the end of the episode
/// did before, Main Menu closes the popup over the main page.
void offerNextEpisode(
  GlobalKey<GameMenuState> menu,
  MenuStart next,
  bool Function() still, [
  int tries = 0,
]) {
  if (!still() || tries > 600) return;
  final m = menu.currentState;
  if (m == null || !m.mounted) {
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => offerNextEpisode(menu, next, still, tries + 1),
    );
    return;
  }
  final e = next.entry;
  final title = plainTitle(episodeTitles(m, e).$2);
  final name = '${seasonName(e.season)}, Episode ${e.number}';
  m.showPopup((
    header: 'Episode Complete',
    message:
        'Next is ${title.isEmpty ? name : '$name: $title'}. Play it now, or '
        'go back to the main menu?',
    buttons: [
      UiPopupButton('Next Episode', () {
        m.back();
        m.widget.onStart(next);
      }),
      UiPopupButton('Main Menu', m.back),
    ],
  ));
}
