// S1's notifications in S2's look, at S2's place and with S2's motion,
// drawn from the hidden ui_notification scene of S1. Notification.lua sets
// the choice or tutorial text and plays the chores that show and hide its
// background, icon and text. The screen draws the shown one as S2's
// notification bar, with S2's icon of its kind. The bar slides down and
// fades in by S2's show chore from the moment S1 shows it, and slides up
// and fades out by S2's hide chore at the time of S1's hide chore, which is
// as long as S2's.
import 'package:flutter/widgets.dart';

import 'package:mcsm_ui/mcsm_ui.dart';
import '../notification_screen.dart';
import 'bound_parts.dart';

/// S1's notification kinds, each with its icon and text agents, its hide
/// chore's item and the S2 picture of the icon.
const _kinds = [
  (
    icon: 'ui_notification_choiceIcon',
    text: 'ui_notification_choiceText',
    hide: 'choiceHide',
    picture: 'ui_notification_iconChoice',
  ),
  (
    icon: 'ui_notification_tutorialIcon',
    text: 'ui_notification_tutorialText',
    hide: 'tutorialHide',
    picture: 'ui_notification_iconTutorial',
  ),
];

/// The length of S2's show chore's motion.
const _showFor = Duration(milliseconds: 810);

/// The widget of the screen `ui_notification`.
Widget notificationScreenOfScene(UiScreenContext c) {
  final back = BoundAgent(c, 'ui_notification_background');
  for (final k in _kinds) {
    final t = BoundAgent(c, k.text);
    if (!t.shown || t.text.isEmpty) continue;
    final hiding = c.flag(k.hide, 'playing');
    return IgnorePointer(
      child: _Shown(
        key: ValueKey(t.text),
        text: t.text,
        icon: BoundAgent(c, k.icon).shown ? k.picture : null,
        alpha: back.shown ? back.alpha : t.alpha,
        hideAt: hiding ? c.number(k.hide, 'time') : null,
      ),
    );
  }
  return const SizedBox.shrink();
}

/// One shown notification. It plays S2's show motion from its first frame
/// and S2's hide motion at [hideAt] seconds into S1's hide chore.
class _Shown extends StatefulWidget {
  const _Shown({
    super.key,
    required this.text,
    required this.icon,
    required this.alpha,
    required this.hideAt,
  });

  final String text;
  final String? icon;
  final double alpha;
  final double? hideAt;

  @override
  State<_Shown> createState() => _ShownState();
}

class _ShownState extends State<_Shown> with SingleTickerProviderStateMixin {
  late final _show = AnimationController(
    vsync: this,
    duration: UiMotion.of(_showFor),
  )..forward();

  @override
  void dispose() {
    _show.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _show,
    builder: (context, _) {
      final hide = widget.hideAt;
      final pose = hide != null
          ? notificationHide(hide)
          : notificationShow(_show.value * _showFor.inMicroseconds / 1e6);
      return Stack(
        fit: StackFit.expand,
        children: [
          notificationBar(
            text: widget.text,
            icon: widget.icon,
            alpha: widget.alpha * pose.alpha,
            textAlpha: pose.textAlpha,
            textOffset: pose.textOffset,
            middle: notificationMiddle(pose.y),
          ),
        ],
      );
    },
  );
}
