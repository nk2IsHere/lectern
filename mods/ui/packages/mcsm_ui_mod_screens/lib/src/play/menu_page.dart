// The page of the game's menus that the screen `menu` shows, read from the
// mirror of the hidden menu scene: the game's Menu_* framework clones each
// widget of a page as agents named `<page>_<widget>_<part>` (MenuStack.lua
// subname), so the page's header, its rows with their labels, values and
// selection, its tooltip and its way back are found by their names
// [LOCAL S1 and S2 Menu_Pause.lua, Menu_Options.lua, MenuStack.lua].
import 'dart:ui';

import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:prismarine_ui/prismarine_ui.dart';

import 'bound_parts.dart';

/// The kind of a row of a game's menu page.
enum GameRowKind { button, toggle, slider }

/// One row of a game's menu page: the widget [id], its [label] and [value]
/// as the game shows them, the slider's [amount] from 0 to 1 by its handle,
/// and the item of its hit box, [hit].
final class GameMenuRow {
  const GameMenuRow({
    required this.id,
    required this.kind,
    required this.label,
    required this.value,
    required this.hit,
    required this.selected,
    required this.locked,
    this.amount = 0,
    this.left,
    this.right,
    this.bar,
    this.handle,
  });

  final String id;
  final GameRowKind kind;
  final String label, value;
  final String hit;
  final bool selected, locked;
  final double amount;

  /// The items of a toggle's arrows and of a slider's bar and handle, for
  /// the pointer map.
  final String? left, right, bar, handle;
}

/// The game's menu page that shows: its agent [prefix] (`ui_menuPause`,
/// `ui_menuSettingsAudioDisplay`), its [header], its [rows] from the top,
/// the focused row's [tooltip], the item of its way back and the
/// [priority] of the menu's scene.
final class GameMenuPage {
  const GameMenuPage({
    required this.prefix,
    required this.header,
    required this.rows,
    required this.tooltip,
    required this.back,
    required this.priority,
  });

  final String prefix, header, tooltip;
  final String? back;
  final List<GameMenuRow> rows;
  final double priority;

  String? get selected => rows.where((r) => r.selected).firstOrNull?.id;

  /// The page shown in [c]'s screen, or null while no page of the menu's
  /// list shows its header.
  static GameMenuPage? of(UiScreenContext c) {
    final items = c.screen.items;
    String? prefix;
    var header = '';
    var priority = 0.0;
    for (final MapEntry(:key, :value) in items.entries) {
      final v = value.values;
      if (v['shown'] != true) continue;
      final p = _headerPrefix(key);
      if (p == null) continue;
      final text = v['text'];
      if (text is! String || text.isEmpty) continue;
      final pr = priorityOf(v);
      // The popups' headers draw over the menu at their own priorities.
      if (prefix != null && pr > priority) continue;
      prefix = p;
      header = stripMarkup(text).trim();
      priority = pr;
    }
    if (prefix == null) return null;
    return GameMenuPage(
      prefix: prefix,
      header: header,
      rows: _rows(c, prefix, priority),
      tooltip: _tooltip(c, prefix),
      back: _shownItem(items, '${prefix}_legendButton_back'),
      priority: priority,
    );
  }

  /// The labels of the buttons of the hidden or shown page [prefix], by
  /// widget id, in their order from the top: the tabs of its subpages.
  static List<(String, String)> buttonsOf(UiScreenContext c, String prefix) {
    final out = <(String, String, double)>[];
    final start = '${prefix}_';
    for (final MapEntry(:key, :value) in c.screen.items.entries) {
      if (!key.startsWith(start) || !key.endsWith('_label')) continue;
      final id = key.substring(start.length, key.length - '_label'.length);
      if (id.contains('_') || id == 'header') continue;
      if (!c.screen.items.containsKey('$start${id}_button')) continue;
      final text = value.values['text'];
      if (text is! String || text.isEmpty) continue;
      final y = value.values['y'];
      out.add((id, stripMarkup(text).trim(), y is double ? y : 0));
    }
    out.sort((a, b) => a.$3.compareTo(b.$3));
    return [for (final (id, label, _) in out) (id, label)];
  }
}

/// The scene priority of an item's values [v], 0 when unbound.
double priorityOf(Map<String, Object?> v) => switch (v['priority']) {
  final double p => p,
  _ => 0,
};

/// The page prefix of a header item, S2's `<page>_header` and S1's
/// `<page>_header_header`.
String? _headerPrefix(String item) {
  if (item.endsWith('_header_header')) {
    return item.substring(0, item.length - '_header_header'.length);
  }
  if (item.endsWith('_header')) {
    return item.substring(0, item.length - '_header'.length);
  }
  return null;
}

String? _shownItem(Map<String, UiItem> items, String name) =>
    items[name]?.values['shown'] == true ? name : null;

