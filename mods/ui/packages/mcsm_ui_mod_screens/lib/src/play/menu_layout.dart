// The pause and settings menus in play in the menus' layout: the pause
// menu's buttons as a list at the left, the settings as the tabbed screen
// of the main menu (UiSettingsScreen), over the game, dimmed, in place of
// the centred list on the dirt. The game's menus stay hidden with their
// items, texts and commands, and the game owns the focus and the values:
// the pointer map sends the game the cursor in its hidden row under a drawn
// one, the game's keys reach its hidden menu, and a tab switch runs the
// game's own commands, the page's way back and then the sibling's button
// command [LOCAL S1 and S2 Menu_Options.lua, Menu_Controls.lua,
// Menu_About.lua, Menu_Credits.lua].
import 'package:flutter/widgets.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:prismarine_ui/prismarine_ui.dart';

import 'bound_parts.dart';
import 'menu_inputs.dart';
import 'menu_page.dart';
import 'menu_player_rows.dart';
import 'popup_look.dart';

/// The settings page of each season, whose buttons are the tabs.
const _homes = ['ui_menuSettings', 'ui_menu_options'];

/// The pause menu's page in both seasons.
const _pause = 'ui_menuPause';

/// The pages the settings' buttons open: the tab's widget id and the
/// global that the page's way back calls (its legend's command).
const _pages = {
  'ui_menuControls': ('controls', 'Menu_Pop'),
  'ui_menuSettingsAudioDisplay': ('audioDisplay', 'Options_ExitSettings'),
  'ui_menuSettingsGameplay': ('gameplay', 'Options_ExitSettings'),
  'ui_menuSettingsCrowdPlay': ('crowdplay', 'Options_ExitSettings'),
  'ui_menuAbout': ('about', 'Menu_Pop'),
  'ui_menuAV': ('av', 'Menu_Pop'),
  'ui_menuGameplay': ('gameplay', 'Menu_Pop'),
  'ui_menuGraphics': ('graphics', 'Menu_Pop'),
  'ui_menuCredits': ('credits', 'Menu_Pop'),
  'ui_menuCrowdPlaySettings': ('crowdplay', 'Menu_Pop'),
  'ui_menuAccountSettings': ('account', 'Menu_Pop'),
};

/// S2's Graphics page, which Audio/Display's Advanced Display opens: its
/// parent page and its way back.
const _nested = {
  'ui_menuSettingsGraphics': (
    'ui_menuSettingsAudioDisplay',
    'Options_ExitSettings',
  ),
};

/// The globals the settings' buttons call, by widget id.
const _push = {
  'controls': 'Menu_Controls',
  'audioDisplay': 'Menu_AudioDisplay',
  'av': 'Menu_AV',
  'gameplay': 'Menu_Gameplay',
  'graphics': 'Menu_Graphics',
  'about': 'Menu_About',
  'credits': 'Menu_Credits',
  'crowdplay': 'Menu_CrowdPlayOptions',
  'account': 'Menu_AccountSettings',
};

/// The list of the pause menu, as the main menu places its list.
const _pauseLeft = 135.0, _pauseTop = 190.0;

/// The menu's layout on one frame of the screen `menu`.
final class MenuLayout {
  MenuLayout._(this.c, this.page, this.home, this.path, this.tab);

  final UiScreenContext c;
  final GameMenuPage page;

  /// The settings page of the season, null for the pause menu.
  final String? home;

  /// The headers from the pause menu's to the page's.
  final List<String> path;

  /// The tab of the page, -1 on the settings page itself.
  final int tab;

  bool get pause => home == null;

  /// The inputs that act on the page, null while the game gives none.
  late final acting = menuActingInputs(c);

  /// The game's rows and the player's rows of the page down the screen.
  late final entries = pause
      ? [for (final r in page.rows) MenuEntry.game(r)]
      : menuEntries(page.rows, UiPlayerRows.on(page.prefix));

  /// The index in [entries] of the player's row with the focus, or -1.
  late final ownFocus = ownFocusOf(page.prefix, entries);

