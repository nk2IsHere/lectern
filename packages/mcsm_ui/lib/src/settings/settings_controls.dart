// The value controls of the settings rows in S2's and Minecraft's look: a
// pixel checkbox, segments and a dropdown on S2's stone list button, S2's
// slider bar and handle, the pixel chevron of S2's list toggle and the
// glyphs of keys and pad buttons.
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../theme/ui_skin.dart';
import '../theme/ui_text.dart';
import '../theme/ui_theme.dart';
import '../widgets/list_items.dart';
import 'settings_bars.dart' show UiDropdownList;

/// The sizes that every value control and button of the menus share, in
/// reference pixels.
abstract final class UiMetrics {
  /// The height of a value control in a row and of the cells of a binding.
  static const control = 52.0;

  /// The width of the value column that every control fills.
  static const value = 420.0;

  /// The height of a button on its own, such as a popup's or Done, S2's
  /// list button's.
  static const button = 90.0;

  /// The room at each side of a button's label and the least width of a
  /// button sized to its label.
  static const buttonPad = 32.0, buttonMinWidth = 160.0;
}

/// [child], a label on a control, lifted to the control's middle. The
/// bitmap fonts' boxes hold room under the glyphs.
class UiLift extends StatelessWidget {
  const UiLift({super.key, required this.child, this.by = 3});

  final Widget child;
  final double by;

  @override
  Widget build(BuildContext context) => Transform.translate(
    offset: Offset(0, -by * UiScale.of(context)),
    child: child,
  );
}

/// The states of S2's list button texture that the controls draw: the
/// stone, the selection's blue fill with its yellow frame, the dark fill and
/// the dark fill with the yellow frame.
abstract final class UiStone {
  static const normal = 0, selected = 1, dark = 2, darkFramed = 3;
}

/// A stone surface of S2's list button texture in [state] filling its box,
/// with [child] over it. A texel of the texture's border is a reference
/// pixel at any size, as on the shipped 90 pixel high button.
class UiStoneBox extends StatelessWidget {
  const UiStoneBox({
    super.key,
    this.state = UiStone.normal,
    this.tint,
    this.child,
  });

  final int state;

  /// A colour that the stone is multiplied with.
  final Color? tint;
  final Widget? child;

  @override
  Widget build(BuildContext context) => state == UiStone.selected
      ? UiFocusFrame(
          on: true,
          child: UiSliceBox(
            _stone,
            state: UiStone.normal,
            nearest: true,
            tint: tint,
            child: child,
          ),
        )
      : UiSliceBox(
          _stone,
          state: state,
          nearest: true,
          tint: tint,
          child: child,
        );

  static const _stone = UiSlice(
    'ui_listButton_background',
    Rect.fromLTRB(0, 0.0372, 1, 0.213),
    border: EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    stateStep: Offset(0, 0.25),
    texelPx: 1,
  );
}

/// S2's list toggle arrow, a pixel chevron, turned [quarterTurns] from
/// pointing up, [size] reference pixels across.
class UiChevron extends StatelessWidget {
  const UiChevron({
    super.key,
    this.quarterTurns = 0,
    this.size = 28,
    this.opacity = 1,
  });

  final int quarterTurns;
  final double size, opacity;

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    // The arrow's opaque texels, 44 by 24 of 64 by 64.
    return RotatedBox(
      quarterTurns: quarterTurns,
      child: SizedBox(
        width: size * px,
        height: size * 24 / 44 * px,
        child: UiImage(
          'ui_listToggle_arrow',
          region: const Rect.fromLTRB(10 / 64, 20 / 64, 54 / 64, 44 / 64),
          nearest: true,
          opacity: opacity,
        ),
      ),
    );
  }
}

/// A key of the keyboard as a pixel key with its [label], light grey with
/// a darker lower edge as the game's controls diagram draws its keys.
class UiKeyCap extends StatelessWidget {
  const UiKeyCap(this.label, {super.key, this.height = 48});

