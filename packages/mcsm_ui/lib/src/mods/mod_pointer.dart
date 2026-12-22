// The pointer over the screens of the player's mods. The game receives every
// pointer event of its area. A press or a scroll that a mod's widget took is
// left out.
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// The presses and scrolls that a mod's widget took. A [ModPointerArea] sets
/// them before the game's area receives the same event.
abstract final class ModPointer {
  static int _press = -1;
  static Duration _scroll = const Duration(microseconds: -1);

  /// Whether a mod's widget took the press, the release or the scroll [e].
  static bool took(PointerEvent e) => switch (e) {
    PointerDownEvent() ||
    PointerUpEvent() ||
    PointerCancelEvent() => e.pointer == _press,
    PointerSignalEvent() ||
    PointerPanZoomStartEvent() ||
    PointerPanZoomUpdateEvent() ||
    PointerPanZoomEndEvent() => e.timeStamp == _scroll,
    _ => false,
  };

  static void _pressed(PointerEvent e) => _press = e.pointer;
  static void _scrolled(PointerEvent e) => _scroll = e.timeStamp;
}

/// Takes the presses over [child] from the game, and with [scrolls] the
/// scrolls.
class ModPointerArea extends StatelessWidget {
  const ModPointerArea({super.key, this.scrolls = false, required this.child})
    : behavior = HitTestBehavior.opaque;

  /// An area of a control, which finds the pointer over itself.
  const ModPointerArea.control({super.key, required this.child})
    : scrolls = false,
      behavior = HitTestBehavior.deferToChild;

  final HitTestBehavior behavior;
  final bool scrolls;
  final Widget child;

  @override
  Widget build(BuildContext context) => Listener(
    behavior: behavior,
    onPointerDown: ModPointer._pressed,
    onPointerSignal: scrolls ? ModPointer._scrolled : null,
    onPointerPanZoomStart: scrolls ? ModPointer._scrolled : null,
    onPointerPanZoomUpdate: scrolls ? ModPointer._scrolled : null,
    onPointerPanZoomEnd: scrolls ? ModPointer._scrolled : null,
    child: child,
  );
}