  /// The scale of the game's own picture on a page without the game's
  /// rows, such as the controls diagram, which makes room above it for the
  /// player's rows. The picture keeps its place at the bottom of the list
  /// ([pictureAnchor]) and the panel does not show. 1 on every other page.
  late final double pictureScale = pause || page.rows.isNotEmpty
      ? 1
      : switch (entries.length) {
          0 => 1,
          final n =>
            (UiSettingsLayout.listBottom -
                    UiSettingsLayout.listTop -
                    n * UiSettingsLayout.rowPitch -
                    _pictureGap) /
                (UiSettingsLayout.listBottom - _pictureTop),
        };

  /// The place of the view that keeps its place as the picture scales: the
  /// list's bottom in the middle of the view.
  static const pictureAnchor = Alignment(
    0,
    UiSettingsLayout.listBottom / uiReferenceHeight * 2 - 1,
  );

  /// The highest the game's pictures reach in both seasons, S1's controls
  /// diagram's labels, and the room between the player's rows and the
  /// picture, in reference pixels.
  static const _pictureTop = 200.0, _pictureGap = 28.0;

  /// The tabs, the settings page's buttons by widget id and label.
  late final tabs = home == null
      ? const <(String, String)>[]
      : GameMenuPage.buttonsOf(c, home!);

  /// The layout of [c], or null while the screen shows no page of the
  /// pause or settings menus.
  static MenuLayout? of(UiScreenContext c) {
    final page = GameMenuPage.of(c);
    if (page == null) return null;
    final items = c.screen.items;
    String header(String prefix) {
      for (final n in ['${prefix}_header', '${prefix}_header_header']) {
        if (items[n]?.values['text'] case final String t when t.isNotEmpty) {
          return stripMarkup(t).trim();
        }
      }
      return '';
    }

    final paused = header(_pause);
    if (page.prefix == _pause) {
      return MenuLayout._(c, page, null, [page.header], -1);
    }
    final home = _homes
        .where(
          (h) =>
              items.containsKey('${h}_header') ||
              items.containsKey('${h}_header_header'),
        )
        .firstOrNull;
    if (home == null) return null;
    final settings = header(home);
    if (page.prefix == home) {
      return MenuLayout._(c, page, home, [paused, page.header], -1);
    }
    final nested = _nested[page.prefix];
    final top = nested?.$1 ?? page.prefix;
    final tabId = _pages[top]?.$1;
    if (tabId == null) return null;
    final layout = MenuLayout._(c, page, home, [
      paused,
      settings,
      if (nested != null) header(nested.$1),
      page.header,
    ], -1);
    final i = layout.tabs.indexWhere((t) => t.$1 == tabId);
    return MenuLayout._(c, page, home, layout.path, i);
  }

  /// Whether the item [name] of values [v] draws as the game's agent: the
  /// page's own agents draw in the layout, the old backdrop not at all.
  bool skip(String name, Map<String, Object?> v) {
    if (priorityOf(v) != page.priority) return false;
    return name.startsWith('${page.prefix}_') || isMenuBackdrop(v);
  }

  /// The globals that switch from the page to the tab [i]: the page's way
  /// back (twice from S2's Graphics page) and then the tab's button
  /// command, joined by `|`.
  String? switchTo(int i) {
    if (i < 0 || i >= tabs.length) return null;
    final nested = _nested[page.prefix];
    // The tab of S2's Graphics page is Audio/Display: its way back.
    if (i == tab) return nested?.$2;
    // On the settings page itself a tab is its button: its command alone.
    final push = _push[tabs[i].$1];
    if (push == null) return null;
    final backs = [
      if (nested != null) nested.$2,
      if (page.prefix != home) _pages[nested?.$1 ?? page.prefix]!.$2,
    ];
    return [...backs, push].join('|');
  }

