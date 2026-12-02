// S1's notifications in S2's look, at S2's place and with S2's motion,
// drawn from the hidden ui_notification scene of S1. Notification.lua sets
// the choice or tutorial text and plays the chores that show and hide its
// background, icon and text. The screen draws the shown one as S2's
// notification bar, with S2's icon of its kind. The bar slides down and
// fades in by S2's show chore at the time of S1's show chore, which goes
// on by the game's clock past that chore's end, and slides up and fades out
// by S2's hide chore at the time of S1's hide chore, which is as long as
// S2's.
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'package:mcsm_ui/mcsm_ui.dart';
import '../notification_screen.dart';
import 'bound_parts.dart';
import 'prompt_art.dart';

/// S1's notification kinds, each with its icon and text agents, its show
/// and hide chores' items and the S2 picture of the icon.
const _kinds = [
  (
    icon: 'ui_notification_choiceIcon',
    text: 'ui_notification_choiceText',
    show: 'choiceShow',
    hide: 'choiceHide',
    picture: 'ui_notification_iconChoice',
  ),
  (
    icon: 'ui_notification_tutorialIcon',
    text: 'ui_notification_tutorialText',
    show: 'tutorialShow',
    hide: 'tutorialHide',
    picture: 'ui_notification_iconTutorial',
  ),
];

/// The length in seconds of S2's show chore's motion.
const _showFor = 0.81;

/// The widget of the screen `ui_notification`.
Widget notificationScreenOfScene(UiScreenContext c) {
  PromptArt.use(c);
  final back = BoundAgent(c, 'ui_notification_background');
  for (final k in _kinds) {
    final t = BoundAgent(c, k.text);
    if (!t.shown || t.text.isEmpty) continue;
    final hiding = c.flag(k.hide, 'playing');
    final shownFor = c.number(k.show, 'time', double.nan);
    return IgnorePointer(
      child: _Shown(
        key: ValueKey(t.text),
        text: t.text,
        icon: BoundAgent(c, k.icon).shown ? k.picture : null,
        alpha: back.shown ? back.alpha : t.alpha,
        shownFor:
            c.flag(k.show, 'playing') &&
                shownFor < c.number(k.show, 'length', double.nan)
            ? shownFor
            : double.nan,
        clock: c.clock,
        linear: c.linearBlend,
        hideAt: hiding ? c.number(k.hide, 'time') : null,
      ),
    );
  }
  return const SizedBox.shrink();
}

/// One shown notification. It plays S2's show motion at the time of S1's
/// show chore, [shownFor] seconds at the frame of [clock], NaN once that
/// chore has reached its end, from where the game clock moves it on as S2's
/// longer chore goes on. It plays S2's hide motion at [hideAt] seconds into
/// S1's hide chore. Without a game clock the show runs on the display's
/// clock from its first frame.
class _Shown extends StatefulWidget {
  const _Shown({
    super.key,
    required this.text,
    required this.icon,
    required this.alpha,
    required this.shownFor,
    required this.clock,
    required this.linear,
    required this.hideAt,
  });

  final String text;
  final String? icon;
  final double alpha;
  final double shownFor;
  final double Function() clock;
  final bool linear;
  final double? hideAt;

  @override
  State<_Shown> createState() => _ShownState();
}

class _ShownState extends State<_Shown> with SingleTickerProviderStateMixin {
  /// The show's time at the game clock [_at], NaN without a game clock. It
  /// is the time of S1's show chore at the last frame that played it.
  double _time0 = double.nan, _at = double.nan;

  /// The display's time since the first frame, for a host without a game
  /// clock.
  double _wall = 0;

  /// The show's time that the last build drew.
  double _drawn = double.nan;

  late final Ticker _ticker = createTicker((elapsed) {
    _wall = elapsed.inMicroseconds / 1e6;
    final t = _time;
    if (t != _drawn) setState(() {});
    if (t >= _showFor) _ticker.stop();
  });

  /// The show's time now, on the game's clock where the host gives one.
  double get _time {
    final now = widget.clock();
    final t = !now.isNaN
        ? _time0 + (now - _at)
        : (UiMotion.enabled ? _wall : _showFor);
    return t < 0 ? 0 : (t > _showFor ? _showFor : t);
  }

  /// Notes the time of S1's show chore at this frame. A notification first
  /// seen after that chore reached its end, as after a restore, shows at
  /// rest.
  void _note({bool first = false}) {
    final s = widget.shownFor;
    if (s.isNaN && !first) return;
    _time0 = s.isNaN ? _showFor : s;
    _at = widget.clock();
  }

  @override
  void initState() {
    super.initState();
    _note(first: true);
    _ticker.start();
  }

  @override
  void didUpdateWidget(_Shown old) {
    super.didUpdateWidget(old);
    _note();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hide = widget.hideAt;
    final t = _drawn = _time;
    final pose = hide != null ? notificationHide(hide) : notificationShow(t);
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
          linear: widget.linear,
        ),
      ],
    );
  }
}
