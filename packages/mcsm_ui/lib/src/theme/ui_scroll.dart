// A scroll controller whose list glides to where the mouse wheel sends it,
// and the steps of the lists and the strip that move a whole row or card.
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// A [ScrollController] whose positions answer the mouse wheel with a short
/// glide. Each wheel step moves the list at least [step] logical pixels,
/// and steps that come while it glides add to its goal. A drag, a
/// trackpad's pan and the keys scroll as before.
class UiScrollController extends ScrollController {
  UiScrollController({required this.step});

  /// The least distance of one wheel step in logical pixels, such as a
  /// row's pitch.
  final double Function() step;

  /// The offset that the list glides to, or its own while it stands.
  double get goal => switch (position) {
    final _GlidePosition p => p._goal ?? p.pixels,
    final p => p.pixels,
  };

  /// Glides to [offset], as near as the list's ends allow.
  void glideTo(double offset) => (position as _GlidePosition)._glideTo(offset);

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) => _GlidePosition(
    physics: physics,
    context: context,
    oldPosition: oldPosition,
    step: step,
  );
}

class _GlidePosition extends ScrollPositionWithSingleContext {
  _GlidePosition({
    required super.physics,
    required super.context,
    super.oldPosition,
    required this.step,
  });

  final double Function() step;

  /// The goal of the glide under way.
  double? _goal;

  static const _glide = Duration(milliseconds: 150);

  @override
  void pointerScroll(double delta) {
    if (delta == 0) return;
    final least = step();
    final move = delta.abs() < least ? least * delta.sign : delta;
    _glideTo((_goal ?? pixels) + move);
  }

  void _glideTo(double offset) {
    final to = offset.clamp(minScrollExtent, maxScrollExtent);
    if (to == pixels) return;
    _goal = to;
    animateTo(to, duration: _glide, curve: Curves.easeOutCubic).whenComplete(
      () {
        if (_goal == to) _goal = null;
      },
    );
  }

  @override
  void beginActivity(ScrollActivity? newActivity) {
    // Any other scroll ends the glide's goal.
    if (newActivity is! DrivenScrollActivity) _goal = null;
    super.beginActivity(newActivity);
  }
}

/// Turns the scrolls over [child] into whole steps along [axis], 1 forward
/// (down or right) and -1 back, for a list or a strip that moves a row or
/// a card at a time. A mouse wheel's notch is a step. A trackpad's
/// two-finger pan, and a finger's drag on a touch screen, take the whole
/// steps of [pitch] logical pixels nearest to their travel, the content
/// following the fingers. A
/// strip along [Axis.horizontal] takes the wheel's and the pan's vertical
/// travel as well, where the larger of the two leads. The mouse's own drag
/// stays a click.
class UiStepScroll extends StatefulWidget {
  const UiStepScroll({
    super.key,
    required this.onStep,
    required this.pitch,
    this.axis = Axis.vertical,
    required this.child,
  });

  final ValueChanged<int> onStep;
  final double Function() pitch;
  final Axis axis;
  final Widget child;

  @override
  State<UiStepScroll> createState() => _UiStepScrollState();
}

class _UiStepScrollState extends State<UiStepScroll> {
  /// The travel of the pan or drag under way, and the steps it took.
  double _travel = 0;
  int _taken = 0;

  double _along(Offset d) => switch (widget.axis) {
    Axis.vertical => d.dy,
    Axis.horizontal => d.dx.abs() >= d.dy.abs() ? d.dx : d.dy,
  };

  void _start() {
    _travel = 0;
    _taken = 0;
  }

  /// The fingers moved [d]: the content follows them, a pan up or left
  /// stepping forward, by the whole steps nearest to the travel.
  void _moved(Offset d) {
    _travel -= _along(d);
    final pitch = widget.pitch();
    if (pitch <= 0) return;
    final steps = (_travel / pitch).round();
    while (_taken != steps) {
      final step = steps > _taken ? 1 : -1;
      _taken += step;
      widget.onStep(step);
    }
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerSignal: (e) {
      if (e is! PointerScrollEvent) return;
      final d = _along(e.scrollDelta);
      if (d == 0) return;
      // The wheel takes the scroll from any list under this one.
      GestureBinding.instance.pointerSignalResolver.register(
        e,
        (_) => widget.onStep(d > 0 ? 1 : -1),
      );
    },
    onPointerPanZoomStart: (_) => _start(),
    onPointerPanZoomUpdate: (e) => _moved(e.localPanDelta),
    child: GestureDetector(
      supportedDevices: const {
        PointerDeviceKind.touch,
        PointerDeviceKind.stylus,
        PointerDeviceKind.invertedStylus,
      },
      onVerticalDragStart: widget.axis == Axis.vertical
          ? (_) => _start()
          : null,
      onVerticalDragUpdate: widget.axis == Axis.vertical
          ? (e) => _moved(e.delta)
          : null,
      onHorizontalDragStart: widget.axis == Axis.horizontal
          ? (_) => _start()
          : null,
      onHorizontalDragUpdate: widget.axis == Axis.horizontal
          ? (e) => _moved(e.delta)
          : null,
      child: widget.child,
    ),
  );
}
