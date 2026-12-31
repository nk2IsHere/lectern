// The facts of the popups, the death screen, the inventory and the crafting
// table's pages for a mod's screen in their place. A press of one of their
// buttons is a click on the game's hidden button, whose place the facts take
// from the button's selection box.
import 'package:flutter/widgets.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:prismarine_ui/prismarine_ui.dart' show UiScreen;

import 'bound_parts.dart';
import 'dialog_box_screen.dart' show dialogBoxOf;
import 'popup_look.dart';

/// The middle of the selection box of [b] in shares of the view, or null for an
/// agent that takes no click.
Offset? middleOf(BoundAgent b) {
  if (!b.shown || !b.hasBox) return null;
  final at = b.box().center, view = b.c.units.screen.size;
  return Offset(at.dx / view.width, at.dy / view.height);
}

/// Keeps the cursor out of the selection boxes of the agents [names] of
/// [screen], which nothing draws. A click would press them.
Offset? pointerOff(
  UiScreen screen,
  Size view,
  Offset p,
  Iterable<String> Function(UiScreenContext c) names,
) {
  final c = UiScreenContext(screen, (_) {}, units: UiUnits(Offset.zero & view));
  Rect shares(Rect r) => Rect.fromLTRB(
    r.left / view.width,
    r.top / view.height,
    r.right / view.width,
    r.bottom / view.height,
  );
  return pointerByRects([
    for (final name in names(c))
      if (BoundAgent(c, name) case final b when b.shown && b.hasBox)
        (Rect.zero, shares(b.box())),
  ], p);
}

/// The number of the entry [item] of the list [list], or 0 for another item.
int numberOf(String item, String list) => item.startsWith('$list#')
    ? int.tryParse(item.substring(list.length + 1)) ?? 0
    : 0;

PopupLook? _popupOf(UiScreenContext c) => dialogBoxOf(c) ?? menuPopupOf(c);

/// The item `popup` has the `title`, which can be empty, the `text` and the
/// `fade`. The list `buttons` has the buttons from the top, each with its
/// `number`, its `label` and whether it is `selected`.
bool popupFacts(UiScreenContext c, UiFactSink set) {
  final popup = _popupOf(c);
  if (popup == null) return false;
  set('popup', 'title', popup.header);
  set('popup', 'text', popup.message);
  set('popup', 'fade', popup.alpha);
  for (final (i, b) in popup.buttons.indexed) {
    set('buttons#${i + 1}', 'number', i + 1.0);
    set('buttons#${i + 1}', 'label', b.label);
    set('buttons#${i + 1}', 'selected', b.selected);
  }
  return true;
}

/// The event `press` of a button.
Offset? pressPopup(UiScreenContext c, String item, String action) {
  final n = numberOf(item, 'buttons');
  final buttons = _popupOf(c)?.buttons;
  if (action != 'press' || buttons == null || n < 1 || n > buttons.length) {
    return null;
  }
  return middleOf(BoundAgent(c, buttons[n - 1].hit));
}

Offset? offPopup(UiScreen screen, Size view, Offset p) => pointerOff(
  screen,
  view,
  p,
  (c) => [for (final b in _popupOf(c)?.buttons ?? const []) b.hit],
);

/// The item `death` has the `title`, which Season Two has in its picture and
/// not as a text, the `text` below it, the `fade` of these and the opacity of
/// the `black` that the game lays over everything at the start of Season One's.
bool deathFacts(UiScreenContext c, UiFactSink set) {
  final below = BoundAgent(c, 'ui_death_continue');
  if (!below.shown && !BoundAgent(c, 'ui_death_background').shown) return false;
  final title = BoundAgent(c, 'ui_death_title');
  if (title.shown && title.text.isNotEmpty) set('death', 'title', title.text);
  if (below.shown) set('death', 'text', below.text);
  final fade = below.shown ? below.alpha * below.n('textAlpha', 1) : 1.0;
  set('death', 'fade', fade.clamp(0.0, 1.0));
  final black = BoundAgent(c, 'ui_death_fillForeground');
  set('death', 'black', black.shown ? black.alpha : 0.0);
  return true;
}

/// The places of the inventory's column.
const _places = 10;

String _icon(int i) => 'ui_inventory_icon$i';

/// Whether the agent [name] draws its picture [texture], which the model has as
/// a flag in Season One and as the picture's name in Season Two.
bool _draws(UiScreenContext c, String name, String texture) =>
    switch (c.value(name, 'tex.$texture')) {
      final bool on => on,
      final String t => t.isNotEmpty,
      _ => false,
    };

