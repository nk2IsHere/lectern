// The keys and a pad on the scrolling lists of a mod's screen.
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../theme/ui_scroll.dart';
import 'mod_pointer.dart';

/// A part of a mod's screen that the keys and a pad move while the screen has
/// no control in that direction.
abstract interface class ModKeyView {
  /// Moves the view towards [d]. Returns false when it does not move that
  /// way, and another view of the screen may take the key.
  bool pan(TraversalDirection d);

  /// Zooms by [factor], where the view can.
  void zoom(double factor);
}

/// Holds the views below it that the keys and a pad move.
class ModViewKeys extends InheritedWidget {
  const ModViewKeys({super.key, required this.views, required super.child});

  final List<ModKeyView> views;

  static List<ModKeyView>? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ModViewKeys>()?.views;

  @override
  bool updateShouldNotify(ModViewKeys old) => old.views != views;
}

/// Scrolls the list [child] along [axis] with the keys, a pad and the wheel.
/// The list has to take the [PrimaryScrollController]. [show] is the number
/// of the child to bring into view, the first is 1. The list goes there when
/// the number changes. Left and right go to the nearest one of [stops], the
/// numbers of children, before or after the middle of the view. The list fades
/// over [fade] pixels at an end behind which it goes on.
class ModList extends StatefulWidget {
  const ModList({
    super.key,
    this.axis = Axis.vertical,
    this.show,
    this.stops = const [],
    this.fade = 0,
    required this.child,
  });

  final Axis axis;
  final int? show;
  final List<int> stops;
  final double fade;
  final Widget child;

  @override
  State<ModList> createState() => _ModListState();
}

class _ModListState extends State<ModList> implements ModKeyView {
  /// A notch of the wheel moves about two lines.
  final _scroll = UiScrollController(step: () => 100);
  List<ModKeyView>? _keys;

  @override
  void initState() {
    super.initState();
    _showLater();
  }

  @override
  void didUpdateWidget(ModList old) {
    super.didUpdateWidget(old);
    if (widget.show != old.show) _showLater();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final keys = ModViewKeys.of(context);
    if (identical(keys, _keys)) return;
    _keys?.remove(this);
    _keys = keys?..add(this);
  }

  @override
  void dispose() {
    _keys?.remove(this);
    _scroll.dispose();
    super.dispose();
  }

  void _showLater() {
    final n = widget.show;
    if (n == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _goTo(n - 1));
  }

  /// True when the list's first child is at its end, such as for the latest
  /// line at the bottom.
  bool get _reversed => axisDirectionIsReversed(_scroll.position.axisDirection);

  @override
  bool pan(TraversalDirection d) {
    if (!_scroll.hasClients) return false;
    final side = d == TraversalDirection.left || d == TraversalDirection.right;
    final back = d == TraversalDirection.left || d == TraversalDirection.up;
    final sign = back == _reversed ? 1 : -1;
    if (side && widget.stops.isNotEmpty) {
      _toStop(sign);
      return true;
    }
    final p = _scroll.position;
    if (side != (widget.axis == Axis.horizontal)) return false;
    if (p.maxScrollExtent <= p.minScrollExtent) return false;
    _scroll.glideTo(_scroll.goal + sign * p.viewportDimension / 5);
    return true;
  }

  @override
  void zoom(double factor) {}

  /// The list's sliver, null for a scroll view of a single child.
  RenderSliverMultiBoxAdaptor? _sliver() {
    RenderSliverMultiBoxAdaptor? found;
    void visit(RenderObject o) {
      if (found != null) return;
      o is RenderSliverMultiBoxAdaptor ? found = o : o.visitChildren(visit);
    }

    if (context.findRenderObject() case final o?) visit(o);
    return found;
  }

  /// The child [index] of [list] while it is laid out.
  static RenderBox? _childAt(RenderSliverMultiBoxAdaptor list, int index) {
    for (var c = list.firstChild; c != null; c = list.childAfter(c)) {
      if (list.indexOf(c) == index) return c;
    }
    return null;
  }

  /// The scroll offset with [child] in the middle of the view, as near as the
  /// list's ends allow.
  double _middleOf(RenderBox child) {
    final p = _scroll.position;
    return RenderAbstractViewport.of(child)
        .getOffsetToReveal(child, 0.5)
        .offset
        .clamp(
          p.minScrollExtent,
          math.max(p.minScrollExtent, p.maxScrollExtent),
        );
  }

  /// Goes to the next stop that moves the list, towards larger numbers for a
  /// [sign] of 1. A stop near the list's end that shows already is passed.
  void _toStop(int sign) {
    final list = _sliver();
    final first = list?.firstChild, last = list?.lastChild;
    if (list == null || first == null || last == null) return;
    final from = _scroll.goal;
    final stops = [...widget.stops]..sort((a, b) => (a - b) * sign);
    for (final n in stops) {
      final i = n - 1;
      if (_childAt(list, i) case final child?) {
        if ((_middleOf(child) - from) * sign > 1) return _goTo(i);
      } else if (sign > 0 ? i > list.indexOf(last) : i < list.indexOf(first)) {
        return _goTo(i);
      }
    }
  }

  /// Glides to the child [index]. The list lays out only the children around
  /// its view. It first jumps to the place that a child far away should have
  /// by the size of the others, a few times when they differ much.
  void _goTo(int index, [int tries = 0]) {
    if (!mounted || !_scroll.hasClients || index < 0) return;
    final list = _sliver();
    final first = list?.firstChild, last = list?.lastChild;
    if (list == null || first == null || last == null) return;
    if (_childAt(list, index) case final child?) {
      return _scroll.glideTo(_middleOf(child));
    }
    final a = list.indexOf(first), b = list.indexOf(last);
    final start = list.childScrollOffset(first)!;
    final size =
        (list.childScrollOffset(last)! +
            (widget.axis == Axis.vertical
                ? last.size.height
                : last.size.width) -
            start) /
        (b - a + 1);
    final p = _scroll.position, before = p.pixels;
    p.jumpTo(
      (start + (index - a) * size).clamp(p.minScrollExtent, p.maxScrollExtent),
    );
    if (tries >= 20 || p.pixels == before) return;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _goTo(index, tries + 1),
    );
  }

  /// Makes the ends of the view transparent.
  Shader _fade(Rect r) {
    final p = _scroll.position;
    final vertical = widget.axis == Axis.vertical;
    final view = vertical ? r.height : r.width;
    final edge = (widget.fade / math.max(1, view)).clamp(0.0, 0.5);
    // The end fades in with the first pixels behind it.
    Color end(double behind) => Color.from(
      alpha: 1 - (behind / widget.fade).clamp(0, 1),
      red: 0,
      green: 0,
      blue: 0,
    );
    final low = end(p.pixels - p.minScrollExtent);
    final high = end(p.maxScrollExtent - p.pixels);
    const solid = Color(0xFF000000);
    return LinearGradient(
      begin: vertical ? Alignment.topCenter : Alignment.centerLeft,
      end: vertical ? Alignment.bottomCenter : Alignment.centerRight,
      stops: [0, edge, 1 - edge, 1],
      colors: [_reversed ? high : low, solid, solid, _reversed ? low : high],
    ).createShader(r);
  }

  @override
  Widget build(BuildContext context) => PrimaryScrollController(
    controller: _scroll,
    child: ModPointerArea(
      scrolls: true,
      child: widget.fade <= 0
          ? widget.child
          : ListenableBuilder(
              listenable: _scroll,
              builder: (context, child) => ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: _fade,
                child: child,
              ),
              child: widget.child,
            ),
    ),
  );
}
