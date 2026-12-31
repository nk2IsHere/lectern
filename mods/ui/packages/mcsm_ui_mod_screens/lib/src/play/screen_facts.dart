// The facts that a mod's screen gets in the place of one of ours. The guide
// for mods lists the items and their keys (docs/modding.md, "Lectern's
// screens"), which stay as they are for the mods that read them.
import 'package:flutter/widgets.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:prismarine_ui/prismarine_ui.dart' show UiScreen;

import 'bound_parts.dart';
import 'dialog_screen.dart' show choiceSelected, dialogButtons;
import 'pad_choices.dart';
import 'page_facts.dart';
import 'play_screens.dart' show preparePlayScreen;
import 'prompt_facts.dart';

/// The screens that a mod can replace, by the names of `Player.Replace`. The
/// pause menu is the player's own and not among them.
final replaceableScreens = <String, UiReplaceable>{
  'subtitle': const UiReplaceable(['subtitle'], subtitleFacts),
  'dialog': UiReplaceable(
    const ['dialog'],
    dialogFacts,
    press: _pressChoice,
    pointer: _offChoices,
    answered: true,
  ),
  'notification': const UiReplaceable([
    'notification',
    'ui_notification',
  ], notificationFacts),
  'hud': const UiReplaceable(['health'], hudFacts),
  'prompt': const UiReplaceable(
    ['qte', 'struggle', 'pressAndHold'],
    promptFacts,
    answered: true,
    inScene: promptsInScene,
    prepare: preparePlayScreen,
  ),
  'reticle': const UiReplaceable(['reticle'], reticleFacts),
  'popup': const UiReplaceable(
    ['dialogBox', 'menu'],
    popupFacts,
    press: pressPopup,
    pointer: offPopup,
    parts: {'menu'},
    answered: true,
  ),
  'death': const UiReplaceable(
    ['death'],
    deathFacts,
    answered: true,
    prepare: preparePlayScreen,
  ),
  'inventory': const UiReplaceable(
    ['inventory'],
    inventoryFacts,
    press: pressInventory,
    pointer: offInventory,
  ),
  'crafting': const UiReplaceable(
    ['crafting'],
    craftingFacts,
    press: pressCrafting,
    answered: true,
    prepare: preparePlayScreen,
  ),
};

String _hex(Color c) =>
    '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

/// The item `line` has the `text` that the line's reveal shows by now, the
/// `whole` line and its `color`.
bool subtitleFacts(UiScreenContext c, UiFactSink set) {
  final t = BoundAgent(c, 'ui_subtitle_text');
  if (!t.shown || t.text.isEmpty) return false;
  set('line', 'text', t.text.substring(0, revealedLength(t)));
  set('line', 'whole', t.text);
  set('line', 'color', _hex(t.color));
  return true;
}

/// The list `choices` has an entry per choice with its `text`, its `number`,
/// whether it is `selected`, its `fade` of 0 to 1 and with a controller the
/// `button` that picks it. The item `timer` has the share of the time that is
/// `left` while a timer runs.
bool dialogFacts(UiScreenContext c, UiFactSink set) {
  var any = false;
  for (var i = 0; i < dialogButtons.length; i++) {
    final mouse = BoundAgent(c, dialogButtons[i]);
    final pad = BoundAgent(c, padChoiceButtons[i]);
    final b = mouse.shown ? mouse : pad;
    if (!b.shown) continue;
    any = true;
    final item = 'choices#${i + 1}';
    set(item, 'number', i + 1.0);
    set(item, 'text', b.text);
    set(item, 'selected', choiceSelected(b, pad: !mouse.shown));
    set(item, 'fade', b.alpha);
    if (!mouse.shown) set(item, 'button', const ['a', 'b', 'x', 'y'][i]);
  }
  if (!any) return false;
  final length = c.number('ui_dialog_timer', 'length');
  if (BoundAgent(c, 'ui_dialog_timerBackground').shown &&
      c.flag('ui_dialog_timer', 'playing') &&
      length > 0) {
    final time = c.number('ui_dialog_timer', 'time');
    set('timer', 'left', (1 - time / length).clamp(0.0, 1.0));
  }
  return true;
}

/// The event `choose` with a choice's item presses the hidden button of the
/// mouse's layout.
Offset? _pressChoice(UiScreenContext c, String item, String action) {
  final n = numberOf(item, 'choices');
  return action != 'choose' || n < 1 || n > dialogButtons.length
      ? null
      : middleOf(BoundAgent(c, dialogButtons[n - 1]));
}

Offset? _offChoices(UiScreen screen, Size view, Offset p) =>
    pointerOff(screen, view, p, (_) => dialogButtons);

/// The item `note` has the `text`, the `kind` (`choice`, `tutorial`, `branch`,
/// `codex`, `relationship`, `move` or empty) and the `fade` of 0 to 1.
bool notificationFacts(UiScreenContext c, UiFactSink set) {
  void note(String kind, String text, double fade) {
    set('note', 'kind', kind);
    set('note', 'text', text);
    set('note', 'fade', fade);
  }

  // Season One's own scene.
  final back = BoundAgent(c, 'ui_notification_background');
  for (final kind in const ['choice', 'tutorial']) {
    final t = BoundAgent(c, 'ui_notification_${kind}Text');
    if (!t.shown || t.text.isEmpty) continue;
    note(kind, t.text, back.shown ? back.alpha : t.alpha);
    return true;
  }
  final text = c.text('text', 'text');
  final alpha = c.number('text', 'alpha', 1).clamp(0.0, 1.0);
  if (c.flag('text', 'visible') && text.isNotEmpty && alpha > 0) {
    final node = c.text('text', 'node');
    var kind = '';
    for (final k in const [
      'choice',
      'tutorial',
      'branch',
      'codex',
      'relationship',
    ]) {
      if (node.isNotEmpty && c.text(k, 'node') == node) kind = k;
    }
    note(kind, text, alpha);
    return true;
  }
  final move = c.number('move', 'alpha', 1).clamp(0.0, 1.0);
  // The icon's parent stays visible. One of its three icons shows with it.
  final icon = const [
    'controller',
    'keyboard',
    'touch',
  ].any((k) => c.flag('move', k));
  if (!icon || !c.flag('move', 'visible') || move <= 0) return false;
  note('move', '', move);
  return true;
}

/// The hearts of the player.
const _hearts = 10;

/// The item `health` has the `hearts` that are left in steps of a half and
/// the `most` that there can be.
bool hudFacts(UiScreenContext c, UiFactSink set) {
  var any = false;
  for (var i = 1; i <= _hearts && !any; i++) {
    any = BoundAgent(c, 'ui_health_heart$i').shown;
  }
  final left = c.value('player', 'hearts');
  if (!any || left is! double) return false;
  set('health', 'hearts', left.clamp(0.0, _hearts.toDouble()));
  set('health', 'most', _hearts.toDouble());
  return true;
}
