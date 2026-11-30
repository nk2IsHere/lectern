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
import 'menu_page.dart';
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
    return UiEvent('menu', tabs[i].$1, 'tab', calls);
  }

  /// The tab of the last switch, until its page shows or a moment passed. The game's way back shows the settings page for about
  /// half a second before it opens the tab's page.
  static String? _pending;
  static final _pendingSince = Stopwatch();
  static const _pendingFor = Duration(milliseconds: 1500);

  /// The tab shown: the page's, or the tab of a switch on its way.
  int get _shownTab {
    if (tab >= 0) {
      if (tabs[tab].$1 == _pending) _pending = null;
      return tab;
    }
    if (_pending == null || _pendingSince.elapsed > _pendingFor) return -1;
    return tabs.indexWhere((t) => t.$1 == _pending);
  }

  /// The page as the settings screen draws it.
  UiSettingsPage settings() {
    final shown = _shownTab;
    // The settings page's own rows wait while a switch passes through it.
    final rows = [
      if (shown == tab)
        for (final r in page.rows) _setting(r),
    ];
    return UiSettingsPage(
      path: path,
      tabs: [
        for (final (i, (id, label)) in tabs.indexed)
          UiSettingsTab(id, label, i == tab ? rows : const []),
      ],
      tab: shown,
      home: UiSettingsTab(page.prefix, page.header, rows),
      focus: page.selected,
      external: true,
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
      for (final (i, r) in page.rows.indexed) {
        out.add((
          Rect.fromLTWH(
            _pauseLeft,
            _pauseTop + i * UiSkin.listButtonSize.height,
            UiSkin.listButtonSize.width,
            UiSkin.listButtonSize.height,
          ),
          hidden(r.hit),
        ));
      }
      return out;
    }
    const l = UiSettingsLayout.left, vl = l + UiSettingsLayout.valueLeft;
    for (final (i, r) in page.rows.indexed) {
      final row = UiSettingsLayout.rowRect(i, 0);
      final value = Rect.fromLTWH(
        vl,
        row.top,
        UiSettingsLayout.valueWidth,
        row.height,
      );
      switch (r) {
        case GameMenuRow(kind: GameRowKind.slider, bar: final bar?):
          final barRect = Rect.fromLTWH(
            vl,
            row.center.dy - UiSliderBar.handle / 2,
            UiSettingsLayout.sliderWidth,
            UiSliderBar.handle,
          );
          out.add((barRect, hidden(bar)));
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
  /// buttons in the main menu's place, selected as the game selects them.
  Widget pauseList() => Stack(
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
          top: _pauseTop + i * UiSkin.listButtonSize.height,
          child: IgnorePointer(
            child: UiListButtonLook(
              label: r.label,
              selected: r.selected,
              locked: r.locked,
            ),
          ),
        ),
    ],
  );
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

/// The key map of the screen `menu`: the tab keys switch the settings'
/// tabs by the game's own commands.
UiEvent? menuKeyMap(UiScreen screen, UiKey key) {
  final c = UiScreenContext(screen, (_) {});
  final layout = MenuLayout.of(c);
  if (layout == null || layout.pause || layout.tabs.isEmpty) return null;
  final n = layout.tabs.length;
  final from = layout.tab < 0 ? (key == UiKey.tabRight ? -1 : 0) : layout.tab;
  final to = ((from + (key == UiKey.tabRight ? 1 : -1)) % n + n) % n;
  return layout.tabEvent(to);
}
