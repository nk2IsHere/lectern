// The view of a mod's screen over content larger than itself, such as a
// chart of nodes and lines. Dragging moves it and the wheel zooms.
import 'dart:async' show scheduleMicrotask;
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../theme/ui_theme.dart';
import 'mod_list.dart';
import 'mod_pointer.dart';

/// Shows [children], placed with `Positioned` and `Line` in a space of
/// [width] by [height] reference pixels. The point [x], [y] is in the middle
/// at the start, by default the middle of the content. A mouse or a finger
/// drags the content, the wheel zooms about the pointer and a trackpad does
/// both. The keys move from control to control and the view follows.
class ModPanZoom extends StatefulWidget {
  const ModPanZoom({
    super.key,
    required this.width,
    required this.height,
    this.x,
    this.y,
    this.scale = 1,
    this.minScale = 0.25,
    this.maxScale = 2,
    required this.children,
  });

  final double width, height, scale, minScale, maxScale;
  final double? x, y;
  final List<Widget> children;

  @override
  State<ModPanZoom> createState() => ModPanZoomState();

  /// Brings the control of [context] into the view that holds it, a
  /// [ModPanZoom] or a scrolling list.
  static void reveal(BuildContext context) {
    final view = context.findAncestorStateOfType<ModPanZoomState>();
    if (view != null) return view._reveal(context);
    if (Scrollable.maybeOf(context) == null) return;
    for (final p in const [
      ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      ScrollPositionAlignmentPolicy.keepVisibleAtStart,
    ]) {
      Scrollable.ensureVisible(context, alignmentPolicy: p);
    }
  }
}

