// S1's notifications in S2's look and at S2's place, drawn from the hidden
// ui_notification scene of S1. Notification.lua sets the choice or
// tutorial text and plays the chores that show, fade and hide its
// background, icon and text. The screen draws the shown one as S2's
// notification bar, with S2's icon of its kind.
import 'package:flutter/widgets.dart';

import 'package:mcsm_ui/mcsm_ui.dart';
import '../notification_screen.dart';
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

/// The widget of the screen `ui_notification`.
Widget notificationScreenOfScene(UiScreenContext c) {
  final back = BoundAgent(c, 'ui_notification_background');
  Widget? bar;
  for (final k in _kinds) {
    final t = BoundAgent(c, k.text);
    if (!t.shown || t.text.isEmpty) continue;
    final alpha = back.shown ? back.alpha : t.alpha;
    bar = Stack(
      key: ValueKey(t.text),
      fit: StackFit.expand,
      children: [
        notificationBar(
          text: t.text,
          icon: BoundAgent(c, k.icon).shown ? k.picture : null,
          alpha: alpha,
          textAlpha: alpha > 0 ? (t.alpha / alpha).clamp(0.0, 1.0) : 0,
        ),
      ],
    );
    break;
  }
  // S1 shows its notification at once. The bar flies in from the left and
  // out to it, as S2's show and hide chores move its notification.
  return IgnorePointer(
    child: AnimatedSwitcher(
      duration: UiMotion.of(const Duration(milliseconds: 350)),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      layoutBuilder: (current, previous) =>
          Stack(fit: StackFit.expand, children: [...previous, ?current]),
      transitionBuilder: (child, a) => FadeTransition(
        opacity: a,
        child: SlideTransition(
          position: Tween(
            begin: const Offset(-0.12, 0),
            end: Offset.zero,
          ).animate(a),
          child: child,
        ),
      ),
      child: bar ?? const SizedBox.shrink(key: ValueKey('')),
    ),
  );
}
