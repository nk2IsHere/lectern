// The dialog choices of both seasons in S2's look, drawn from the hidden
// ui_dialog scene. The game's own DialogChoices.lua (S2) and GameDialog.lua
// (S1) set the choices' texts, show and hide the button sets, fade them and
// play the timer. The screen draws what the scene shows. The cursor's
// clicks and the keys reach the game as before and hit the hidden buttons,
// which are where the screen draws them.
import 'package:flutter/widgets.dart';

import '../game/ui_layer.dart';
import '../theme/ui_skin.dart';
import 'bound_parts.dart';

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

  static const controllerCenter = 'ui_dialog_controllerCenter';

  /// The textures of the screen, loaded with the kit.
  static const textures = [
    'ui_dialog_mouse',
    'ui_dialog_mouseSelected',
    'ui_dialog_timer',
    controllerCenter,
  ];
}

/// The widget of the screen `dialog`.
Widget dialogScreen(UiScreenContext c) {
  final children = <Widget>[];
  for (var i = 1; i <= 4; i++) {
    final b = BoundAgent(c, 'ui_dialog_mouse$i');
    if (!b.shown) continue;
    final selected =
        b.rollover || (b.texture?.toLowerCase().endsWith('selected') ?? false);
    children
      ..add(
        Positioned.fromRect(
          rect: b.box(
            sx: DialogPieces.buttonOverBox.width,
            sy: DialogPieces.buttonOverBox.height,
          ),
          child: UiSliceBox(
            selected ? DialogPieces.buttonSelected : DialogPieces.button,
            opacity: b.alpha,
          ),
        ),
      )
      ..add(boundText(b, maxLines: 2));
  }
  final center = BoundAgent(c, 'ui_dialog_controllerCenter');
  if (center.shown) {
    final u = c.units;
    children.add(
      Positioned.fromRect(
        rect: Rect.fromCenter(
          center: center.at,
          width: u.px(0.32),
          height: u.px(0.32),
        ),
        child: UiImage(DialogPieces.controllerCenter, opacity: center.alpha),
      ),
    );
  }
  for (var i = 1; i <= 4; i++) {
    final b = BoundAgent(c, 'ui_dialog_controller$i');
    if (b.shown) {
      children.add(boundText(b, font: 'GameplayBodyMedium', maxLines: 2));
    }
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
  final rect = back.box(
    sx: DialogPieces.timerOverBox.width,
    sy: DialogPieces.timerOverBox.height,
  );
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