  final String label;
  final double height;

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(minWidth: height * px),
      child: SizedBox(
        height: height * px,
        child: CustomPaint(
          painter: _KeyPainter(height * px / 12),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              height * 0.22 * px,
              0,
              height * 0.22 * px,
              height * 0.16 * px,
            ),
            child: Center(
              widthFactor: 1,
              child: UiText(
                label,
                style: UiTextStyle(
                  font: UiStyles.rowLabel.font,
                  glyphScale: (height / 48 * 0.8).clamp(0.5, 1.0),
                  color: const Color(0xFF2A2A2A),
                ),
                maxLines: 1,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _KeyPainter extends CustomPainter {
  _KeyPainter(this.c);

  /// One pixel of the key's grid.
  final double c;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    canvas
      ..drawRect(
        Rect.fromLTWH(c, 0, w - 2 * c, h),
        Paint()..color = const Color(0xFF6E6E6E),
      )
      ..drawRect(
        Rect.fromLTWH(0, c, w, h - 2 * c),
        Paint()..color = const Color(0xFF6E6E6E),
      )
      ..drawRect(
        Rect.fromLTWH(c, c, w - 2 * c, h - 3 * c),
        Paint()..color = const Color(0xFFE4E4E4),
      )
      ..drawRect(
        Rect.fromLTWH(c, h - 3 * c, w - 2 * c, 2 * c),
        Paint()..color = const Color(0xFFA9A9A9),
      );
  }

  @override
  bool shouldRepaint(_KeyPainter old) => old.c != c;
}

/// A season texture of a glyph, [size] reference pixels square.
class UiGlyph extends StatelessWidget {
  const UiGlyph(this.texture, {super.key, this.size = 40, this.region});

  final String texture;
  final double size;
  final Rect? region;

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    return SizedBox.square(
      dimension: size * px,
      child: UiImage(texture, region: region),
    );
  }
}

/// Minecraft's pixel checkbox, a dark box with a 4 pixel frame and a green
/// check when [value]. [framed] draws the frame in the selection's yellow.
class UiCheckBox extends StatelessWidget {
  const UiCheckBox({
    super.key,
    required this.value,
    this.framed = false,
    this.enabled = true,
    this.size = 44,
  });

  final bool value, framed, enabled;
  final double size;

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    return SizedBox.square(
      dimension: size * px,
      child: CustomPaint(painter: _CheckPainter(value, framed, enabled)),
    );
  }
}

class _CheckPainter extends CustomPainter {
  _CheckPainter(this.value, this.framed, this.enabled);

  final bool value, framed, enabled;

  /// The check on a grid of 11 by 11 cells, the box's frame the outer cell.
  static const _check = [
    '...........',
    '...........',
    '........##.',
    '.......##..',
    '......##...',
    '.##..##....',
    '..####.....',
    '...##......',
    '...........',
    '...........',
    '...........',
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.width / 11;
    final frame = framed
        ? const Color(0xFFFFFF88)
        : enabled
        ? const Color(0xFF8B8B8B)
        : const Color(0xFF4A4A4A);
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFF000000),
    );
    canvas.drawRect(
      Rect.fromLTWH(c * 0.5, c * 0.5, size.width - c, size.height - c),
      Paint()..color = frame,
    );
    canvas.drawRect(
      Rect.fromLTWH(c, c, size.width - 2 * c, size.height - 2 * c),
      Paint()..color = const Color(0xFF1B1B1B),
    );
    if (!value) return;
    final green = Paint()
      ..color = enabled ? const Color(0xFF5CD43C) : const Color(0xFF4F6F47);
    final shade = Paint()..color = const Color(0xFF1F4F12);
    for (var y = 0; y < 11; y++) {
      for (var x = 0; x < 11; x++) {
        if (_check[y][x] != '#') continue;
        canvas
          ..drawRect(Rect.fromLTWH((x + 0.35) * c, (y + 0.35) * c, c, c), shade)
          ..drawRect(Rect.fromLTWH(x * c, y * c, c, c), green);
      }
    }
  }

  @override
  bool shouldRepaint(_CheckPainter old) =>
      old.value != value || old.framed != framed || old.enabled != enabled;
}

/// A row of stone segments over [values], [index] the one set: the set
/// segment dark with the yellow frame, the one under the mouse in the
/// selection's blue. A tap on a segment sets it.
class UiSegments extends StatefulWidget {
  const UiSegments({
    super.key,
    required this.values,
    required this.index,
    required this.onTap,
    this.enabled = true,
    this.width = 420,
    this.height = 52,
  });