/// The list `things` has what the player carries from the top, each with its
/// `number`, its `picture` for the widget Picture, its `count` and whether it is
/// `selected`. The game names one thing at a time, and that one has its `name`.
bool inventoryFacts(UiScreenContext c, UiFactSink set) {
  var any = false;
  final label = BoundAgent(c, 'ui_inventory_text');
  final named = label.shown && label.n('textAlpha', 1) > 0;
  for (var i = 1; i <= _places; i++) {
    final t = BoundAgent(c, _icon(i));
    if (!t.shown) continue;
    any = true;
    final item = 'things#$i';
    set(item, 'number', i.toDouble());
    set(item, 'picture', c.text(_icon(i), 'tex.ui_inventory_icon'));
    set(item, 'count', double.tryParse(t.text) ?? 1.0);
    set(item, 'selected', _draws(c, _icon(i), 'ui_inventory_cellSelected'));
    set(item, 'fade', t.alpha);
    // The name hangs on the thing that it is for.
    if (named && (label.at.dy - t.at.dy).abs() < t.unitY * 0.2) {
      set(item, 'name', label.text);
    }
  }
  final more = BoundAgent(c, 'ui_inventory_moreButton');
  if (any && more.shown) set('more', 'shown', true);
  return any;
}

/// The event `press` of a thing, or of the item `more` for the next page.
Offset? pressInventory(UiScreenContext c, String item, String action) {
  if (action != 'press') return null;
  if (item == 'more') return middleOf(BoundAgent(c, 'ui_inventory_moreButton'));
  final n = numberOf(item, 'things');
  return n < 1 || n > _places ? null : middleOf(BoundAgent(c, _icon(n)));
}

Offset? offInventory(UiScreen screen, Size view, Offset p) => pointerOff(
  screen,
  view,
  p,
  (_) => [
    for (var i = 1; i <= _places; i++) _icon(i),
    'ui_inventory_moreButton',
  ],
);

/// The buttons of the crafting table's pages with their names for a mod
/// [LOCAL S1 and S2 Crafting.lua].
const _craftingButtons = [
  ('recipes', 'ui_crafting_recipeButton'),
  ('create', 'ui_crafting_promptConfirm'),
  ('create', 'ui_crafting_confirmButton'),
  ('before', 'ui_crafting_recipeArrowTouchLeft'),
  ('next', 'ui_crafting_recipeArrowTouchRight'),
  ('close', 'ui_crafting_exitRecipeButton'),
  ('leave', 'ui_crafting_backOutButton'),
];

/// The texture of the recipe's place [slot], counted from the lower left. Season
/// One has nine names, Season Two one name on nine parts of the mesh.
String _slot(UiScreenContext c, int slot) {
  const page = 'ui_crafting_recipe', holder = 'tex.ui_crafting_recipeHolder';
  final one = c.value(page, '$holder${slot + 1}');
  final t = one is String && (slot > 0 || one.isNotEmpty)
      ? one
      : c.value(page, slot == 0 ? '${holder}1' : '${holder}1#$slot');
  // A place without a picture of its own has the mesh's.
  return t is String && !t.toLowerCase().startsWith('ui_crafting_recipeholder')
      ? t
      : '';
}

/// The item `recipe` has the `title` while the page of the recipes is open, and
/// the list `cells` its nine places from the upper left with their `picture`,
/// which is empty for a place that stays empty. The list `buttons` has the
/// `name` of each button, `recipes`, `create`, `before`, `next`, `close` or
/// `leave`, its `label` and its place. The item `hand` has the place of the
/// cursor and the `count` of what it carries.
bool craftingFacts(UiScreenContext c, UiFactSink set) {
  var any = false;
  final page = BoundAgent(c, 'ui_crafting_recipe');
  if (page.shown) {
    any = true;
    final title = BoundAgent(c, 'ui_crafting_recipeHeader');
    set('recipe', 'title', title.shown ? stripMarkup(title.text).trim() : '');
    set('recipe', 'fade', page.alpha);
    for (var i = 0; i < 9; i++) {
      set('cells#${i + 1}', 'number', i + 1.0);
      set('cells#${i + 1}', 'picture', _slot(c, (2 - i ~/ 3) * 3 + i % 3));
    }
  }
  for (final (i, (name, agent)) in _craftingButtons.indexed) {
    final b = BoundAgent(c, agent);
    if (!b.shown) continue;
    any = true;
    final item = 'buttons#${i + 1}';
    set(item, 'name', name);
    set(item, 'label', stripMarkup(b.text).trim());
    set(item, 'selected', b.rollover);
    set(item, 'x', b.n('x', 0.5));
    set(item, 'y', b.n('y', 0.5));
    set(item, 'fade', b.alpha);
  }
  final hand = BoundAgent(c, 'ui_crafting_cursor');
  if (hand.shown) {
    any = true;
    set('hand', 'x', hand.n('x', 0.5));
    set('hand', 'y', hand.n('y', 0.5));
    set('hand', 'count', double.tryParse(hand.text) ?? 1.0);
  }
  return any;
}

/// The event `press` of a button. The hidden buttons still take a click at their
/// places, since the hand follows the game's cursor and may not jump away.
Offset? pressCrafting(UiScreenContext c, String item, String action) {
  final n = numberOf(item, 'buttons');
  return action != 'press' || n < 1 || n > _craftingButtons.length
      ? null
      : middleOf(BoundAgent(c, _craftingButtons[n - 1].$2));
}
