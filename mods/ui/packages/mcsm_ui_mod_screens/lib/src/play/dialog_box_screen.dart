// The dialog boxes of both seasons in S2's look, drawn from the hidden
// ui_dialogBox scene. DialogBox.lua sets the header, the message and the
// buttons' texts, shows the box and selects a button. It takes the result
// from the button the cursor or the keys press in the hidden scene. The
// screen draws S2's popup window, its buttons and the texts where the
// scene places them, S1's at S2's places (look_places.dart) with the pointer
// map that moves the cursor into S1's hidden buttons.
import 'package:flutter/widgets.dart';

import 'package:mcsm_ui/mcsm_ui.dart';
import 'bound_parts.dart';
import 'look_places.dart';

/// The agents that give the window, S2's window of 9.04 by 6.44 units
/// [LOCAL Ep201 ui_dialogBox] and S1's background of 9.6 by 5.6 units,
/// both drawn as S2's popup window over their selection box.
const _windows = ['ui_dialogBox_window', 'ui_dialogBox_background'];

/// The button of S2's dialog box over its selection box, 5.12 by 1.09 units
/// over 5 by 0.8 [LOCAL Ep201 ui_dialogBox].
const _buttonOverBox = Size(5.12 / 5, 1.09 / 0.8);

/// The texts of the box, S2's header and message and S1's one text.
const _texts = [
  ('ui_dialogbox_header', 'GameplayDisplayMedium'),
  ('ui_dialogbox_message', 'GameplayBodySmall'),
  ('ui_dialogBox_text', 'GameplayBodySmall'),
  ('ui_dialogBox_legend', 'GameplayDisplaySmall'),
];

/// The textures of the screen, loaded with the kit.
const dialogBoxTextures = ['ui_popupOverlay'];

const _buttons = ['ui_dialogBox_button1', 'ui_dialogBox_button2'];

/// The pointer map of the screen `dialogBox`: S1's buttons draw at S2's
/// places.
final dialogBoxPointerMap = lookPointerMap(_buttons, lookBoxButtons);

/// The widget of the screen `dialogBox`.
Widget dialogBoxScreen(UiScreenContext c) {
  final s1 = inLookPlaces(c);
  final children = <Widget>[];
  final overlay = BoundAgent(c, 'ui_dialogBox_overlay');
  if (overlay.shown) {
    children.add(
      Positioned.fill(
        child: UiImage(
          'ui_popupOverlay',
          opacity: overlay.alpha,
          fallback: const Color(0x99000000),
        ),
      ),
    );
  }
  for (final name in _windows) {
    final w = BoundAgent(c, name);
    if (!w.shown) continue;
    children.add(
      Positioned.fromRect(
        rect: s1 ? lookRect(c.units, lookBoxWindow) : w.box(),
        child: UiSliceBox(UiSkin.popupWindow, opacity: w.alpha),
      ),
    );
  }
  for (var i = 0; i < _buttons.length; i++) {
    final b = BoundAgent(c, _buttons[i]);
    if (!b.shown) continue;
    final selected =
        b.rollover || (b.texture?.toLowerCase().endsWith('selected') ?? false);
    final over = _buttonOverBox;
    children
      ..add(
        Positioned.fromRect(
          rect: s1
              ? lookRect(
                  c.units,
                  lookBoxButtons[i],
                  sx: over.width,
                  sy: over.height,
                )
              : b.box(sx: over.width, sy: over.height),
          child: UiSliceBox(
            UiSkin.popupButton,
            state: selected ? 1 : 0,
            opacity: b.alpha,
          ),
        ),
      )
      // S2's button text: GameplayDisplayMedium at 0.8 [LOCAL S2
      // ui_dialogBox.scene].
      ..add(
        s1
            ? lookTextIn(
                b,
                lookRect(c.units, lookBoxButtons[i]),
                font: 'GameplayDisplayMedium',
                scale: 0.8,
                maxLines: 1,
              )
            : boundText(b, font: 'GameplayDisplayMedium', maxLines: 1),
      );
  }
  for (final (name, font) in _texts) {
    final t = BoundAgent(c, name);
    if (!t.shown || t.text.isEmpty) continue;
    // S1's one text takes S2's message: GameplayBodySmall at 1.1, 7 units
    // wide, in the message's grey [LOCAL S2 ui_dialogBox.scene].
    children.add(
      s1 && name == 'ui_dialogBox_text'
          ? lookTextIn(
              t,
              lookRect(c.units, lookBoxMessage),
              font: font,
              scale: 1.1,
              width: lookBoxMessage.w,
              color: const Color(0xFF5D5D5D),
              maxLines: 4,
            )
          : boundText(t, font: font, shadowHeight: 0),
    );
  }
  return playStack(c, children);
}
