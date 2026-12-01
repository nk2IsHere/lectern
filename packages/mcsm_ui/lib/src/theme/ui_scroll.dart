// A scroll controller whose list glides to where the mouse wheel sends it.
import 'package:flutter/animation.dart';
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
    final from = _goal ?? pixels;
    final to = (from + move).clamp(minScrollExtent, maxScrollExtent);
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
