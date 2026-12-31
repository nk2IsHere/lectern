// The dialog boxes of both seasons in the menus' popup look, drawn from the
// hidden ui_dialogBox scene. DialogBox.lua sets the header, the message and
// the buttons' texts, shows the box and selects a button. It takes the
// result from the button the cursor or the keys press in the hidden scene.
// The screen draws the popup at S2's dialog box's place with the pointer
// map that moves the cursor into the hidden buttons.
import 'package:flutter/widgets.dart';

import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:prismarine_ui/prismarine_ui.dart';

import 'bound_parts.dart';
import 'popup_look.dart';

/// The agents that give the window, S2's window [LOCAL Ep201 ui_dialogBox]
/// and S1's background.
const _windows = ['ui_dialogBox_window', 'ui_dialogBox_background'];

/// The textures of the screen, loaded with the kit.
const dialogBoxTextures = ['ui_popupOverlay'];

/// The buttons from the top: the second button is above the first in both
/// seasons [LOCAL S1 and S2 ui_dialogBox.scene].
const _buttons = ['ui_dialogBox_button2', 'ui_dialogBox_button1'];

/// The dialog box of [c], null while none shows.
PopupLook? dialogBoxOf(UiScreenContext c) {
  BoundAgent? window;
  for (final name in _windows) {
    final w = BoundAgent(c, name);
    if (w.shown) window = w;
  }
  // Every dialog box of both seasons has a button. A box whose buttons have
  // gone is closing and its window would draw alone at a new size.
  if (window == null || !_buttons.any((b) => BoundAgent(c, b).shown)) {
    return null;
  }
  final overlay = BoundAgent(c, 'ui_dialogBox_overlay');
  String text(String name) {
    final t = BoundAgent(c, name);
    return t.shown ? stripMarkup(t.text).trim() : '';
  }

  return PopupLook(
    c,
    header: text('ui_dialogbox_header'),
    message: [
      text('ui_dialogbox_message'),
      text('ui_dialogBox_text'),
    ].where((t) => t.isNotEmpty).join('\n'),
    buttons: [
      for (final name in _buttons)
        if (BoundAgent(c, name) case final b when b.shown)
          (
            label: stripMarkup(b.text).trim(),
            selected:
                b.rollover ||
                b.n('uvV') > 0 ||
                (b.texture?.toLowerCase().endsWith('selected') ?? false),
            hit: name,
          ),
    ],
    alpha: window.alpha,
    overlay: overlay.shown ? overlay.alpha : 0,
  );
}

/// The pointer map of the screen `dialogBox`: the buttons draw away from
/// their hidden agents.
Offset? dialogBoxPointerMap(UiScreen screen, Size view, Offset p) {
  final c = UiScreenContext(screen, (_) {}, units: UiUnits(Offset.zero & view));
  final box = dialogBoxOf(c);
  return box == null ? null : pointerByRects(box.pairs(), p);
}

/// The widget of the screen `dialogBox`.
Widget dialogBoxScreen(UiScreenContext c) {
  final box = dialogBoxOf(c);
  final legend = BoundAgent(c, 'ui_dialogBox_legend');
  return Stack(
    children: [
      if (box != null) Positioned.fill(child: box.build()),
      if (legend.shown && legend.text.isNotEmpty)
        playStack(c, [
          boundText(legend, font: 'GameplayDisplaySmall', shadowHeight: 0),
        ]),
    ],
  );
}
