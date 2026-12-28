// The dialog choices of both seasons in S2's look, drawn from the hidden
// ui_dialog scene. The game's own DialogChoices.lua (S2) and GameDialog.lua
// (S1) set the choices' texts, show and hide the button sets, fade them and
// play the timer. The screen draws what the scene shows, S1's buttons and
// timer at S2's places (look_places.dart). The console layout's buttons draw
// as the mouse layout's with their pad glyphs (pad_choices.dart). The
// cursor's clicks and the keys reach the game as before and hit the hidden
// buttons. S2's are where the screen draws them, and the pointer map moves
// the cursor into S1's.
import 'package:flutter/widgets.dart';

import 'package:mcsm_ui/mcsm_ui.dart';
import 'bound_parts.dart';
import 'look_places.dart';
import 'pad_choices.dart';

/// S2's dialog pieces, each the region of its texture that its mesh maps
/// [LOCAL S2 meshes ui_dialog_mouse, ui_dialog_timer].
abstract final class DialogPieces {
  /// The button of `ui_dialog_mouse.d3dmesh`, 4.874 by 1.28 units over a
  /// selection box of 4.7 by 0.7.
  static const button = UiSlice(
    'ui_dialog_mouse',
    Rect.fromLTRB(0.2474, 0, 0.7521, 0.1249),
  );
  static const buttonSelected = UiSlice(
    'ui_dialog_mouseSelected',
    Rect.fromLTRB(0.2474, 0, 0.7521, 0.1249),
  );
  static const buttonOverBox = Size(4.874 / 4.7, 1.28 / 0.7);

  /// The two bars of `ui_dialog_timer.d3dmesh`, 9.62 by 0.21 units each
  /// over a selection box of 8.5 by 0.3, the dark one under the light one.
  static const timerBack = UiSlice(
    'ui_dialog_timer',
    Rect.fromLTRB(0.0004, 0.3668, 0.9992, 0.3873),
  );
  static const timerFill = UiSlice(
    'ui_dialog_timer',
    Rect.fromLTRB(0.0004, 0.7011, 0.9992, 0.7207),
  );
  static const timerOverBox = Size(9.62 / 8.5, 0.21 / 0.3);

  /// The textures of the screen, loaded with the kit.
  static const textures = [
    'ui_dialog_mouse',
    'ui_dialog_mouseSelected',
    'ui_dialog_timer',
  ];
}

/// The mouse buttons of the dialog in their order.
const dialogButtons = [
  'ui_dialog_mouse1',
  'ui_dialog_mouse2',
  'ui_dialog_mouse3',
  'ui_dialog_mouse4',
];

/// The pointer map of the screen `dialog`: S1's buttons, and S2's two
/// choices, draw at S2's places.
final dialogPointerMap = lookPointerMap(
  dialogButtons,
  (c, shown) => lookChoicesFor(shown, firstLeft: firstChoiceLeft(c)),
  moved: lookChoicesLevel,
  set: _mouseSet,
);

/// The mouse and console layouts' choice sets, whose places a picked choice
/// keeps.
final _mouseSet = ChoiceSet(), _padSet = ChoiceSet();

/// Whether the choice button [b] is selected, on the console layout with
/// [pad] whether it is pressed.
bool choiceSelected(BoundAgent b, {required bool pad}) => pad
    ? padChoicePressed(b)
    : b.rollover || (b.texture?.toLowerCase().endsWith('selected') ?? false);

/// The widget of the screen `dialog`.
Widget dialogScreen(UiScreenContext c) {
  final children = <Widget>[];
  final shown = [for (final b in dialogButtons) BoundAgent(c, b).shown];
  final set = _mouseSet.of(c.screen, shown);
  final s1 = inLookPlaces(c) || lookChoicesLevel(set);
  final places = lookChoicesFor(set, firstLeft: firstChoiceLeft(c));
  for (var i = 0; i < dialogButtons.length; i++) {
    final b = BoundAgent(c, dialogButtons[i]);
    if (!b.shown) continue;
    final selected = choiceSelected(b, pad: false);
    final over = DialogPieces.buttonOverBox;
    children
      ..add(
        Positioned.fromRect(
          rect: s1
              ? lookRect(c.units, places[i], sx: over.width, sy: over.height)
              : b.box(sx: over.width, sy: over.height),
          child: UiSliceBox(
            selected ? DialogPieces.buttonSelected : DialogPieces.button,
            opacity: b.alpha,
          ),
        ),
      )
      // S2's button text: GameplayBodySmall at 0.95, 4.5 units wide
      // [LOCAL S2 ui_dialog.scene].
      ..add(
        s1
            ? lookTextIn(
                b,
                lookRect(c.units, places[i]),
                font: 'GameplayBodySmall',
                scale: 0.95,
                width: 4.5,
              )
            : boundText(b, maxLines: 2),
      );
  }
  final pads = padChoicesShown(c);
  final padSet = _padSet.of(c.screen, pads);
  if (pads.contains(true)) {
    children.addAll(
      padChoices(
        c,
        pads,
        placed: padSet,
        button: DialogPieces.button,
        selected: DialogPieces.buttonSelected,
        over: DialogPieces.buttonOverBox,
      ),
    );
  }
  children.addAll(_timer(c));
  return playStack(c, children);
}

/// The choice timer. The light bar shrinks to its middle as the controller
/// of the game's chore `ui_dialog_timer` plays, in the colour that the
/// chore gives S1's bar. The game picks the default choice when the chore
/// ends.
Iterable<Widget> _timer(UiScreenContext c) sync* {
  final back = BoundAgent(c, 'ui_dialog_timerBackground');
  if (!back.shown || !c.flag('ui_dialog_timer', 'playing')) return;
  final length = c.number('ui_dialog_timer', 'length');
  if (length <= 0) return;
  final left = (1 - c.number('ui_dialog_timer', 'time') / length).clamp(
    0.0,
    1.0,
  );
  final over = DialogPieces.timerOverBox;
  final rect = inLookPlaces(c)
      ? lookRect(c.units, lookTimer, sx: over.width, sy: over.height)
      : back.box(sx: over.width, sy: over.height);
  yield Positioned.fromRect(
    rect: rect,
    child: UiSliceBox(DialogPieces.timerBack, opacity: back.alpha),
  );
  yield Positioned.fromRect(
    rect: Rect.fromCenter(
      center: rect.center,
      width: rect.width * left,
      height: rect.height,
    ),
    // The middle part of the bar, cut and not squeezed, in the colour that
    // the timer chore moves from green to red.
    child: UiSliceBox(
      _middle(DialogPieces.timerFill, left),
      opacity: back.alpha,
      // S1's bar takes the tint its chore keys, S2's fill the colour its
      // chore keys from green to red.
      tint: switch (c.value('ui_dialog_timerBar', 'tint')) {
        final double t when (t.toInt() & 0xFFFFFF) != 0xFFFFFF => Color(
          t.toInt() | 0xFF000000,
        ),
        _ =>
          c.value('timerFill', 'r') == null
              ? null
              : Color.from(
                  alpha: 1,
                  red: c.number('timerFill', 'r').clamp(0.0, 1.0),
                  green: c.number('timerFill', 'g').clamp(0.0, 1.0),
                  blue: c.number('timerFill', 'b').clamp(0.0, 1.0),
                ),
      },
    ),
  );
}

/// The middle [share] of [slice]'s region.
UiSlice _middle(UiSlice slice, double share) {
  final r = slice.src;
  final half = r.width * share / 2;
  return UiSlice(
    slice.texture,
    Rect.fromLTRB(r.center.dx - half, r.top, r.center.dx + half, r.bottom),
  );
}
