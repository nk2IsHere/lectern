// S2's pause menu drawn from its hidden ui_menuPause scene. Menu_Pause.lua
// builds the menu with Menu_Add, shows and hides it with its chores and
// takes the cursor's clicks and the keys on its hidden buttons. The ui
// mod's wrapper of Menu_Insert binds each widget of the menu as item w<n>
// in the order the menu adds them, with its kind. The screen draws S2's
// dirt behind the menu, the header, each list button with its label where
// the scene places them, the legend and the menu's fade.
import 'package:flutter/widgets.dart';

import '../game/ui_layer.dart';
import '../theme/ui_skin.dart';
import 'bound_parts.dart';

/// The list button's mesh over its button's selection box, 6.7 by 0.9
/// units over 5 by 0.8 [LOCAL S2 UI_ListButton.lua, ui_listButton].
const _buttonOverBox = Size(6.7 / 5, 0.9 / 0.8);

/// The back button at the top left, 1.6 units square [LOCAL Ep201
/// ui_menuPause].
const _backSize = 1.6;

/// The textures of the screen, loaded with the kit.
const pauseTextures = ['ui_legendButton_backBig'];

/// The widget of the screen `pause`.
Widget pauseScreen(UiScreenContext c) {
  final children = <Widget>[];
  final u = c.units;
  final back = BoundAgent(c, 'ui_menuPause_background');
  if (back.shown) {
    children.add(
      Positioned.fill(
        child: UiImage(
          UiSkin.dirt,
          texelPx: UiSkin.dirtTexelPx,
          nearest: true,
          opacity: back.alpha,
        ),
      ),
    );
  }
  final count = c.number('menu', 'count').toInt();
  for (var n = 1; n <= count; n++) {
    final w = BoundAgent(c, 'w$n');
    switch (c.text('w$n', 'kind')) {
      case 'button':
        final b = BoundAgent(c, 'w${n}_button');
        final l = BoundAgent(c, 'w${n}_label');
        if (!w.shown && !b.shown && !l.shown) continue;
        if (c.value(b.name, 'w') != null) {
          final rect = b.box(
            sx: _buttonOverBox.width,
            sy: _buttonOverBox.height,
          );
          children.add(
            Positioned.fromRect(
              rect: rect,
              child: UiSliceBox(UiSkin.listButton, opacity: w.alpha),
            ),
          );
          // The select chore fades the button's own mesh in, drawn as S2's
          // selected state over the normal one at that alpha.
          if (b.shown) {
            children.add(
              Positioned.fromRect(
                rect: rect,
                child: UiSliceBox(
                  UiSkin.listButton,
                  state: 1,
                  opacity: b.alpha,
                ),
              ),
            );
          }
        }
        if (l.shown && l.text.isNotEmpty) {
          children.add(boundText(l, font: 'MenuBodySmall', maxLines: 1));
        }
      case 'header':
      case 'legend':
      case 'other':
        if (w.shown && w.text.isNotEmpty) {
          children.add(boundText(w, font: 'MenuDisplaySmall', maxLines: 1));
        }
    }
  }
  final backButton = BoundAgent(c, 'ui_legendButton_backBig');
  if (backButton.shown) {
    children.add(
      Positioned.fromRect(
        rect: Rect.fromCenter(
          center: backButton.at,
          width: u.px(_backSize),
          height: u.px(_backSize),
        ),
        child: UiImage(
          backButton.texture ?? pauseTextures.first,
          opacity: backButton.alpha,
          fallback: const Color(0x00000000),
        ),
      ),
    );
  }
  // The fade over the menu while its show and hide chores set its alpha.
  final fill = BoundAgent(c, 'ui_menuPause_fillForeground');
  if (fill.shown && fill.alpha < 1) {
    children.add(
      Positioned.fill(
        child: ColoredBox(
          color: Color.from(alpha: fill.alpha, red: 0, green: 0, blue: 0),
        ),
      ),
    );
  }
  return playStack(c, children);
}