/// The state of a [ModPanZoom].
class ModPanZoomState extends State<ModPanZoom>
    with SingleTickerProviderStateMixin
    implements ModKeyView {
  late final _glide = AnimationController(
    vsync: this,
    duration: UiMotion.of(const Duration(milliseconds: 160)),
  )..addListener(_glided);
  final _content = GlobalKey();

  /// The content's point in the middle of the view, and the view's pixels
  /// per pixel of the content.
  late Offset _at = Offset(
    widget.x ?? widget.width / 2,
    widget.y ?? widget.height / 2,
  );
  late double _scale = _limit(widget.scale);
  late final _shown = ValueNotifier(_scale);
  Size _view = Size.zero;
  Offset _from = Offset.zero, _to = Offset.zero;
  double _startScale = 1;
  List<ModKeyView>? _keys;

  double _limit(double s) =>
      s.clamp(widget.minScale, math.max(widget.minScale, widget.maxScale));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final keys = ModViewKeys.of(context);
    if (identical(keys, _keys)) return;
    _keys?.remove(this);
    _keys = keys?..add(this);
  }

  /// Takes new values of the start point and the scale, which a mod changes
  /// to move the view.
  @override
  void didUpdateWidget(ModPanZoom old) {
    super.didUpdateWidget(old);
    if (widget.scale != old.scale) {
      _scale = _limit(widget.scale);
      // The parts that listen are built after this view.
      scheduleMicrotask(() {
        if (mounted) _shown.value = _scale;
      });
    }
    if (widget.x != old.x || widget.y != old.y) {
      _glideTo(Offset(widget.x ?? _at.dx, widget.y ?? _at.dy));
    }
  }

  @override
  void dispose() {
    _keys?.remove(this);
    _glide.dispose();
    _shown.dispose();
    super.dispose();
  }

  void _show(Offset at, double scale) => setState(() {
    _shown.value = _scale = _limit(scale);
    _at = _inside(at);
  });

  /// [p] moved so that the view does not go past the content. Content that is
  /// smaller than the view stands in its middle.
  Offset _inside(Offset p) {
    double along(double at, double size, double view) {
      final half = view / 2 / _scale;
      return size <= 2 * half ? size / 2 : at.clamp(half, size - half);
    }

    return Offset(
      along(p.dx, widget.width, _view.width),
      along(p.dy, widget.height, _view.height),
    );
  }

  void _glided() => setState(
    () => _at = Offset.lerp(
      _from,
      _to,
      Curves.easeOutCubic.transform(_glide.value),
    )!,
  );

  void _glideTo(Offset to) {
    _from = _at;
    _to = _inside(to);
    _glide.forward(from: 0);
  }

  /// Zooms by [factor] about [p] of the view, by default its middle.
  @override
  void zoom(double factor, [Offset? p]) {
    _glide.stop();
    final d = (p ?? _view.center(Offset.zero)) - _view.center(Offset.zero);
    final to = _limit(_scale * factor);
    _show(_at + d / _scale - d / to, to);
  }

  /// Moves the view by a fifth of its size towards [d].
  @override
  bool pan(TraversalDirection d) {
    final step = Offset(_view.width, _view.height) / (5 * _scale);
    final from = _glide.isAnimating ? _to : _at;
    _glideTo(
      from +
          switch (d) {
            TraversalDirection.up => Offset(0, -step.dy),
            TraversalDirection.down => Offset(0, step.dy),
            TraversalDirection.left => Offset(-step.dx, 0),
            TraversalDirection.right => Offset(step.dx, 0),
          },
    );
    return true;
  }

  /// The room that a control keeps to the view's edge, in reference pixels.
  static const _margin = 80.0;

  void _reveal(BuildContext control) {
    final box = control.findRenderObject();
    final content = _content.currentContext?.findRenderObject();
    if (box is! RenderBox || content == null || !box.hasSize) return;
    final r = MatrixUtils.transformRect(
      box.getTransformTo(content),
      Offset.zero & box.size,
    );
    final from = _glide.isAnimating ? _to : _at;
    double along(double at, double view, double lo, double hi) {
      final half = view / 2 / _scale - _margin;
      if (hi - lo > 2 * half) return (lo + hi) / 2;
      return at.clamp(hi - half, lo + half);
    }

    final to = Offset(
      along(from.dx, _view.width, r.left, r.right),
      along(from.dy, _view.height, r.top, r.bottom),
    );
    if (to != from) _glideTo(to);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      if (_view != c.biggest) {
        _view = c.biggest;
        _at = _inside(_at);
      }
      return ModPointerArea(
        scrolls: true,
        child: Listener(
          onPointerSignal: (e) {
            if (e is! PointerScrollEvent) return;
            GestureBinding.instance.pointerSignalResolver.register(
              e,
              (_) => zoom(math.exp(-e.scrollDelta.dy / 400), e.localPosition),
            );
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onScaleStart: (_) {
              _glide.stop();
              _startScale = _scale;
            },
            onScaleUpdate: (d) {
              _show(_at - d.focalPointDelta / _scale, _scale);
              if (d.scale != 1) {
                zoom(_startScale * d.scale / _scale, d.localFocalPoint);
              }
            },
            child: ClipRect(
              child: _PanZoomBox(
                size: Size(widget.width, widget.height),
                at: _at,
                scale: _scale,
                // The larger faces of the smooth fonts draw a text that is
                // zoomed in.
                child: MediaQuery(
                  data: (MediaQuery.maybeOf(context) ?? const MediaQueryData())
                      .copyWith(
                        devicePixelRatio:
                            (MediaQuery.maybeDevicePixelRatioOf(context) ?? 1) *
                            math.max(1, widget.maxScale),
                      ),
                  child: _ZoomScope(
                    scale: _shown,
                    child: RepaintBoundary(
                      key: _content,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: widget.children,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// The scale of the [ModPanZoom] around a widget.
class _ZoomScope extends InheritedWidget {
  const _ZoomScope({required this.scale, required super.child});

  final ValueListenable<double> scale;

  @override
  bool updateShouldNotify(_ZoomScope old) => old.scale != scale;
}

/// Shows [child] in a [ModPanZoom] whose scale is at least [from] and below
/// [to], and nothing at another one. A chart leaves its small texts out this
/// way when it is far away.
class ModZoomed extends StatelessWidget {
  const ModZoomed({
    super.key,
    this.from = 0,
    this.to = double.infinity,
    required this.child,
  });

  final double from, to;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scale = context
        .dependOnInheritedWidgetOfExactType<_ZoomScope>()
        ?.scale;
    if (scale == null) return child;
    return ValueListenableBuilder<double>(
      valueListenable: scale,
      child: child,
      builder: (context, s, child) =>
          s >= from && s < to ? child! : const SizedBox.shrink(),
    );
  }
}

/// Lays its child out at [size] and draws it with the point [at] in the
/// middle of the box at [scale].
class _PanZoomBox extends SingleChildRenderObjectWidget {
  const _PanZoomBox({
    required this.size,
    required this.at,
    required this.scale,
    required super.child,
  });

  final Size size;
  final Offset at;
  final double scale;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderPanZoom(size, at, scale);

  @override
  void updateRenderObject(BuildContext context, _RenderPanZoom r) =>
      r.set(size, at, scale);
}

class _RenderPanZoom extends RenderBox
    with RenderObjectWithChildMixin<RenderBox> {
  _RenderPanZoom(this._content, this._at, this._scale);

  Size _content;
  Offset _at;
  double _scale;
  final _transform = Matrix4.identity();
  final _layer = LayerHandle<TransformLayer>();

  void set(Size content, Offset at, double scale) {
    if (content != _content) {
      _content = content;
      markNeedsLayout();
    }
    if (at != _at || scale != _scale) {
      _at = at;
      _scale = scale;
      markNeedsPaint();
    }
  }

  @override
  bool get isRepaintBoundary => true;

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  void performLayout() => child?.layout(BoxConstraints.tight(_content));

  Matrix4 get _matrix => _transform
    ..setIdentity()
    ..translateByDouble(
      size.width / 2 - _at.dx * _scale,
      size.height / 2 - _at.dy * _scale,
      0,
      1,
    )
    ..scaleByDouble(_scale, _scale, 1, 1);

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) =>
      transform.multiply(_matrix);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      result.addWithPaintTransform(
        transform: _matrix,
        position: position,
        hitTest: (result, p) => child?.hitTest(result, position: p) ?? false,
      );

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child case final c?) {
      _layer.layer = context.pushTransform(
        needsCompositing,
        offset,
        _matrix.clone(),
        (context, offset) => context.paintChild(c, offset),
        oldLayer: _layer.layer,
      );
    }
  }

  @override
  void dispose() {
    _layer.layer = null;
    super.dispose();
  }
}

/// A straight line from [x1], [y1] to [x2], [y2] of the [Stack] that holds
/// it, [width] reference pixels wide.
class ModLine extends StatelessWidget {
  const ModLine({
    super.key,
    required this.x1,
    required this.y1,
    required this.x2,
    required this.y2,
    required this.width,
    required this.color,
  });

  final double x1, y1, x2, y2, width;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final r = Rect.fromPoints(Offset(x1, y1), Offset(x2, y2)).inflate(width);
    return Positioned.fromRect(
      rect: r,
      child: IgnorePointer(
        child: CustomPaint(
          painter: _LinePainter(
            Offset(x1, y1) - r.topLeft,
            Offset(x2, y2) - r.topLeft,
            width,
            color,
          ),
        ),
      ),
    );
  }
}

class _LinePainter extends CustomPainter {
  _LinePainter(this.a, this.b, this.width, this.color);

  final Offset a, b;
  final double width;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawLine(
    a,
    b,
    Paint()
      ..color = color
      ..strokeWidth = width,
  );

  @override
  bool shouldRepaint(_LinePainter old) =>
      old.a != a || old.b != b || old.width != width || old.color != color;
}
