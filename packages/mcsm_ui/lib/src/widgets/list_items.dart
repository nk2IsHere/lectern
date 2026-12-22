// The rows of S2's list menus, ListButton, ListToggle, ListSlider and the
// ListLabel header, placed as their UI scenes place their agents
// [SRC ui_listButton.scene, ui_listToggle.scene, ui_listSlider.scene].
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../theme/ui_focus.dart';
import '../theme/ui_skin.dart';
import '../theme/ui_sounds.dart';
import '../theme/ui_text.dart';
import '../theme/ui_theme.dart';

/// The text styles of S2's menus, from the agents' prop chains.
abstract final class UiStyles {
  /// A list button's label (`ui_listButton_label`, `ui_textMenu.prop`).
  static const buttonLabel = UiTextStyle(
    font: 'GameplayDisplaySmall',
    shadowHeight: 4,
    shadowColor: Color(0xCC000000),
  );

  /// A toggle's or slider's label and value. The scene's text colour is a
  /// light blue. The shipped rows draw white [ORACLE ep201 Audio/Display
  /// settings at 1280x720, labels and values at 246 to 255].
  static const rowLabel = UiTextStyle(
    font: 'GameplayDisplaySmall',
    shadowHeight: 3,
    shadowColor: Color(0xFF000000),
  );

  /// A list's header (`ui_listLabel.prop`).
  static const header = UiTextStyle(
    font: 'GameplayDisplaySmall',
    shadowHeight: 3,
    shadowColor: Color(0xFF000000),
  );

  /// A legend button's text (`ui_legendButton.prop`), white at 0.3 alpha
  /// and 0.9 glyph scale.
  static const legend = UiTextStyle(
    font: 'GameplayDisplaySmall',
    color: Color.fromRGBO(255, 255, 255, 0.3),
    shadowHeight: 3,
    shadowColor: Color(0xFF000000),
    glyphScale: 0.9,
  );

  /// Body text of popups and descriptions (Gotham Light).
  static const body = UiTextStyle(font: 'MenuBodySmall', shadowHeight: 2);

  /// A screen's title (Mojang Bitmap at 72).
  static const title = UiTextStyle(
    font: 'GameplayDisplayLarge',
    shadowHeight: 4,
    shadowColor: Color(0xCC000000),
  );
}

/// The label colours of a list button. The deselected label is dimmed and
/// the selected one white [ORACLE ep201 settings at 1280x720, label texels at 0.8 and 1].
const _deselected = Color.fromRGBO(204, 204, 204, 1);
const _lockedLabel = Color.fromRGBO(128, 128, 128, 1);

/// [child] in its pressed look while [pressed]: two reference pixels lower
/// and darker. It eases in over 80 ms and back out over 120 ms, and a press
/// shorter than its ease in still shows it whole.
class UiPressedLook extends StatefulWidget {
  const UiPressedLook({super.key, required this.pressed, required this.child});

  final bool pressed;
  final Widget child;

  @override
  State<UiPressedLook> createState() => _UiPressedLookState();
}

class _UiPressedLookState extends State<UiPressedLook>
    with SingleTickerProviderStateMixin {
  late final _t = AnimationController(
    vsync: this,
    duration: UiMotion.of(const Duration(milliseconds: 80)),
    reverseDuration: UiMotion.of(const Duration(milliseconds: 120)),
    value: widget.pressed ? 1 : 0,
  );

  /// Keeps the child's state as the look goes around it and off it again. A
  /// tap that began on a control inside the child ends on that control.
  final _child = GlobalKey();

  @override
  void didUpdateWidget(UiPressedLook old) {
    super.didUpdateWidget(old);
    if (widget.pressed == old.pressed) return;
    if (widget.pressed) {
      _t.forward();
    } else {
      // A release before the press shows whole goes back out after it.
      _t.forward().whenCompleteOrCancel(() {
        if (mounted && !widget.pressed) _t.reverse();
      });
    }
  }

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _t,
    child: KeyedSubtree(key: _child, child: widget.child),
    builder: (context, child) {
      final t = Curves.easeOut.transform(_t.value);
      if (t == 0) return child!;
      final px = UiScale.of(context);
      final c = (255 - 0x44 * t).round();
      return Transform.translate(
        offset: Offset(0, 2 * px * t),
        child: ColorFiltered(
          colorFilter: ColorFilter.mode(
            Color.fromARGB(255, c, c, c),
            BlendMode.modulate,
          ),
          child: child,
        ),
      );
    },
  );
}

/// [child] with its pressed look from the pointer's own down and up, at
/// once on the press, where a tap's down comes only with its up.
class UiPressable extends StatefulWidget {
  const UiPressable({
    super.key,
    required this.child,
    this.onTap,
    this.enabled = true,
  });

  final Widget child;
  final VoidCallback? onTap;
  final bool enabled;

