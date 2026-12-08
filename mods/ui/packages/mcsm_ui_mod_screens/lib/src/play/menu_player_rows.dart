// The player's own rows among the game's rows of a settings page in play
// (UiPlayerRows). The game keeps its hidden selection while a player's row
// has the focus. The keys move the focus from the game's row before a
// player's row into it and out again, and a player's row takes the keys
// that change its value.
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:prismarine_ui/prismarine_ui.dart';

import 'menu_page.dart';

/// One row of a settings page in play: the game's row [game] or the
/// player's row [row] of the declaration [decl].
final class MenuEntry {
  const MenuEntry.game(GameMenuRow this.game) : decl = null, row = null;
  const MenuEntry.player(UiPlayerRow this.decl, UiSetting this.row)
    : game = null;

  final GameMenuRow? game;
  final UiPlayerRow? decl;
  final UiSetting? row;
}

/// The rows of a page down the screen: the game's [rows] in their order,
/// each player's row of [own] after the game's row that its declaration
/// gives and the others after the game's last row.
List<MenuEntry> menuEntries(
  List<GameMenuRow> rows,
  List<(UiPlayerRow, UiSetting)> own,
) {
  if (own.isEmpty) return [for (final r in rows) MenuEntry.game(r)];
  final ids = {for (final r in rows) r.id};
  return [
    for (final r in rows) ...[
      MenuEntry.game(r),
      for (final (d, row) in own)
        if (d.after == r.id) MenuEntry.player(d, row),
    ],
    for (final (d, row) in own)
      if (!ids.contains(d.after)) MenuEntry.player(d, row),
  ];
}

/// The index in [entries] of the player's row that has the focus on the
/// page [page]: the focused one ([UiPlayerRows.focused]), else the first
/// one on a page without the game's rows, else -1.
int ownFocusOf(String page, List<MenuEntry> entries) {
  final f = UiPlayerRows.focused;
  if (f != null && f.page == page) {
    final i = entries.indexWhere((e) => e.decl?.option == f.option);
    if (i >= 0) return i;
  }
  if (entries.any((e) => e.game != null)) return -1;
  return entries.indexWhere((e) => e.row != null);
}

/// The input of the player's rows of the page [page] for [key], or null to
/// leave the key to the game. [selected] is the id of the game's selected
/// row. Up and down move the focus between a player's row and its
/// neighbours, left and right change its value and press presses it. Down
/// from a player's row to the game's row after it gives the focus back and
/// passes the key on to the game, whose selection is still on the row
/// before.
UiEvent? playerRowKey(
  String page,
  List<MenuEntry> entries,
  String? selected,
  UiKey key,
) {
  if (!entries.any((e) => e.row != null)) return null;
  final at = ownFocusOf(page, entries);
  UiEvent event(String action, MenuEntry e, [String? more]) => UiEvent(
    'menu',
    UiPlayerRows.item,
    action,
    [page, e.decl!.option, ?more].join('|'),
  );
  if (at < 0) {
    // The game's selection has the focus. A player's row next to the
    // selected row takes it on the key towards it.
    final i = entries.indexWhere((e) => e.game?.id == selected);
    if (i < 0) return null;
    final to = switch (key) {
      UiKey.down => i + 1,
      UiKey.up => i - 1,
      _ => -1,
    };
    if (to < 0 || to >= entries.length || entries[to].row == null) {
      return null;
    }
    return event('focus', entries[to]);
  }
  final own = entries[at];
  const stay = UiEvent('menu', UiPlayerRows.item, 'stay');
  final to = at + (key == UiKey.up ? -1 : 1);
  return switch (key) {
    UiKey.left => event('step', own, '-1'),
    UiKey.right => event('step', own, '1'),
    UiKey.press => event('press', own),
    UiKey.up || UiKey.down when to < 0 || to >= entries.length => stay,
    UiKey.up ||
    UiKey.down when entries[to].row != null => event('focus', entries[to]),
    // The game's selection is on the game's row before the player's rows.
    // Up shows it again and down moves it on.
    UiKey.up => const UiEvent('menu', UiPlayerRows.item, 'blur'),
    UiKey.down => const UiEvent('menu', UiPlayerRows.item, 'leave'),
    UiKey.tabLeft || UiKey.tabRight => null,
  };
}
