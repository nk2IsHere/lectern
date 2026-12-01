// The menus' one arrow, a pixel chevron, and the episode select's card row
// ends with it.
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../theme/ui_theme.dart';

/// One end of the card row, [side] -1 left and 1 right: a band of black at
/// the view's edge that fades out towards the cards, with a pixel chevron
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
  bool _hover = false;

  static const _chevronBox = 7 * 7 + 6.0;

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
                painter: _Shade(right: right, alpha: lit ? 0.95 : 0.9),
              ),
            ),
          ),
          Positioned(
            left: right ? (w.width - UiStripArrow.hitWidth) * px : 0,
            width: UiStripArrow.hitWidth * px,
            top: 0,
            bottom: 0,
            child: UiArrowButton(
              side: w.side,
              enabled: w.enabled,
              onPressed: w.onPressed,
              block: 7,
              width: UiStripArrow.hitWidth,
              height: w.height,
              // The chevron's box is 7 blocks and its shadow high.
              alignment: Alignment(
                0,
                (2 * w.chevronY - _chevronBox) / (w.height - _chevronBox) - 1,
              ),
              onHover: (h) => setState(() => _hover = h),
            ),
          ),
        ],
      ),
    );
  }
}

/// The menus' one arrow, the pixel chevron pointing to [side] in a box of
/// [width] by [height] reference pixels that takes the clicks. It is
/// bright under the mouse, eases into the pressed look and a step to
/// [side] while pressed. It is dim with no clicks while [enabled] is
/// false. [block] sets its size, 7 reference pixels for the episode
/// strip's.
class UiArrowButton extends StatefulWidget {
  const UiArrowButton({
    super.key,
    required this.side,
    required this.onPressed,
    this.enabled = true,
    this.block = 4,
    this.width = 56,
    this.height = 56,
    this.alignment = Alignment.center,
    this.onHover,
  });

  final int side;
  final VoidCallback onPressed;
  final bool enabled;
  final double block, width, height;

  /// The chevron's place in the box.
  final Alignment alignment;

  /// Called when the mouse comes over the box and leaves it.
  final ValueChanged<bool>? onHover;

  @override
  State<UiArrowButton> createState() => _UiArrowButtonState();
}

class _UiArrowButtonState extends State<UiArrowButton> {
  bool _hover = false;
  bool _down = false;

  void _setDown(bool down) {
    if (_down != down) setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    final w = widget;
    return MouseRegion(
      cursor: w.enabled ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: (_) {
        setState(() => _hover = true);
        w.onHover?.call(true);
      },
      onExit: (_) {
        setState(() => _hover = false);
        w.onHover?.call(false);
      },
      child: Listener(
        onPointerDown: w.enabled ? (_) => _setDown(true) : null,
        onPointerUp: (_) => _setDown(false),
        onPointerCancel: (_) => _setDown(false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: w.enabled ? w.onPressed : null,
          child: SizedBox(
            width: w.width * px,
            height: w.height * px,
            child: Align(
              alignment: w.alignment,
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: _down ? 1 : 0),
                duration: UiMotion.of(Duration(milliseconds: _down ? 80 : 120)),
                curve: Curves.easeOut,
                builder: (context, t, _) => UiPixelChevron(
                  side: w.side,
                  block: w.block,
                  nudge: w.block * t,
                  alpha: !w.enabled
                      ? 0.25
                      : _hover
                      ? 1 - 0.25 * t
                      : 0.8,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A band of black at [alpha] from the view's edge, even over the outer
/// three tenths of the box and fading out along the menus' smooth falloff
/// over the rest towards the cards, its top and bottom fading out too. A
/// card under it fades into the band.
class _Shade extends CustomPainter {
  _Shade({required this.right, required this.alpha});

  /// The band's mask from its middle out to its top, mirrored to its
  /// bottom.
  static final _ends = UiShade.colors(const Color(0xFF000000), hold: 0.25);
  static final _endStops = UiShade.stops(hold: 0.25);

  final bool right;
  final double alpha;

  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size;
    final edge = right ? size.width : 0.0, inner = size.width - edge;
    final dark = Color.fromRGBO(0, 0, 0, alpha);
    canvas
      ..saveLayer(box, Paint())
      ..drawRect(
        box,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(edge, 0),
            Offset(inner, 0),
            UiShade.colors(dark, hold: 0.3),
            UiShade.stops(hold: 0.3),
          ),
      )
      ..drawRect(
        box,
        Paint()
          ..blendMode = BlendMode.dstIn
          ..shader = ui.Gradient.linear(
            Offset(0, size.height / 2),
            Offset.zero,
            _ends,
            _endStops,
            TileMode.mirror,
          ),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_Shade old) => old.right != right || old.alpha != alpha;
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
    this.nudge = 0,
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
