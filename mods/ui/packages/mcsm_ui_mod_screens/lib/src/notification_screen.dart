import 'package:flutter/widgets.dart';

import 'package:mcsm_ui/mcsm_ui.dart';

import 'play/bound_parts.dart' show lightenAlpha;
import 'play/prompt_art.dart';

// S2's notification at the top left, as the ui_notification scene draws it
// [LOCAL Ep201 frame of the shipped scene at 145 s]. Measures are reference
// pixels. A bar goes from the text agent's place (-8.6, 4.4) to the text's
// end, 78 high and centred on it, with the kind's icon 52 from its left end
// and the text 57 plus its Text Offset in, at most 1110 wide. The move icon
// is at (-8.2, 3.95).
const _left = 960 - 8.6 * uiUnit, _middle = 540 - 4.4 * uiUnit;
const _barHeight = 78.0, _iconAt = 52.0, _iconSize = 67.0;
const _textIn = 57.0, _textEnd = 33.0, _barMax = 1110.0;
const _moveAt = (x: 960 - 8.2 * uiUnit, y: 540 - 3.95 * uiUnit);

/// The bar, the drawn part of `ui_notification_background` (128 texels
/// square), its notched corners kept.
const _bar = UiSlice(
  'ui_notification_background',
  Rect.fromLTRB(10 / 128, 23 / 128, 118 / 128, 104 / 128),
  border: EdgeInsets.all(12),
);

/// The text of the notification, the text agent's font.
const _textStyle = UiTextStyle(font: 'GameplayBodyMedium');

/// The icon of each kind that the screen remembers a node for.
const _kindIcons = {
  'choice': 'ui_notification_iconChoice',
  'tutorial': 'ui_notification_iconTutorial',
  'branch': 'ui_notification_iconBranch',
};

/// The textures the screen draws, for the kit to load.
const notificationTextures = [
  'ui_notification_background',
  'ui_notification_iconChoice',
  'ui_notification_iconTutorial',
  'ui_notification_iconBranch',
  'ui_notification_choredAnalogStickLeft',
  'ui_notification_choredKeyboardWasd',
  'ui_notification_choredTouchFinger',
];

/// The widget of the screen `notification` with the shared text, its bar
/// and its kind's icon and with the move icon.
Widget notificationScreen(UiScreenContext c) {
  PromptArt.use(c);
  final children = <Widget>[];
  final text = c.text('text', 'text');
  final alpha = c.number('text', 'alpha', 1).clamp(0.0, 1.0);
  if (c.flag('text', 'visible') && text.isNotEmpty && alpha > 0) {
    // The show and hide chores slide the text agent down from above the
    // view and back up.
    final y = c.value('ui_notification_text', 'y');
    final node = c.text('text', 'node');
    String? icon;
    for (final MapEntry(key: kind, value: name) in _kindIcons.entries) {
      if (node.isNotEmpty && c.text(kind, 'node') == node) icon = name;
    }
    children.add(
      notificationBar(
        text: text,
        icon: icon,
        alpha: alpha,
        textAlpha: c.number('text', 'textAlpha', 1).clamp(0.0, 1.0),
        textOffset: c.number('text', 'textOffsetX', 0.4),
        middle: y is double ? y * 1080 : _middle,
        linear: c.linearBlend,
      ),
    );
  }
  final moveAlpha = c.number('move', 'alpha', 1).clamp(0.0, 1.0);
  final move = c.flag('move', 'controller')
      ? 'ui_notification_choredAnalogStickLeft'
      : c.flag('move', 'keyboard')
      ? 'ui_notification_choredKeyboardWasd'
      : c.flag('move', 'touch')
      ? 'ui_notification_choredTouchFinger'
      : null;
  if (move != null && c.flag('move', 'visible') && moveAlpha > 0) {
    final size = move.endsWith('Wasd') ? 283.0 : 154.0;
    children.add(
      UiAt(
        left: _moveAt.x - size / 2,
        top: _moveAt.y - size / 2,
        child: _Sized(
          width: size,
          height: size,
          child: UiImage(
            move,
            opacity: c.linearBlend ? lightenAlpha(moveAlpha) : moveAlpha,
            fallback: const Color(0x00000000),
          ),
        ),
      ),
    );
  }
  return IgnorePointer(child: Stack(children: children));
}

/// S2's notification bar with [text], the picture [icon] and the text
/// [textOffset] units right of its default place, at [alpha] and the text
/// at [textAlpha], its middle [middle] reference pixels from the view's top.
/// The game's own bar has room for one line, [notificationTwoLines] is the
/// [height] for two.
/// S1's notifications draw the same bar. Where the game's renderer blends
/// its UI in [linear] light, the light bar, icon and text fade by
/// [lightenAlpha].
Widget notificationBar({
  required String text,
  required String? icon,
  double alpha = 1,
  double textAlpha = 1,
  double textOffset = 0.4,
  double middle = _middle,
  double height = _barHeight,
  bool linear = false,
}) => UiAt(
  left: _left,
  top: middle - height / 2,
  child: _Bar(
    height: height,
    text: text,
    icon: icon,
    alpha: linear ? lightenAlpha(alpha) : alpha,
    textLeft: _textIn + textOffset * uiUnit,
    textAlpha: linear ? lightenAlpha(textAlpha) : textAlpha,
  ),
);

