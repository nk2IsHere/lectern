part of 'game_menu.dart';

// The screens of the mods' player scripts as pages of the main menu. A page
// is in the menu while its screen is open in the scripts' UI model
// (docs/areas/player.md, "Player scripts").

/// The start of the id of a page that shows a mod's screen.
const modScreenPage = 'modscreen:';

ScriptScreens? get _scriptScreens => PlayerScripts.shared?.screens;

extension _ModScreenPages on GameMenuState {
  void _followScripts() {
    if (mounted) _refresh(_takeScreens);
  }

  /// Opens a page for each open screen without one and closes the pages of
  /// the screens that closed.
  void _takeScreens() {
    final open = _scriptScreens?.open ?? const [];
    pages.removeWhere(
      (p) =>
          p.startsWith(modScreenPage) &&
          !open.contains(p.substring(modScreenPage.length)),
    );
    for (final name in open) {
      final page = '$modScreenPage$name';
      if (!pages.contains(page)) pages.add(page);
    }
    // The row that opened a page gives way to the row of all pages.
    if ((_scriptScreens?.entries.length ?? 0) > 1 &&
        (focusOf['main']?.startsWith(modScreenPage) ?? false)) {
      focusOf['main'] = modPagesPage;
    }
  }

  /// Closes the screen of the page [page] as the player goes back. Returns
  /// false for another page.
  bool _closeModPage(String page) {
    if (!page.startsWith(modScreenPage)) return false;
    _scriptScreens?.post(
      UiEvent(page.substring(modScreenPage.length), '', 'close'),
    );
    return true;
  }

  /// The mod's screen of the page [page], or null for another page.
  Widget? _modPage(String page) {
    final mine = _scriptScreens;
    if (mine == null || !page.startsWith(modScreenPage)) return null;
    final screens = mine.menuScreens;
    final screen = screens.screens[page.substring(modScreenPage.length)];
    // The files are read as Lectern starts and after a change of the mods.
    if (screen == null) return const SizedBox.expand();
    return ModScreenView(
      screens: screens,
      screen: screen,
      ui: mine.ui,
      post: mine.post,
      keys: popup == null,
      onBack: back,
    );
  }
}

/// The page with the rows of the mods when there are more than one.
const modPagesPage = 'modpages';

/// The rows of the mods in the main menu, or one row that opens the page
/// [modPagesPage]. The main menu has room for one more row.
List<UiMenuButton> modMenuRows(GameMenuState m) {
  final rows = modPageRows(m, 'main');
  return rows.length < 2
      ? rows
      : [
          UiMenuButton(modPagesPage, 'Mod Pages', () {
            m.focusOf['main'] = modPagesPage;
            m.open(modPagesPage);
          }),
        ];
}

/// The rows of the mods on the page [from], each opening its screen.
List<UiMenuButton> modPageRows(GameMenuState m, String from) => [
  for (final e in _scriptScreens?.entries ?? const <ScriptEntry>[])
    UiMenuButton('$modScreenPage${e.screen}', plainMarkup(e.label), () {
      m.focusOf[from] = '$modScreenPage${e.screen}';
      _scriptScreens?.pick(e);
    }),
];
