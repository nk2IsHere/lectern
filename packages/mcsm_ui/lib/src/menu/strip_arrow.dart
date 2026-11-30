// The arrow buttons at the ends of the episode select's card row.
import 'package:flutter/widgets.dart';

import '../theme/ui_skin.dart';
import '../theme/ui_theme.dart';
import '../widgets/list_items.dart' show UiPressedLook;

/// A button with a pixel chevron that points to [side], -1 left and 1 right,
/// on a dark plate. It lights up under the mouse with the menus' focus look
/// and draws pressed in while held. While [enabled] is false it is dim and
/// takes no clicks.
class UiStripArrow extends StatefulWidget {
  const UiStripArrow({
    super.key,
    required this.side,
    required this.enabled,
    required this.onPressed,
  });

  final int side;
  final bool enabled;
  final VoidCallback onPressed;

  @override
  State<UiStripArrow> createState() => _UiStripArrowState();
}

class _UiStripArrowState extends State<UiStripArrow> {
  bool _hover = false, _down = false;

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    final on = widget.enabled;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() {
        _hover = false;
        _down = false;
      }),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: on ? (_) => setState(() => _down = true) : null,
        onTapCancel: () => setState(() => _down = false),
        onTapUp: (_) => setState(() => _down = false),
        onTap: on ? widget.onPressed : null,
        child: Opacity(
          opacity: on ? 1 : 0.35,
          child: UiPressedLook(
            pressed: _down,
            child: UiFocusFrame(
              on: on && _hover,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0xB3000000),
                  border: Border.all(
                    color: const Color(0x59FFFFFF),
                    width: 2 * px,
                  ),
                ),
                child: CustomPaint(
                  painter: _Chevron(widget.side, px),
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A chevron of square pixels, 7 blocks high, with a shadow one block down
/// and right as the menus' bitmap text has.
class _Chevron extends CustomPainter {
  _Chevron(this.side, this.px);

  final int side;
  final double px;

  /// The chevron's columns by row, pointing right.
  static const _rows = [0, 1, 2, 3, 2, 1, 0];

  @override
  void paint(Canvas canvas, Size size) {
    final b = 8 * px;
    final w = 5 * b, h = _rows.length * b;
    final x0 = (size.width - w) / 2, y0 = (size.height - h) / 2;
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

    draw(Offset(px * 3, px * 3), const Color(0xCC000000));
    draw(Offset.zero, const Color(0xFFFFFFFF));
  }

  @override
  bool shouldRepaint(_Chevron old) => old.side != side || old.px != px;
}