/// A note of a mod in the look of the game's own, as `Drawing.note` asks for it.
Widget drawnNote({
  required String text,
  required String? icon,
  required double age,
  required double left,
  required double middle,
  required double way,
  required bool linear,
}) {
  final pose = left < 0.5
      ? notificationHide(0.5 - left)
      : notificationShow(age);
  // The game's own notes come from above the frame, over the hearts.
  final slid = notificationMiddle(pose.y) - notificationMiddle(4.4);
  return notificationBar(
    text: text,
    icon: icon,
    alpha: pose.alpha,
    textAlpha: pose.textAlpha,
    textOffset: pose.textOffset,
    middle: middle + slid * way,
    linear: linear,
  );
}

/// The height of a bar with two lines of text in reference pixels.
const notificationTwoLines = 116.0;

/// One frame of S2's notification motion, the text agent's height in UI
/// units, its alpha, its text's alpha and its Text Offset along x.
typedef NotificationPose = ({
  double y,
  double alpha,
  double textAlpha,
  double textOffset,
});

/// The middle of the bar in reference pixels for a text agent [y] units
/// above the view's centre.
double notificationMiddle(double y) => 540 - y * uiUnit;

/// Gives S2's show chore's pose at [t] seconds. The text slides from 6 down to 4.4 units
/// in 0.81 s, its alpha goes from 0.112 to 1 in 0.802 s, its text's alpha
/// from 0 to 1 in 0.483 s and its Text Offset from 0.3 to 0.35 between
/// 0.249 and 0.809 s [LOCAL S2 ui_notification_choiceShow.chore]. Two keys
/// of tangent mode 4 make a smoothstep, two of mode 2 a line
/// (formats/telltale/chore-values.md).
NotificationPose notificationShow(double t) => (
  y: _key(6, 4.4, t / 0.81, smooth: true),
  alpha: _key(0.11228, 1, t / 0.802),
  textAlpha: _key(0, 1, t / 0.483),
  textOffset: _key(0.3, 0.35, (t - 0.249) / 0.56, smooth: true),
);

/// Gives S2's hide chore's pose at [t] seconds. The text slides back up to 6 units in
/// 0.5 s and both alphas fall to 0 between 0.25 and 0.5 s [LOCAL S2
/// ui_notification_choiceHide.chore].
NotificationPose notificationHide(double t) => (
  y: _key(4.4, 6, t / 0.5, smooth: true),
  alpha: _key(1, 0, (t - 0.252) / 0.248),
  textAlpha: _key(1, 0, (t - 0.25) / 0.25),
  textOffset: 0.35,
);

/// The value from [a] to [b] at the share [u] of the way, held before and
/// after, along a smoothstep when [smooth].
double _key(double a, double b, double u, {bool smooth = false}) {
  final v = u.clamp(0.0, 1.0);
  return a + (b - a) * (smooth ? v * v * (3 - 2 * v) : v);
}

/// The bar with its icon and its text, as wide as the text needs.
class _Bar extends StatelessWidget {
  const _Bar({
    required this.height,
    required this.text,
    required this.icon,
    required this.alpha,
    required this.textLeft,
    required this.textAlpha,
  });

  final String text;
  final String? icon;
  final double height, alpha, textLeft, textAlpha;

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: _barMax * px),
      child: SizedBox(
        height: height * px,
        child: Stack(
          children: [
            // The text agent's Render Constant Alpha fades the bar and the
            // icon. Its text fades by Text Alpha Multiply alone, as the
            // shipped scene draws it.
            Positioned.fill(child: UiSliceBox(_bar, opacity: alpha)),
            if (icon case final i?)
              Positioned(
                left: (_iconAt - _iconSize / 2) * px,
                top: (height - _iconSize) / 2 * px,
                width: _iconSize * px,
                height: _iconSize * px,
                child: UiImage(
                  i,
                  opacity: alpha,
                  fallback: const Color(0x00000000),
                ),
              ),
            Padding(
              padding: EdgeInsets.only(
                left: textLeft * px,
                right: _textEnd * px,
              ),
              child: Align(
                alignment: Alignment.centerLeft,
                widthFactor: 1,
                child: UiText(
                  text,
                  style: _textStyle.copyWith(
                    color: const Color(0xFFFFFFFF).withValues(alpha: textAlpha),
                  ),
                  align: UiAlign.left,
                  maxLines: 2,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// [child] at [width] by [height] reference pixels.
class _Sized extends StatelessWidget {
  const _Sized({
    required this.width,
    required this.height,
    required this.child,
  });

  final double width, height;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    return SizedBox(width: width * px, height: height * px, child: child);
  }
}