String _tooltip(UiScreenContext c, String prefix) {
  for (final name in [
    '${prefix}_tooltipDisplay',
    '${prefix}_tooltipDisplay_label',
  ]) {
    final v = c.screen.items[name]?.values;
    if (v == null || v['shown'] != true) continue;
    if (v['text'] case final String t when t.isNotEmpty) {
      return stripMarkup(t).trim();
    }
  }
  return '';
}

/// The parts of a row's widget that the page reads.
const _parts = {
  'button',
  'label',
  'value',
  'arrowLeft',
  'arrowRight',
  'background',
  'fill',
  'handle',
};

List<GameMenuRow> _rows(UiScreenContext c, String prefix, double priority) {
  final items = c.screen.items;
  final start = '${prefix}_';
  final parts = <String, Map<String, String>>{};
  for (final MapEntry(:key, :value) in items.entries) {
    if (!key.startsWith(start) || value.values['shown'] != true) continue;
    if (priorityOf(value.values) != priority) continue;
    final rest = key.substring(start.length);
    final cut = rest.lastIndexOf('_');
    if (cut <= 0) continue;
    final part = rest.substring(cut + 1);
    if (!_parts.contains(part)) continue;
    final id = rest.substring(0, cut);
    if (id == 'legendButton' || id == 'tooltipDisplay') continue;
    (parts[id] ??= {})[part] = key;
  }
  final rows = <(GameMenuRow, double)>[];
  for (final MapEntry(key: id, value: p) in parts.entries) {
    // The item that the game hit-tests and selects: S2's button, S1's
    // toggle label (its row mesh), S1's slider label, which its select
    // chore marks [LOCAL S1 UI_ListSlider.lua, ui_listSlider_select], or
    // the background.
    final hit = [
      p['button'],
      if (_hasMesh(items, p['label']) || p['handle'] != null) p['label'],
      p['background'],
    ].whereType<String>().where((n) => BoundAgent(c, n).hasBox).firstOrNull;
    if (hit == null) continue;
    final label = p['label'] == null ? '' : BoundAgent(c, p['label']!).text;
    final value = p['value'] == null ? '' : BoundAgent(c, p['value']!).text;
    final kind = p['handle'] != null
        ? GameRowKind.slider
        : p['value'] != null || p['arrowLeft'] != null || _isToggle(items, hit)
        ? GameRowKind.toggle
        : GameRowKind.button;
    // S1's toggles and the sliders of both seasons show the value in the
    // label, `Master Volume : 10`.
    var shownLabel = stripMarkup(label).trim();
    var shownValue = stripMarkup(value).trim();
    final colon = shownLabel.lastIndexOf(' : ');
    if (shownValue.isEmpty && colon > 0 && kind != GameRowKind.button) {
      shownValue = shownLabel.substring(colon + 3).trim();
      shownLabel = shownLabel.substring(0, colon).trim();
    }
    final v = BoundAgent(c, hit).n('uvV');
    final bar = p['background'] != hit ? p['background'] : null;
    // A row shows its state in the list button's atlas rows: normal,
    // selected, locked, locked and selected, a quarter of the texture
    // apart. S1's slider label, a text, shows it in its text colour.
    final byText = hit == p['label'] && !_hasMesh(items, hit);
    rows.add((
      GameMenuRow(
        id: id,
        kind: kind,
        label: shownLabel,
        value: shownValue,
        hit: hit,
        selected: byText
            ? _selectedText(BoundAgent(c, hit).color)
            : (v * 4).round() % 2 == 1,
        locked: !byText && (v * 4).round() >= 2,
        amount: _amount(c, p['handle'], bar ?? hit),
        left: p['arrowLeft'],
        right: p['arrowRight'],
        bar: bar,
        handle: p['handle'],
      ),
      BoundAgent(c, hit).at.dy,
    ));
  }
  rows.sort((a, b) => a.$2.compareTo(b.$2));
  return [for (final (r, _) in rows) r];
}

/// Whether a label's text colour is the selected one, the yellow of S1's
/// select chore (1, 1, 0.6) against the grey 0.87 of its deselect chore
/// [LOCAL S1 ui_listSlider_select, ui_listSlider_deselect].
bool _selectedText(Color c) => c.b < c.g - 0.15;

bool _hasMesh(Map<String, UiItem> items, String? name) =>
    name != null && items[name]?.values['mesh'] is String;

bool _isToggle(Map<String, UiItem> items, String hit) =>
    switch (items[hit]?.values['mesh']) {
      final String m => m.toLowerCase().contains('toggle'),
      _ => false,
    };

/// The slider's share by its handle's centre along its bar's box.
double _amount(UiScreenContext c, String? handle, String bar) {
  if (handle == null) return 0;
  final b = BoundAgent(c, bar).box();
  final h = BoundAgent(c, handle).box();
  if (b.width <= 0) return 0;
  final run = Rect.fromLTRB(
    b.left + h.width / 2,
    b.top,
    b.right - h.width / 2,
    b.bottom,
  );
  if (run.width <= 0) return 0;
  return ((h.center.dx - run.left) / run.width).clamp(0.0, 1.0);
}
