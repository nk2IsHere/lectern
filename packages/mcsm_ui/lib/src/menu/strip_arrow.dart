// The arrows at the ends of the episode select's card row.
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../theme/ui_theme.dart';

/// One end of the card row, [side] -1 left and 1 right: a shade from black
/// at the view's edge to transparent over the cards, with a pixel chevron
/// on it that points to [side]. The chevron brightens under the mouse and
/// moves a little to [side] while pressed. While [enabled] is false it is
/// dim and takes no clicks. [width] and [height] are in reference pixels
/// and [chevronY] is the chevron's middle from the top.
class UiStripArrow extends StatefulWidget {
  const UiStripArrow({
    super.key,
    required this.side,
    required this.enabled,
    required this.onPressed,
    required this.width,
    required this.height,
    required this.chevronY,
  });

  final int side;
  final bool enabled;
  final VoidCallback onPressed;
  final double width, height, chevronY;

  /// The chevron's middle from the view's edge, in reference pixels.
  static const chevronX = 64.0;

  /// The clickable part from the view's edge, in reference pixels.
  static const hitWidth = 128.0;

  @override
  State<UiStripArrow> createState() => _UiStripArrowState();
}

class _UiStripArrowState extends State<UiStripArrow> {
  bool _hover = false, _down = false;

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    final w = widget;
    final right = w.side > 0;
    final lit = w.enabled && _hover;
    return SizedBox(
      width: w.width * px,
      height: w.height * px,
      child: Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: _Shade(
                  right: right,
                  y: w.chevronY * px,
                  alpha: lit ? 0.92 : 0.8,
                ),
              ),
            ),
          ),
          Positioned(
            left: right ? (w.width - UiStripArrow.hitWidth) * px : 0,
            width: UiStripArrow.hitWidth * px,
            top: 0,
            bottom: 0,
            child: MouseRegion(
              onEnter: (_) => setState(() => _hover = true),
              onExit: (_) => setState(() {
                _hover = false;
                _down = false;
              }),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: w.enabled
                    ? (_) => setState(() => _down = true)
                    : null,
                onTapCancel: () => setState(() => _down = false),
                onTapUp: (_) => setState(() => _down = false),
                onTap: w.enabled ? w.onPressed : null,
                child: CustomPaint(
                  painter: _Chevron(
                    side: w.side,
                    px: px,
                    x: right
                        ? UiStripArrow.hitWidth - UiStripArrow.chevronX
                        : UiStripArrow.chevronX,
                    y: w.chevronY,
                    nudge: _down ? 4 : 0,
                    alpha: !w.enabled
                        ? 0.25
                        : lit
                        ? 1
                        : 0.8,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A shade of black at [alpha] on the view's edge at [y], fading out in an
/// ellipse as wide as the box and as high as the box.
class _Shade extends CustomPainter {
  _Shade({required this.right, required this.y, required this.alpha});

  final bool right;
  final double y, alpha;

  @override
  void paint(Canvas canvas, Size size) {
    final rx = size.width, ry = size.height / 2;
    final cx = right ? size.width : 0.0;
    // The gradient's own matrix makes its circle an ellipse about its
    // centre.
    final m = Float64List(16)
      ..[0] = 1
      ..[5] = ry / rx
      ..[10] = 1
      ..[13] = y - y * ry / rx
      ..[15] = 1;
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(cx, y),
          rx,
          [
            Color.fromRGBO(0, 0, 0, alpha),
            Color.fromRGBO(0, 0, 0, alpha * 0.5),
            const Color(0x00000000),
          ],
          const [0, 0.5, 1],
          TileMode.clamp,
          m,
        ),
    );
  }

  @override
  bool shouldRepaint(_Shade old) =>
      old.right != right || old.y != y || old.alpha != alpha;
}

/// The strip's pixel chevron on its own, pointing to [side], [block]
/// reference pixels a block, at [alpha] and moved [nudge] to [side].
class UiPixelChevron extends StatelessWidget {
  const UiPixelChevron({
    super.key,
    required this.side,
    this.block = 7,
    this.alpha = 1,
    this.nudge = 0,
  });

  final int side;
  final double block, alpha, nudge;

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    return SizedBox(
      width: (5 * block + 6) * px,
      height: (7 * block + 6) * px,
      child: CustomPaint(
        painter: _Chevron(
          side: side,
          px: px,
          x: (5 * block + 6) / 2,
          y: (7 * block + 6) / 2,
          nudge: nudge,
          alpha: alpha,
          block: block,
        ),
      ),
    );
  }
}

/// A chevron of square pixels, 7 blocks high, with its middle at ([x], [y])
/// reference pixels moved [nudge] to [side], and a soft shadow as the menus'
/// bitmap text has.
class _Chevron extends CustomPainter {
  _Chevron({
    required this.side,
    required this.px,
    required this.x,
    required this.y,
    required this.nudge,
    required this.alpha,
    this.block = 7,
  });

  final int side;
  final double px, x, y, nudge, alpha, block;

  /// The chevron's columns by row, pointing right.
  static const _rows = [0, 1, 2, 3, 2, 1, 0];

  @override
  void paint(Canvas canvas, Size size) {
    final b = block * px;
    final w = 5 * b, h = _rows.length * b;
    final x0 = (x + nudge * side) * px - w / 2, y0 = y * px - h / 2;
    void draw(Offset at, Color c) {
      final paint = Paint()..color = c;
      for (final (r, c) in _rows.indexed) {
        // Each row is two blocks wide.
        final col = side > 0 ? c : 3 - c;
        canvas.drawRect(
          Rect.fromLTWH(x0 + col * b + at.dx, y0 + r * b + at.dy, 2 * b, b),
          paint,
        );
      }
    }

    draw(Offset(px * 3, px * 3), Color.fromRGBO(0, 0, 0, 0.6 * alpha));
    draw(Offset.zero, Color.fromRGBO(255, 255, 255, alpha));
  }

  @override
  bool shouldRepaint(_Chevron old) =>
      old.side != side ||
      old.px != px ||
      old.x != x ||
      old.y != y ||
      old.nudge != nudge ||
      old.alpha != alpha ||
      old.block != block;
}