  /// The input that switches to the tab [i], which the screen shows as
  /// the current tab while the game passes through the settings page.
  UiEvent? tabEvent(int i) {
    final calls = switchTo(i);
    if (calls == null) return null;
    _pending = tabs[i].$1;
    _pendingSince
      ..reset()
      ..start();
    _arrived
      ..stop()
      ..reset();
    return UiEvent('menu', tabs[i].$1, 'tab', calls);
  }

  /// The tab of the last switch, until its page shows with its rows or
  /// [_pendingFor] passed. The game's way back passes through the settings
  /// page, and a page between two pages shows no header.
  static String? _pending;
  static final _pendingSince = Stopwatch();
  static const _pendingFor = Duration(seconds: 2);

  /// The time the page of the pending tab has shown without rows.
  static final _arrived = Stopwatch();

  /// A page of the game's without rows, such as the controls diagram, ends
  /// the switch once it has shown this long.
  static const _arriving = Duration(milliseconds: 100);

  /// The page shown last with its rows, which stays while a switch is on
  /// its way.
  static UiSettingsPage? _kept;

  /// Whether a tab switch is on its way: the game runs its hidden menu
  /// faster meanwhile ([UiHurry]).
  static bool get switching =>
      _pending != null && _pendingSince.elapsed <= _pendingFor;

  /// Ends the switch under way, as the menu closing does.
  static void endSwitch() {
    _pending = null;
    _arrived
      ..stop()
      ..reset();
  }

  /// The page shown before the switch under way, with its tab bar marking
  /// the tab on its way, or null while none is.
  static UiSettingsPage? get keptPage {
    final kept = _kept;
    if (!switching || kept == null) return null;
    return _marked(kept, kept.tabs.indexWhere((t) => t.id == _pending));
  }

  /// The tab on its way, or -1.
  int get _pendingTab =>
      switching ? tabs.indexWhere((t) => t.$1 == _pending) : -1;

  /// The page as the settings screen draws it.
  UiSettingsPage settings() {
    final pending = _pendingTab;
    if (pending >= 0 && pending == tab) {
      // The page of the switch has come. Its rows show once they are there.
      if (!_arrived.isRunning) _arrived.start();
      if (page.rows.isNotEmpty || _arrived.elapsed >= _arriving) {
        _pending = null;
        _arrived
          ..stop()
          ..reset();
      }
    }
    // The page as it showed when the switch began, its row selected: the
    // game deselects the page's rows as it hides them.
    if (switching && _kept != null) return _marked(_kept!, pending);
    final shown = _page(tab);
    if (page.rows.isNotEmpty || tab >= 0) _kept = shown;
    return shown;
  }

  /// [kept] with its tab bar marking [tab].
  static UiSettingsPage _marked(UiSettingsPage kept, int tab) => UiSettingsPage(
    path: kept.path,
    tabs: kept.tabs,
    tab: kept.tab,
    marked: tab,
    home: kept.home,
    focus: kept.focus,
    external: true,
    acting: kept.acting,
    own: kept.own,
    onOwnFocus: kept.onOwnFocus,
    panel: kept.panel,
    onTab: kept.onTab,
    onBack: kept.onBack,
  );

  UiSettingsPage _page(int shown) {
    final rows = [for (final e in entries) e.row ?? _setting(e.game!)];
    final own = {
      for (final e in entries)
        if (e.row case final r?) r.id: e.decl!.option,
    };
    return UiSettingsPage(
      path: path,
      tabs: [
        for (final (i, (id, label)) in tabs.indexed)
          UiSettingsTab(id, label, i == shown ? rows : const []),
      ],
      tab: shown,
      home: UiSettingsTab(page.prefix, page.header, rows),
      focus: ownFocus >= 0 ? entries[ownFocus].row!.id : page.selected,
      external: true,
      acting: acting,
      own: own.keys.toSet(),
      onOwnFocus: (id) => UiPlayerRows.focus(page.prefix, own[id]),
      panel: pictureScale == 1,
      onTab: (i) {
        if (tabEvent(i) case final e?) c.post(e);
      },
      onBack: () {},
    );
  }

