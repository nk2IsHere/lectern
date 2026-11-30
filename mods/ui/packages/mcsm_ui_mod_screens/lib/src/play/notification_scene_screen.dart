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
  final children = <Widget>[];
  for (final k in _kinds) {
    final t = BoundAgent(c, k.text);
    if (!t.shown || t.text.isEmpty) continue;
    final alpha = back.shown ? back.alpha : t.alpha;
    children.add(
      notificationBar(
        text: t.text,
        icon: BoundAgent(c, k.icon).shown ? k.picture : null,
        alpha: alpha,
        textAlpha: alpha > 0 ? (t.alpha / alpha).clamp(0.0, 1.0) : 0,
      ),
    );
  }
  return IgnorePointer(child: Stack(children: children));
}
