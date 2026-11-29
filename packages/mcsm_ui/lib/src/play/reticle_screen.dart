// The reticle of both seasons in S2's look, drawn from the hidden
// ui_reticle scene. Reticle.lua and ReticleVerb.lua place the reticle on
// the object under it, set the object's name and the verbs of its buttons,
// show and fade them. The screen draws S2's ring and cursor, the name on
// S2's backing and each verb on S2's verb backing with its icon, where the
// scene places them. The game's own selection runs on the hidden agents.
import 'package:flutter/widgets.dart';

import '../game/ui_layer.dart';
import '../theme/ui_skin.dart';
import '../theme/ui_text.dart';
import '../theme/ui_theme.dart';
import 'bound_parts.dart';

/// S2's reticle pieces, each the region of its texture that its mesh maps,
/// and their places about their agent in UI units [LOCAL S2 meshes
/// ui_reticle_icon, ui_reticle_nounBacking, ui_reticle_expand,
/// ui_reticle_cursorDefault].
abstract final class ReticlePieces {
  /// The verb's backing, from x -3.087 to -0.527 and y -0.256 to 0.302 of
  /// the icon agent.
  static const verbBacking = UiSlice(
    'ui_reticle_verbBackingRight',
    Rect.fromLTRB(0, 0.3877, 1, 0.6056),
  );
  static const verbBackingAt = Rect.fromLTRB(-3.087, 0.302, -0.527, -0.256);

  /// The verb's icon. Its square of 0.722 units maps 1.36 times its
  /// texture, which makes the picture 0.531 units wide.
  static const iconSize = 0.722 / 1.36;

  /// The name's backing, from x -0.246 to 3.594 and y -0.37 to 0.389 of the
  /// name.
  static const nounBacking = UiSlice(
    'ui_reticle_verbBackingLeft',
    Rect.fromLTRB(0, 0.3987, 1, 0.5963),
  );

  /// The ring about the reticle, 0.227 by 0.216 units.
  static const ring = UiSlice(
    'ui_reticle_expandDefault',
    Rect.fromLTRB(0.2795, 0.2841, 0.7514, 0.7335),
  );
  static const ringSize = Size(0.227, 0.216);

  /// The cursor, 0.659 by 0.673 units.
  static const cursor = UiSlice(
    'ui_reticle_cursorDefault',
    Rect.fromLTRB(0.2571, 0.2446, 0.772, 0.7707),
  );
  static const cursorSize = Size(0.659, 0.673);

  /// The textures of the screen, loaded with the kit.
  static const textures = [
    'ui_reticle_verbBackingRight',
    'ui_reticle_verbBackingLeft',
    'ui_reticle_expandDefault',
    'ui_reticle_cursorDefault',
    'ui_reticle_expandDefaultFacebuttonDown',
    'ui_reticle_expandDefaultFacebuttonLeft',
    'ui_reticle_expandDefaultFacebuttonRight',
    'ui_reticle_expandDefaultFacebuttonUp',
  ];
}

/// The widget of the screen `reticle`.
Widget reticleScreen(UiScreenContext c) {
  final u = c.units;
  final children = <Widget>[];
  Rect around(Offset at, Size size) => Rect.fromCenter(
    center: at,
    width: u.px(size.width),
    height: u.px(size.height),
  );

  final ring = BoundAgent(c, 'ui_reticle_expandDefault');
  if (ring.shown) {
    children.add(
      Positioned.fromRect(
        rect: around(ring.at, ReticlePieces.ringSize),
        child: UiSliceBox(ReticlePieces.ring, opacity: ring.alpha),
      ),
    );
  }
  final cursor = BoundAgent(c, 'ui_reticle_cursorDefault');
  if (cursor.shown) {
    children.add(
      Positioned.fromRect(
        rect: around(cursor.at, ReticlePieces.cursorSize),
        child: UiSliceBox(ReticlePieces.cursor, opacity: cursor.alpha),
      ),
    );
  }
  final noun = BoundAgent(c, 'ui_reticle_textNoun');
  if (noun.shown && noun.text.isNotEmpty) {
    children.add(_label(c, noun, ReticlePieces.nounBacking));
  }
  final verb = BoundAgent(c, 'ui_reticle_textVerb');
  if (verb.shown && verb.text.isNotEmpty) {
    children.add(boundText(verb, font: 'GameplayDisplayMedium'));
  }
  for (var i = 1; i <= 4; i++) {
    final v = BoundAgent(c, 'ui_reticle_icon$i');
    final button = BoundAgent(c, 'ui_reticle_expandDefaultFacebutton$i');
    // S1 shows the pad's face button beside each verb. S2 draws the verb's
    // own icon on its backing.
    if (button.texture case final t? when button.shown) {
      if (c.value(v.name, 'texture2') == null) {
        children.add(
          Positioned.fromRect(
            rect: around(button.at, const Size(0.64, 0.64)),
            child: UiImage(
              t,
              opacity: button.alpha,
              fallback: const Color(0x00000000),
            ),
          ),
        );
      }
    }
    if (!v.shown || v.text.isEmpty) continue;
    if (c.value(v.name, 'texture2') case final String icon) {
      final b = ReticlePieces.verbBackingAt;
      final at = v.at;
      children
        ..add(
          Positioned.fromRect(
            rect: Rect.fromLTRB(
              at.dx + u.px(b.left),
              at.dy - u.px(b.top),
              at.dx + u.px(b.right),
              at.dy - u.px(b.bottom),
            ),
            child: UiSliceBox(ReticlePieces.verbBacking, opacity: v.alpha),
          ),
        )
        ..add(
          Positioned.fromRect(
            rect: around(
              at,
              const Size(ReticlePieces.iconSize, ReticlePieces.iconSize),
            ),
            child: UiImage(
              icon,
              opacity: v.alpha,
              fallback: const Color(0x00000000),
            ),
          ),
        )
        ..add(boundText(v, font: 'GameplayBodyMedium'));
    } else {
      children.add(_label(c, v, ReticlePieces.verbBacking));
    }
  }
  return playStack(c, children);
}

/// [t]'s text on [backing] sized to it, placed about the text's place by
/// its alignments.
Widget _label(UiScreenContext c, BoundAgent t, UiSlice backing) {
  final u = c.units;
  final at = t.at + Offset(t.n('ox') * t.unitX, -t.n('oy') * t.unitY);
  final fx = (t.n('align', 2) - 1) / 2;
  final fy = (t.n('valign', 2) - 1) / 2;
  return placeAt(
    at,
    fx.clamp(0.0, 1.0),
    fy.clamp(0.0, 1.0),
    Opacity(
      opacity: t.alpha,
      child: SizedBox(
        height: u.px(0.76),
        child: UiSliceBox(
          backing,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: u.px(0.3)),
            child: Center(
              widthFactor: 1,
              child: UiScale(
                px: u.screen.height / 1080 * t.n('textScale', 1),
                child: UiText(
                  t.text,
                  style: UiTextStyle(
                    font: 'GameplayDisplayMedium',
                    color: t.color,
                  ),
                  maxLines: 1,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