  UiSetting _setting(GameMenuRow r) {
    final description = r.selected ? page.tooltip : '';
    final disabled = r.locked ? description : null;
    void none(Object? _) {}
    return switch (r.kind) {
      GameRowKind.button => UiSettingButton(
        r.id,
        r.label,
        action: '',
        onPressed: () {},
        description: description,
        disabled: disabled,
      ),
      // A slider whose value is no number, such as Resolution, steps
      // through its values: a box with arrows whose clicks step the game's
      // slider [LOCAL S1 and S2 Menu_Options.lua, the resolution's
      // ListSlider with its DisplayValue].
      GameRowKind.slider when !_isNumber(r.value) => UiSettingCycle(
        r.id,
        r.label,
        value: r.value,
        ownClicks: true,
        onStep: (step) => c.post(
          UiEvent('menu', r.id, 'step', '${page.prefix}_${r.id}:$step'),
        ),
        description: description,
        disabled: disabled,
      ),
      GameRowKind.slider => UiSettingSlider(
        r.id,
        r.label,
        value: r.amount,
        text: r.value,
        onChanged: none,
        description: description,
        disabled: disabled,
      ),
      GameRowKind.toggle when _onOff.contains(r.value) => UiSettingCheck(
        r.id,
        r.label,
        value: r.value == _onOff.first,
        onChanged: none,
        description: description,
        disabled: disabled,
      ),
      GameRowKind.toggle => UiSettingCycle(
        r.id,
        r.label,
        value: r.value,
        onStep: none,
        description: description,
        disabled: disabled,
      ),
    };
  }

  /// The values of a toggle that draws as a checkbox, on first.
  static const _onOff = ['On', 'Off'];

  /// A slider's value that is a number, as the volumes show it, or none.
  static final _number = RegExp(r'^-?\d+([.,]\d+)?\s*%?$');
  static bool _isNumber(String v) => v.isEmpty || _number.hasMatch(v);

