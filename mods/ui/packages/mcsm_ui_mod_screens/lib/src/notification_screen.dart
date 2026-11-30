import 'package:flutter/widgets.dart';

import 'package:mcsm_ui/mcsm_ui.dart';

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

/// The bar, the drawn part of `ui_notification_background.png` (128 texels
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
  final children = <Widget>[];
  final text = c.text('text', 'text');
  final alpha = c.number('text', 'alpha', 1).clamp(0.0, 1.0);
  if (c.flag('text', 'visible') && text.isNotEmpty && alpha > 0) {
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
            opacity: moveAlpha,
            fallback: const Color(0x00000000),
          ),
        ),
      ),
    );
  }
  return IgnorePointer(child: Stack(children: children));
}

/// S2's notification bar at S2's place with [text], the picture [icon] and
/// the text [textOffset] units right of its default place, at [alpha] and
/// the text at [textAlpha]. S1's notifications draw the same bar.
Widget notificationBar({
  required String text,
  required String? icon,
  double alpha = 1,
  double textAlpha = 1,
  double textOffset = 0.4,
}) => UiAt(
  left: _left,
  top: _middle - _barHeight / 2,
  child: Opacity(
    opacity: alpha,
    child: _Bar(
      text: text,
      icon: icon,
      textLeft: _textIn + textOffset * uiUnit,
      textAlpha: textAlpha,
    ),
  ),
);

/// The bar with its icon and its text, as wide as the text needs.
class _Bar extends StatelessWidget {
  const _Bar({
    required this.text,
    required this.icon,
    required this.textLeft,
    required this.textAlpha,
  });

  final String text;
  final String? icon;
  final double textLeft, textAlpha;

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: _barMax * px),
      child: SizedBox(
        height: _barHeight * px,
        child: Stack(
          children: [
            const Positioned.fill(child: UiSliceBox(_bar)),
            if (icon case final i?)
              Positioned(
                left: (_iconAt - _iconSize / 2) * px,
                top: (_barHeight - _iconSize) / 2 * px,
                width: _iconSize * px,
                height: _iconSize * px,
                child: UiImage(i, fallback: const Color(0x00000000)),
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
