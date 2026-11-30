// The HUD of both seasons in S2's look, drawn from the hidden ui_overlay
// and ui_main scenes. UI.lua fades the screen to and from black through the
// overlay's background colour and shows the paused text. S2's menu button
// is at the top right. The screen draws the fade over the whole game's
// screen, the paused text and the button where the scenes place them. The
// button's click reaches the hidden button as before.
import 'package:flutter/widgets.dart';

import 'package:mcsm_ui/mcsm_ui.dart';
import 'bound_parts.dart';

/// The size of S2's menu button, 1.28 units square [LOCAL Ep201 ui_main].
const _buttonSize = 1.28;

/// The textures of the screen, loaded with the kit.
const hudTextures = ['ui_main_pauseButton'];

/// The paused text's Text Scale in S2, which S1's paused text takes too
/// [LOCAL S2 ui_overlay_textPaused 1.1, S1's 2 in its own font].
const _pausedScale = 1.1;

/// The colour of the bound background [item], from its `r`, `g`, `b` and
/// `a` of 0 to 1. The backgrounds are black fills ([fillAlpha]).
Color _background(UiScreenContext c, String item) => Color.from(
  alpha: fillAlpha(c, c.number(item, 'a')),
  red: c.number(item, 'r').clamp(0.0, 1.0),
  green: c.number(item, 'g').clamp(0.0, 1.0),
  blue: c.number(item, 'b').clamp(0.0, 1.0),
);

/// The widget of the screen `hud`.
Widget hudScreen(UiScreenContext c) {
  final children = <Widget>[];
  final button = BoundAgent(c, 'ui_main_buttonMenu');
  if (button.shown) {
    final u = c.units;
    children.add(
      Positioned.fromRect(
        rect: Rect.fromCenter(
          center: button.at,
          width: u.px(_buttonSize),
          height: u.px(_buttonSize),
        ),
        child: UiImage(
          button.texture ?? hudTextures.first,
          opacity: button.alpha,
          fallback: const Color(0x00000000),
        ),
      ),
    );
  }
  final fade = BoundAgent(c, 'ui_overlay');
  if (fade.shown) {
    children.add(
      Positioned.fill(child: ColoredBox(color: _background(c, 'fade'))),
    );
  }
  // The paused text's Text Background darkens the whole game, as S2's
  // background larger than the screen does. S1's is a band across the top.
  final paused = BoundAgent(c, 'ui_overlay_textPaused');
  if (paused.shown) {
    final dark = boundBackground(paused);
    children
      ..add(
        Positioned.fill(
          child: ColoredBox(
            color: dark.withValues(alpha: dark.a * paused.alpha),
          ),
        ),
      )
      ..add(
        boundText(
          paused,
          font: 'GameplayDisplayLarge',
          background: false,
          textScale: _pausedScale,
        ),
      );
  }
  return playStack(c, children);
}