  /// The pairs of a drawn control's rectangle and its hidden agent's, in
  /// the reference pixels of the view.
  List<(Rect, Rect)> pairs() {
    final out = <(Rect, Rect)>[];
    Rect hidden(String item) {
      final view = c.units.screen.size;
      final b = BoundAgent(c, item).box();
      return Rect.fromLTRB(
        b.left / view.width * uiReferenceWidth,
        b.top / view.height * uiReferenceHeight,
        b.right / view.width * uiReferenceWidth,
        b.bottom / view.height * uiReferenceHeight,
      );
    }

    if (pause) {
      Rect? all;
      for (final (i, r) in page.rows.indexed) {
        final h = hidden(r.hit);
        all = all?.expandToInclude(h) ?? h;
        out.add((
          Rect.fromLTWH(
            _pauseLeft,
            _pauseTop + i * UiSkin.listButtonSize.height,
            UiSkin.listButtonSize.width,
            UiSkin.listButtonSize.height,
          ),
          h,
        ));
      }
      // The Developer entry has no hidden button. Over it the game's cursor
      // goes to a strip under the hidden buttons, where the game picks
      // nothing.
      if (UiDeveloperEntry.shown && all != null) {
        out.add((
          Rect.fromLTWH(
            _pauseLeft,
            _pauseTop + page.rows.length * UiSkin.listButtonSize.height,
            UiSkin.listButtonSize.width,
            UiSkin.listButtonSize.height,
          ),
          Rect.fromLTWH(all.left, all.bottom + 8, all.width, 4),
        ));
      }
      return out;
    }
    const l = UiSettingsLayout.left, vl = l + UiSettingsLayout.valueLeft;
    // The game's cursor over a player's row goes to a strip under the
    // game's hidden rows, where the game picks nothing.
    Rect? all;
    for (final r in page.rows) {
      final h = hidden(r.hit);
      all = all?.expandToInclude(h) ?? h;
    }
    final nothing = all == null
        ? const Rect.fromLTWH(0, 0, 4, 4)
        : Rect.fromLTWH(all.left, all.bottom + 8, all.width, 4);
    for (final (i, e) in entries.indexed) {
      final row = UiSettingsLayout.rowRect(i, 0);
      final r = e.game;
      if (r == null) {
        out.add((row, nothing));
        continue;
      }
      final value = Rect.fromLTWH(
        vl,
        row.top,
        UiSettingsLayout.valueWidth,
        row.height,
      );
      switch (r) {
        case GameMenuRow(kind: GameRowKind.slider, bar: final bar?)
            when _isNumber(r.value):
          final barRect = Rect.fromLTWH(
            vl,
            row.center.dy - UiSliderBar.handle / 2,
            UiSettingsLayout.sliderWidth,
            UiSliderBar.handle,
          );
          // S1's bar has no height in its extents. The cursor goes to the
          // handle's height along the bar, where a press takes the handle.
          var b = hidden(bar);
          if (b.height <= 0 && r.handle != null) {
            final h = hidden(r.handle!);
            b = Rect.fromLTRB(b.left, h.top, b.right, h.bottom);
          }
          out.add((barRect, b));
        case GameMenuRow(kind: GameRowKind.slider):
          // The box steps the slider by its own clicks. The cursor goes to
          // the hidden row's label, left of its bar, which a click selects
          // and does not move.
          final h = hidden(r.hit);
          out.add((
            value,
            Rect.fromLTWH(h.left, h.top, h.width * 0.3, h.height),
          ));
        case GameMenuRow(kind: GameRowKind.toggle, :final left?, :final right?)
            when !_onOff.contains(r.value):
          const e = UiCycleBox.end;
          out
            ..add((Rect.fromLTWH(vl, row.top, e, row.height), hidden(left)))
            ..add((
              Rect.fromLTWH(vl + e, row.top, value.width - e, row.height),
              hidden(right),
            ));
        case GameMenuRow(kind: GameRowKind.toggle, :final right?):
          out.add((value, hidden(right)));
        default:
          break;
      }
      out.add((row, hidden(r.hit)));
    }
    if (page.back case final back?) {
      out.add((
        const Rect.fromLTWH(
          UiSettingsLayout.left - 12,
          UiSettingsLayout.crumbTop - 8,
          640,
          72,
        ),
        hidden(back),
      ));
    }
    return out;
  }

