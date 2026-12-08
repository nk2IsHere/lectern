// The player's own rows on the game's settings pages in play, beside the
// game's rows. A declaration (settings_rows.yml) puts one of the player's
// options on a page. The menu's screen draws the row with the game's rows,
// its key map moves the focus over both and the player answers the row's
// events, which the game does not receive.
import 'package:flutter/foundation.dart';

import '../settings/settings_data.dart';
import '../settings/settings_rows.dart';
import '../theme/ui_sounds.dart';

/// One declared row: the player's option [option] on the game's page
/// [page], the agent prefix of the page such as `ui_menuControls`. It shows
/// after the game's row [after], or after the page's rows without it.
@immutable
final class UiPlayerRow {
  const UiPlayerRow({required this.page, required this.option, this.after});

  final String page, option;
  final String? after;
}

/// The player's rows of the session and their focus. Events of the screen
/// `menu` with the item [item] are the player's.
abstract final class UiPlayerRows {
  static const item = 'playerRow';

  /// The rows that the session's season declares, in their order.
  static List<UiPlayerRow> declared = const [];

  /// Gives the row of the player's option [option], or null for an option
  /// that the player does not have. The player sets it.
  static UiSetting? Function(String option) rowOf = _none;
  static UiSetting? _none(String _) => null;

  /// The page and the option of the row that has the focus, or null while
  /// the game's selection has it.
  static ({String page, String option})? focused;

  /// Counts the changes of the focus and of the rows' values. The menu's
  /// screen draws again on each.
  static final changed = ValueNotifier<int>(0);

  /// Returns the rows of [page] that the player has, with their
  /// declarations, in their declared order.
  static List<(UiPlayerRow, UiSetting)> on(String page) => [
    for (final d in declared)
      if (d.page == page)
        if (rowOf(d.option) case final row?) (d, row),
  ];

  /// Gives the focus to [option] of [page], or back to the game's selection
  /// for null.
  static void focus(String page, String? option) {
    final to = option == null ? null : (page: page, option: option);
    if (to == focused) return;
    focused = to;
    changed.value++;
  }

  /// Notes a change of a row's value.
  static void notify() => changed.value++;

  /// Answers the [action] of an event of the screen `menu` with the
  /// sounds of [sounds]. [value] is the page and the option of the row,
  /// joined by `|`, with the step of `step` after another `|`. Returns
  /// whether the key of the event stays with the player. `leave` gives the
  /// focus back and passes the key on to the game, which moves its own
  /// selection with it.
  static bool answer(String action, String? value, UiSounds sounds) {
    final parts = (value ?? '').split('|');
    final row = parts.length > 1 ? rowOf(parts[1]) : null;
    switch (action) {
      case 'focus' when parts.length > 1:
        sounds.play(UiSound.select);
        focus(parts[0], parts[1]);
      case 'blur':
        sounds.play(UiSound.select);
        focus('', null);
      case 'leave':
        focus('', null);
        return false;
      case 'step' when row != null && parts.length > 2:
        uiStepSetting(row, int.tryParse(parts[2]) ?? 0, sounds);
        notify();
      case 'press' when row != null:
        uiPressSetting(row);
        notify();
    }
    return true;
  }
}
