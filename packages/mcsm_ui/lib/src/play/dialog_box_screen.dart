// The dialog boxes of both seasons in S2's look, drawn from the hidden
// ui_dialogBox scene. DialogBox.lua sets the header, the message and the
// buttons' texts, shows the box and selects a button. It takes the result
// from the button the cursor or the keys press in the hidden scene. The
// screen draws S2's popup window, its buttons and the texts where the
// scene places them.
import 'package:flutter/widgets.dart';

import '../game/ui_layer.dart';
import '../theme/ui_skin.dart';
import 'bound_parts.dart';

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

/// The widget of the screen `dialogBox`.
Widget dialogBoxScreen(UiScreenContext c) {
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
        rect: w.box(),
        child: UiSliceBox(UiSkin.popupWindow, opacity: w.alpha),
      ),
    );
  }
  for (var i = 1; i <= 2; i++) {
    final b = BoundAgent(c, 'ui_dialogBox_button$i');
    if (!b.shown) continue;
    final selected =
        b.rollover || (b.texture?.toLowerCase().endsWith('selected') ?? false);
    children
      ..add(
        Positioned.fromRect(
          rect: b.box(sx: _buttonOverBox.width, sy: _buttonOverBox.height),
          child: UiSliceBox(
            UiSkin.popupButton,
            state: selected ? 1 : 0,
            opacity: b.alpha,
          ),
        ),
      )
      ..add(boundText(b, font: 'GameplayDisplayMedium', maxLines: 1));
  }
  for (final (name, font) in _texts) {
    final t = BoundAgent(c, name);
    if (t.shown && t.text.isNotEmpty) {
      children.add(boundText(t, font: font, shadowHeight: 0));
    }
  }
  return playStack(c, children);
}