  /// The pause menu: its header at the top left and its buttons as list
  /// buttons in the main menu's place, selected as the game selects them,
  /// and the Developer entry under them while it is shown.
  Widget pauseList() {
    final dev = UiDeveloperEntry.focused;
    UiDeveloperEntry.header = page.header;
    final h = UiSkin.listButtonSize.height;
    return Stack(
      children: [
        // The title's left edge is the buttons' left edge.
        UiAt(
          left: _pauseLeft + 6,
          top: UiSettingsLayout.crumbTop,
          child: UiText(page.header, style: UiStyles.title, maxLines: 1),
        ),
        for (final (i, r) in page.rows.indexed)
          UiAt(
            left: _pauseLeft,
            top: _pauseTop + i * h,
            child: IgnorePointer(
              child: UiListButtonLook(
                label: r.label,
                selected: r.selected && !dev,
                locked: r.locked,
              ),
            ),
          ),
        // The Developer entry is the player's own and takes Enter.
        UiHintLine(
          dev ? uiListHints() : acting?.filter(uiListHints()) ?? uiListHints(),
        ),
        if (UiDeveloperEntry.shown)
          UiAt(
            left: _pauseLeft,
            top: _pauseTop + page.rows.length * h,
            child: MouseRegion(
              onEnter: (_) => UiDeveloperEntry.focused = true,
              onExit: (_) => UiDeveloperEntry.focused = false,
              child: GestureDetector(
                onTap: () => UiDeveloperEntry.open?.call(),
                child: UiListButtonLook(
                  label: UiDeveloperEntry.label,
                  selected: dev,
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// The Developer entry's answer to [key] on the pause menu. Down from the
  /// game's last button gives it the focus, Up gives the focus back and
  /// press opens the page. Null leaves the key to the game.
  UiEvent? _developerKey(UiKey key) {
    if (!UiDeveloperEntry.shown) return null;
    const item = UiDeveloperEntry.item;
    final focused = UiDeveloperEntry.focused;
    final last = page.rows.isNotEmpty && page.rows.last.selected;
    return switch (key) {
      UiKey.down when focused => const UiEvent('menu', item, 'stay'),
      UiKey.down when last => const UiEvent('menu', item, 'focus'),
      UiKey.up when focused => const UiEvent('menu', item, 'blur'),
      UiKey.press when focused => const UiEvent('menu', item, 'open'),
      _ => null,
    };
  }
}

/// Whether the item of values [v] is the menus' old backdrop, S2's dirt,
/// S1's dirt or S1's vignette, which the layout's shade replaces.
bool isMenuBackdrop(Map<String, Object?> v) {
  final mesh = v['mesh'];
  if (mesh is! String) return false;
  final m = mesh.toLowerCase();
  return m.contains('menupause_background') ||
      m.contains('menu_pause_background') ||
      m.contains('menupause_vignette');
}

/// The priority of the menu's scene while the screen of [c] shows a menu
/// with the old backdrop, between two pages too, while no page shows its
/// header. Null without one.
double? menuUp(UiScreenContext c) {
  for (final i in c.screen.items.values) {
    if (i.values['shown'] == true && isMenuBackdrop(i.values)) {
      return switch (i.values['priority']) {
        final double p => p,
        _ => 0,
      };
    }
  }
  return null;
}

/// The game's menu darkens the game behind it [owner's menu design: the
/// game, dimmed], more at the left under the list.
const menuShade = DecoratedBox(
  decoration: BoxDecoration(
    gradient: LinearGradient(
      colors: [Color(0xD0000000), Color(0x90000000)],
      stops: [0.2, 0.7],
    ),
  ),
);

/// The pointer map of the screen `menu`: a drawn row takes the cursor into
/// its hidden row, a drawn value into the hidden arrow or bar that the game
/// reads.
Offset? menuPointerMap(UiScreen screen, Size view, Offset p) {
  final c = UiScreenContext(screen, (_) {}, units: UiUnits(Offset.zero & view));
  // A popup takes the cursor over the page under it.
  if (menuPopupOf(c) case final popup?) return pointerByRects(popup.pairs(), p);
  final layout = MenuLayout.of(c);
  if (layout == null) return null;
  Rect shares(Rect r) => Rect.fromLTRB(
    r.left / uiReferenceWidth,
    r.top / uiReferenceHeight,
    r.right / uiReferenceWidth,
    r.bottom / uiReferenceHeight,
  );
  return pointerByRects([
    for (final (drawn, hidden) in layout.pairs())
      (shares(drawn), shares(hidden)),
  ], p);
}

/// Whether the screen `menu` asks the game to step faster: a tab switch is
/// on its way through pages that the screen does not show.
bool menuSwitching(UiScreen _) => MenuLayout.switching;

/// The key map of the screen `menu`: the tab keys switch the settings'
/// tabs by the game's own commands and the other keys go to the player's
/// rows of the page ([playerRowKey]) and the pause menu's Developer entry.
UiEvent? menuKeyMap(UiScreen screen, UiKey key) {
  final c = UiScreenContext(screen, (_) {});
  final layout = MenuLayout.of(c);
  if (layout == null) return null;
  if (layout.pause) return layout._developerKey(key);
  if (key.index > UiKey.tabRight.index) {
    if (MenuLayout.switching) return null;
    return playerRowKey(
      layout.page.prefix,
      layout.entries,
      layout.page.selected,
      key,
    );
  }
  if (layout.tabs.isEmpty) return null;
  final n = layout.tabs.length;
  final at = layout._pendingTab >= 0 ? layout._pendingTab : layout.tab;
  final from = at < 0 ? (key == UiKey.tabRight ? -1 : 0) : at;
  final to = ((from + (key == UiKey.tabRight ? 1 : -1)) % n + n) % n;
  return layout.tabEvent(to);
}
