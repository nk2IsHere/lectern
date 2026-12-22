// The dialog choices of the game's console layout, which both seasons show
// while a pad plays. The buttons ui_dialog_controller1 to 4 are picked by the
// pad's A, B, X and Y [LOCAL GameDialog.lua, DialogChoices.lua
// Dialog_OnButtonA to Dialog_OnButtonY]. They draw as S2's choice buttons at
// the places of the mouse layout, each with the glyph of its pad button in
// the style of the pad in use, a disc half over the button's left end. A
// button that the player bound to another shows that one's glyph.
import 'package:flutter/widgets.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

import 'bound_parts.dart';
import 'look_places.dart';

/// The console layout's buttons in their order.
const padChoiceButtons = [
  'ui_dialog_controller1',
  'ui_dialog_controller2',
  'ui_dialog_controller3',
  'ui_dialog_controller4',
];

/// The pad's button of each choice button, A, B, X and Y.
const padChoiceInputs = [
  UiInput.pad(0),
  UiInput.pad(1),
  UiInput.pad(2),
  UiInput.pad(3),
];

/// The text colour of a choice that is not pressed. The press chores key
/// another colour while they play [LOCAL S1 and S2
/// ui_dialog_controllerPress.chore, ui_text.prop].
const _restColor = 0xDFDFDF;

/// Whether the press chore of the choice button [b] plays.
bool padChoicePressed(BoundAgent b) =>
    (b.color.toARGB32() & 0xFFFFFF) != _restColor;

/// The glyph's height in UI units.
const _glyph = 0.44;

/// The place of S2's console layout's centre while the dialog's parent is
/// 0.8 units up, where the mouse layout's places were taken. It is the
/// parent plus the layout's parent at -3.55 plus the centre's 0.3 [LOCAL S2
/// ui_dialog.scene].
const _centerY = 0.8 - 3.55 + 0.3;

/// The shown buttons of the console layout, by button.
List<bool> padChoicesShown(UiScreenContext c) => [
  for (final b in padChoiceButtons) BoundAgent(c, b).shown,
];

/// The console layout's choices of [c], [shown] by button, at the mouse
/// layout's places of [placed]'s buttons ([shown] without it) with their pad
/// glyphs. [button] and [selected] are S2's button pictures, [over] the
/// button picture's size over its box.
Iterable<Widget> padChoices(
  UiScreenContext c,
  List<bool> shown, {
  List<bool>? placed,
  required UiSlice button,
  required UiSlice selected,
  required Size over,
}) sync* {
  final places = lookChoicesFor(placed ?? shown);
  final u = c.units;
  // S2 moves the dialog's parent up over the subtitles and down without a
  // timer [LOCAL S2 DialogChoices.lua SetParentPosition]. The console
  // layout's centre gives the move. S1's choices keep S2's places.
  final center = BoundAgent(c, 'ui_dialog_controllerCenter');
  final dy = !inLookPlaces(c) && center.shown
      ? center.at.dy - u.at(0, _centerY).dy
      : 0.0;
  for (var i = 0; i < padChoiceButtons.length; i++) {
    if (!shown[i]) continue;
    final b = BoundAgent(c, padChoiceButtons[i]);
    final box = lookRect(u, places[i]).shift(Offset(0, dy));
    final pressed = padChoicePressed(b);
    yield Positioned.fromRect(
      rect: Rect.fromCenter(
        center: box.center,
        width: box.width * over.width,
        height: box.height * over.height,
      ),
      child: UiSliceBox(pressed ? selected : button, opacity: b.alpha),
    );
    final glyph = Rect.fromCenter(
      center: Offset(box.left, box.center.dy),
      width: u.px(_glyph),
      height: u.px(_glyph),
    );
    // The text in the rest of the button, GameplayBodySmall at 0.95 as on
    // S2's mouse buttons [LOCAL S2 ui_dialog.scene].
    final text = Rect.fromLTRB(
      glyph.right + u.px(0.06),
      box.top,
      box.right - u.px(0.1),
      box.bottom,
    );
    yield lookTextIn(
      b,
      text,
      font: 'GameplayBodySmall',
      scale: 0.95,
      width: text.width / u.scale,
    );
    yield Positioned.fromRect(
      rect: glyph,
      child: Opacity(
        opacity: b.alpha,
        child: FittedBox(
          child: UiScale(
            px: 1,
            child: UiInputGlyph(
              UiActiveInput.bound.value.shown(padChoiceInputs[i]),
              height: 64,
            ),
          ),
        ),
      ),
    );
  }
}