  final List<String> values;
  final int index;
  final ValueChanged<int>? onTap;
  final bool enabled;
  final double width, height;

  @override
  State<UiSegments> createState() => _UiSegmentsState();
}

class _UiSegmentsState extends State<UiSegments> {
  int _over = -1;

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    final n = math.max(1, widget.values.length);
    const gap = 8.0;
    final w = (widget.width - gap * (n - 1)) / n;
    return SizedBox(
      width: widget.width * px,
      height: widget.height * px,
      child: Row(
        children: [
          for (final (i, v) in widget.values.indexed) ...[
            if (i > 0) SizedBox(width: gap * px),
            MouseRegion(
              onEnter: (_) => setState(() => _over = i),
              onExit: (_) => setState(() => _over = -1),
              child: UiPressable(
                onTap: widget.enabled && widget.onTap != null
                    ? () => widget.onTap!(i)
                    : null,
                child: SizedBox(
                  width: w * px,
                  height: widget.height * px,
                  child: UiStoneBox(
                    state: !widget.enabled
                        ? (i == widget.index
                              ? UiStone.darkFramed
                              : UiStone.dark)
                        : i == widget.index
                        ? UiStone.dark
                        : _over == i
                        ? UiStone.selected
                        : UiStone.normal,
                    child: Center(
                      child: UiLift(
                        child: UiText(
                          v,
                          style: UiStyles.rowLabel.copyWith(
                            glyphScale: 0.85,
                            color: _valueColour(
                              set: i == widget.index,
                              enabled: widget.enabled,
                            ),
                          ),
                          width: w - 12,
                          maxLines: 1,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

Color _valueColour({required bool set, required bool enabled}) => !enabled
    ? const Color(0xFF777777)
    : set
    ? const Color(0xFFFFFF88)
    : const Color(0xFFCCCCCC);

/// A stone dropdown showing [value] with a chevron at its right; it is
/// open while [open].
class UiDropdownBox extends StatelessWidget {
  const UiDropdownBox({
    super.key,
    required this.value,
    this.open = false,
    this.hover = false,
    this.enabled = true,
    this.width = 420,
    this.height = 52,
  });

  final String value;
  final bool open, hover, enabled;
  final double width, height;

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    return SizedBox(
      width: width * px,
      height: height * px,
      child: UiStoneBox(
        state: !enabled
            ? UiStone.dark
            : hover && !open
            ? UiStone.selected
            : UiStone.normal,
        child: Row(
          children: [
            SizedBox(width: UiDropdownList.textLeft * px),
            Expanded(
              child: UiLift(
                child: UiText(
                  value,
                  style: UiStyles.rowLabel.copyWith(
                    glyphScale: 0.85,
                    color: enabled
                        ? const Color(0xFFFFFFFF)
                        : const Color(0xFF777777),
                  ),
                  align: UiAlign.left,
                  width: width - UiDropdownList.textLeft - 62,
                  maxLines: 1,
                  ellipsis: true,
                ),
              ),
            ),
            UiChevron(quarterTurns: open ? 0 : 2, opacity: enabled ? 1 : 0.4),
            SizedBox(width: 16 * px),
          ],
        ),
      ),
    );
  }
}

/// S2's slider bar with its fill and handle at [value] from 0 to 1, [width]
/// reference pixels long. A tap or a drag along it calls [onSet] with the
/// value under the pointer.
class UiSliderBar extends StatelessWidget {
  const UiSliderBar({
    super.key,
    required this.value,
    required this.onSet,
    this.selected = false,
    this.enabled = true,
    this.width = 340,
  });

  final double value;
  final ValueChanged<double>? onSet;
  final bool selected, enabled;
  final double width;

  static const height = 40.0, handle = 44.0;

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    final v = value.clamp(0.0, 1.0);
    final run = width - handle;
    double at(double x) => ((x / px - handle / 2) / run).clamp(0.0, 1.0);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: !enabled || onSet == null
          ? null
          : (d) => onSet!(at(d.localPosition.dx)),
      onHorizontalDragUpdate: !enabled || onSet == null
          ? null
          : (d) => onSet!(at(d.localPosition.dx)),
      child: SizedBox(
        width: width * px,
        height: handle * px,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: 0,
              right: 0,
              top: (handle - height) / 2 * px,
              height: height * px,
              child: UiSliceBox(
                UiSkin.sliderBar,
                opacity: enabled ? 0.95 : 0.5,
              ),
            ),
            Positioned(
              left: 5 * px,
              top: (handle - height) / 2 * px + 5 * px,
              height: (height - 10) * px,
              width: (handle / 2 + run * v) * px,
              child: ColoredBox(
                color: enabled
                    ? const Color(0xC06E6EDC)
                    : const Color(0x80555555),
              ),
            ),
            Positioned(
              left: run * v * px,
              top: 0,
              width: handle * px,
              height: handle * px,
              child: UiImage(
                selected
                    ? 'ui_listSlider_handleSelected'
                    : 'ui_listSlider_handle',
                nearest: true,
                opacity: enabled ? 1 : 0.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A stone button with [label], in the selection's look while [hover] and
/// pressed in while [pressed].
class UiStoneButton extends StatelessWidget {
  const UiStoneButton({
    super.key,
    required this.label,
    this.hover = false,
    this.pressed = false,
    this.enabled = true,
    this.width = UiMetrics.value,
    this.height = UiMetrics.control,
  });

  final String label;
  final bool hover, pressed, enabled;

  /// The button's width, or null for its label's width with
  /// [UiMetrics.buttonPad] at each side and at least
  /// [UiMetrics.buttonMinWidth].
  final double? width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    final w = width;
    final text = UiLift(
      child: UiText(
        label,
        style: UiStyles.rowLabel.copyWith(
          glyphScale: 0.85,
          color: enabled ? const Color(0xFFFFFFFF) : const Color(0xFF777777),
        ),
        width: w == null ? null : w - 20,
        maxLines: 1,
      ),
    );
    final stone = UiPressedLook(
      pressed: pressed,
      child: UiStoneBox(
        state: !enabled
            ? UiStone.dark
            : hover
            ? UiStone.selected
            : UiStone.normal,
        child: w == null
            ? Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: UiMetrics.buttonPad * px,
                ),
                child: Center(widthFactor: 1, child: text),
              )
            : Center(child: text),
      ),
    );
    if (w != null) {
      return SizedBox(width: w * px, height: height * px, child: stone);
    }
    return ConstrainedBox(
      constraints: BoxConstraints(minWidth: UiMetrics.buttonMinWidth * px),
      child: SizedBox(height: height * px, child: stone),
    );
  }
}

/// A value between two chevrons on S2's stone, [width] reference pixels
/// wide. A click on a chevron calls [onStep] with -1 or 1, a click on the
/// value with 1.
class UiCycleBox extends StatelessWidget {
  const UiCycleBox({
    super.key,
    required this.value,
    required this.onStep,
    this.enabled = true,
    this.width = 420,
    this.height = 52,
  });

  final String value;
  final ValueChanged<int> onStep;
  final bool enabled;
  final double width, height;

  /// The width of each chevron's end of the box, in reference pixels.
  static const end = 56.0;

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    Widget chevron(int step) => GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onStep(step),
      child: SizedBox(
        width: end * px,
        height: height * px,
        child: Center(
          child: UiChevron(
            quarterTurns: step < 0 ? 3 : 1,
            size: 26,
            opacity: enabled ? 1 : 0.4,
          ),
        ),
      ),
    );
    return SizedBox(
      width: width * px,
      height: height * px,
      child: UiStoneBox(
        state: enabled ? UiStone.normal : UiStone.dark,
        child: Row(
          children: [
            chevron(-1),
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onStep(1),
                // A longer value than the room shrinks to fit it.
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: UiLift(
                      child: UiText(
                        value,
                        style: UiStyles.rowLabel.copyWith(
                          glyphScale: 0.85,
                          color: enabled
                              ? const Color(0xFFFFFFFF)
                              : const Color(0xFF777777),
                        ),
                        maxLines: 1,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            chevron(1),
          ],
        ),
      ),
    );
  }
}