  @override
  State<UiPressable> createState() => _UiPressableState();
}

class _UiPressableState extends State<UiPressable> {
  bool _down = false;

  void _set(bool down) {
    if (_down != down) setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: widget.enabled ? (_) => _set(true) : null,
    onPointerUp: (_) => _set(false),
    onPointerCancel: (_) => _set(false),
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.enabled ? widget.onTap : null,
      child: UiPressedLook(pressed: _down, child: widget.child),
    ),
  );
}

/// S2's ListButton, the list button texture in its four states with a
/// centred label. It is 6.7 by 0.9 units unless [width] in reference pixels
/// is given.
class UiListButton extends StatelessWidget {
  const UiListButton({
    super.key,
    required this.label,
    this.onPressed,
    this.locked = false,
    this.autofocus = false,
    this.width,
    this.onSelected,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool locked, autofocus;
  final double? width;
  final VoidCallback? onSelected;

  @override
  Widget build(BuildContext context) => UiControl(
    autofocus: autofocus,
    enabled: !locked,
    onPressed: onPressed,
    onSelected: onSelected,
    stateBuilder: (context, selected, pressed) => UiListButtonLook(
      label: label,
      selected: selected,
      locked: locked,
      pressed: pressed,
      width: width,
    ),
  );
}

/// The look of a [UiListButton] in a given state, for a button whose state
/// the game owns.
class UiListButtonLook extends StatelessWidget {
  const UiListButtonLook({
    super.key,
    required this.label,
    this.selected = false,
    this.locked = false,
    this.pressed = false,
    this.width,
    this.inset = EdgeInsets.zero,
  });

  final String label;
  final bool selected, locked, pressed;
  final double? width;

  /// The stone's margin inside the button's box, in reference pixels.
  final EdgeInsets inset;

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    final w = width ?? UiSkin.listButtonSize.width;
    return SizedBox(
      width: w * px,
      height: UiSkin.listButtonSize.height * px,
      child: UiPressedLook(
        pressed: pressed,
        child: UiFocusFrame(
          on: selected,
          locked: locked,
          child: Padding(
            padding: inset * px,
            child: UiSliceBox(
              UiSkin.listButton,
              state: locked ? 2 : 0,
              child: Center(
                child: Transform.translate(
                  offset: Offset(0, -0.05 * uiUnit * px),
                  child: UiText(
                    label,
                    style: UiStyles.buttonLabel.copyWith(
                      color: locked
                          ? _lockedLabel
                          : selected
                          ? const Color(0xFFFFFFFF)
                          : _deselected,
                    ),
                    width: math.min(5.25 * uiUnit, w - 0.6 * uiUnit),
                    maxLines: 1,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A wide row of a toggle or slider, the wide button texture of 12 by 0.929
/// units with [children] placed in units from the row's centre.
class _WideRow extends StatelessWidget {
  const _WideRow({required this.selected, required this.children});

  final bool selected;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    return SizedBox(
      width: UiSkin.wideButtonSize.width * px,
      height: UiSkin.wideButtonSize.height * px,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: UiSliceBox(UiSkin.wideButton, state: selected ? 1 : 0),
          ),
          ...children,
        ],
      ),
    );
  }
}

/// A child centred vertically with its left edge at [x] units from the
/// row's centre, or its centre there with [centred].
Widget _atX(
  BuildContext context,
  double x,
  Widget child, {
  bool centred = false,
  double? width,
}) {
  final px = UiScale.of(context);
  final cx = (UiSkin.wideButtonSize.width / 2 + x * uiUnit) * px;
  final w = (width ?? 0) * px;
  return Positioned(
    left: centred ? cx - w / 2 : cx,
    top: 0,
    bottom: 0,
    width: width == null ? null : w,
    child: Align(
      alignment: centred ? Alignment.center : Alignment.centerLeft,
      child: child,
    ),
  );
}

/// S2's ListToggle, a label at the left and a value between two arrows. Left
/// and right step the value, and a click or a press steps it right.
class UiListToggle extends StatelessWidget {
  const UiListToggle({
    super.key,
    required this.label,
    required this.values,
    required this.index,
    required this.onChanged,
    this.autofocus = false,
    this.locked = false,
  });

  final String label;
  final List<String> values;
  final int index;
  final ValueChanged<int> onChanged;
  final bool autofocus, locked;

  void _step(BuildContext context, int step) {
    if (locked || values.isEmpty) return;
    final n = (index + step) % values.length;
    UiTheme.of(context).sounds.play(UiSound.select);
    onChanged(n < 0 ? n + values.length : n);
  }

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    final value = index >= 0 && index < values.length ? values[index] : '';
    // The row's agents are placed from the reference agent, and the button
    // is 0.1 units left of it. Each place is 0.1 units further right of the
    // button's centre.
    return UiControl(
      autofocus: autofocus,
      enabled: !locked,
      onPressed: () => _step(context, 1),
      onAdjust: (s) => _step(context, s),
      pressSound: UiSound.select,
      builder: (context, selected) => _WideRow(
        selected: selected,
        children: [
          _atX(
            context,
            -5.25,
            UiText(
              label,
              style: UiStyles.rowLabel,
              align: UiAlign.left,
              width: 4.5 * uiUnit,
              maxLines: 2,
            ),
          ),
          _atX(
            context,
            2.15,
            UiText(
              value,
              style: UiStyles.rowLabel,
              width: 4.5 * uiUnit,
              maxLines: 2,
            ),
            centred: true,
            width: 4.5 * uiUnit,
          ),
          for (final (x, turn) in const [(-0.4, -0.25), (4.7, 0.25)])
            _atX(
              context,
              x,
              GestureDetector(
                onTap: () => _step(context, turn < 0 ? -1 : 1),
                child: Opacity(
                  opacity: selected ? 1 : 0.3,
                  child: RotatedBox(
                    quarterTurns: turn < 0 ? 3 : 1,
                    child: SizedBox.square(
                      dimension: 0.64 * uiUnit * px,
                      child: const UiImage('ui_listToggle_arrow'),
                    ),
                  ),
                ),
              ),
              centred: true,
              width: 0.64 * uiUnit,
            ),
        ],
      ),
    );
  }
}

/// S2's ListSlider: a label and a bar with its fill and handle, [value]
/// from 0 to 1 in steps of 0.1 [SRC UI_Slider.lua incrementStep]. A click
/// or drag on the bar sets the value.
class UiListSlider extends StatelessWidget {
  const UiListSlider({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.autofocus = false,
  });

  final String label;
  final double value;
  final ValueChanged<double> onChanged;
  final bool autofocus;

  static const _step = 0.1;

  void _set(BuildContext context, double v) {
    final c = ((v / _step).round() * _step).clamp(0.0, 1.0);
    if (c == value) return;
    UiTheme.of(
      context,
    ).sounds.play(c > value ? UiSound.sliderUp : UiSound.sliderDown);
    onChanged(c);
  }

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    final barW = UiSkin.sliderBarSize.width, barH = UiSkin.sliderBarSize.height;
    // The bar's origin is its left end, 0.6 units left of the row's centre.
    // The handle runs from 0.2 to 5.25 units along it [SRC UI_Slider.lua
    // Slider:Update over the bar's extents].
    const barX = -0.6;
    final v = value.clamp(0.0, 1.0);
    return UiControl(
      autofocus: autofocus,
      onAdjust: (s) => _set(context, value + s * _step),
      pressSound: UiSound.select,
      builder: (context, selected) => _WideRow(
        selected: selected,
        children: [
          _atX(
            context,
            -5.25,
            UiText(
              label,
              style: UiStyles.rowLabel,
              align: UiAlign.left,
              width: 4 * uiUnit,
              maxLines: 1,
            ),
          ),
          Positioned(
            left: (UiSkin.wideButtonSize.width / 2 + barX * uiUnit) * px,
            top: (UiSkin.wideButtonSize.height - barH) / 2 * px,
            width: barW * px,
            height: barH * px,
            child: LayoutBuilder(
              builder: (context, c) => GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => _set(context, _along(d.localPosition.dx, px)),
                onHorizontalDragUpdate: (d) =>
                    _set(context, _along(d.localPosition.dx, px)),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    const Positioned.fill(
                      child: UiSliceBox(UiSkin.sliderBar, opacity: 0.9),
                    ),
                    Positioned(
                      left: 0,
                      top: 0,
                      bottom: 0,
                      width: barW * v * px,
                      // The fill's look is not traced; the selected
                      // button's blue inside the bar's border stands in.
                      child: Padding(
                        padding: EdgeInsets.all(0.06 * uiUnit * px),
                        child: const ColoredBox(color: Color(0xB06E6EDC)),
                      ),
                    ),
                    Positioned(
                      left:
                          ((0.2 + 5.05 * v) * uiUnit -
                              UiSkin.sliderHandleSize / 2) *
                          px,
                      top: (barH - UiSkin.sliderHandleSize) / 2 * px,
                      width: UiSkin.sliderHandleSize * px,
                      height: UiSkin.sliderHandleSize * px,
                      child: UiImage(
                        selected
                            ? 'ui_listSlider_handleSelected'
                            : 'ui_listSlider_handle',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static double _along(double x, double px) => (x / px / uiUnit - 0.2) / 5.05;
}

/// S2's ListLabel, the header text of a list.
class UiHeader extends StatelessWidget {
  const UiHeader(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) =>
      UiText(text, style: UiStyles.header, maxLines: 1);
}
