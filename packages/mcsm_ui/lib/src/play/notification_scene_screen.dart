// S1's notifications in S2's look, drawn from the hidden ui_notification
// scene of S1. Notification.lua sets the choice or tutorial text and plays
// the chores that show, fade and hide its background, icon and text. The
// screen draws the shown one as S2's notification, with its background
// sized to the text, S2's icon and S2's text at the scene's place.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../game/ui_layer.dart';
import '../theme/ui_skin.dart';
import '../theme/ui_text.dart';
import '../theme/ui_theme.dart';
import 'bound_parts.dart';

/// S1's notification kinds, each with its icon and text agents and the S2
/// picture of the icon.
const _kinds = [
  (
    icon: 'ui_notification_choiceIcon',
    text: 'ui_notification_choiceText',
    picture: 'ui_notification_iconChoice',
  ),
  (
    icon: 'ui_notification_tutorialIcon',
    text: 'ui_notification_tutorialText',
    picture: 'ui_notification_iconTutorial',
  ),
];

/// S2's notification measures in UI units. The background reaches 0.721
/// left of the text agent and 0.903 above and below it, the text starts 0.4
/// right of the agent and the line is at most 11.1 wide [LOCAL Ep201
/// ui_notification]. The icon's size is S1's mesh, 0.64 [LOCAL Ep101
/// ui_notification].
const _backLeft = 0.721, _backHalfHeight = 0.903, _textInset = 0.4;
const _textWidth = 11.1, _iconSize = 0.64;

/// The textures of the screen, loaded with the kit.
const notificationTextures = [
  'ui_notification_background',
  'ui_notification_iconChoice',
  'ui_notification_iconTutorial',
];

/// The widget of the screen `ui_notification`.
Widget notificationScreenOfScene(UiScreenContext c) {
  final back = BoundAgent(c, 'ui_notification_background');
  final u = c.units;
  final px = u.screen.height / 1080;
  final children = <Widget>[];
  for (final k in _kinds) {
    final t = BoundAgent(c, k.text);
    final i = BoundAgent(c, k.icon);
    if (!t.shown || t.text.isEmpty) continue;
    final at = i.shown ? i.at : t.at;
    children.add(
      Positioned(
        left: at.dx - u.px(_backLeft),
        top: at.dy - u.px(_backHalfHeight),
        height: u.px(2 * _backHalfHeight),
        child: Opacity(
          opacity: back.shown ? back.alpha : t.alpha,
          child: _Background(
            c,
            child: Padding(
              padding: EdgeInsets.only(
                left: u.px(_backLeft - _iconSize / 2),
                right: u.px(_textInset),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: u.px(_iconSize),
                    height: u.px(_iconSize),
                    child: i.shown
                        ? UiImage(k.picture, opacity: i.alpha)
                        : null,
                  ),
                  SizedBox(width: u.px(_textInset - _iconSize / 2)),
                  Opacity(
                    opacity: t.alpha,
                    child: UiScale(
                      px: px,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: u.px(_textWidth - _textInset),
                        ),
                        child: UiText(
                          t.text,
                          style: UiTextStyle(
                            font: 'GameplayBodyMedium',
                            color: t.color,
                            shadowHeight: 2,
                          ),
                          align: UiAlign.left,
                          maxLines: 2,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
  return playStack(c, children);
}

/// S2's notification background behind [child], once the kit loaded it.
class _Background extends StatelessWidget {
  const _Background(this.c, {required this.child});

  final UiScreenContext c;
  final Widget child;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: NineSlice(
      UiTheme.of(context).assets.image('ui_notification_background'),
    ),
    child: child,
  );
}

/// Paints [image] stretched to the size by its middle, its corners kept;
/// nothing while the picture loads.
class NineSlice extends CustomPainter {
  NineSlice(this.image);

  final ui.Image? image;

  @override
  void paint(Canvas canvas, Size size) {
    final i = image;
    if (i == null) return;
    final w = i.width.toDouble(), h = i.height.toDouble();
    // The corners scale with the height: the art is a bar whose ends are
    // as wide as a quarter of its height.
    final scale = size.height / h;
    final corner = math.min(w / 2 - 1, h / 4);
    final center = Rect.fromLTRB(corner, 1, w - corner, h - 1);
    canvas
      ..save()
      ..scale(scale);
    canvas.drawImageNine(
      i,
      center,
      Offset.zero & Size(size.width / scale, h),
      Paint()..filterQuality = FilterQuality.medium,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(NineSlice old) => !identical(old.image, image);
}
