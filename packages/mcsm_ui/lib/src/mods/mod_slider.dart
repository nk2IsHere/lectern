// The list row and the slider of the screens of mods, in the look of the
// settings' rows.
import 'package:flutter/widgets.dart';

import '../settings/settings_controls.dart';
import '../settings/settings_screen.dart' show UiSettingsLayout;
import '../theme/ui_skin.dart';
import '../theme/ui_sounds.dart';
import '../theme/ui_text.dart';
import '../theme/ui_theme.dart';
import '../widgets/list_items.dart';
import 'mod_scope.dart';
import 'mod_screen_data.dart' show modText;

/// A row of [width] reference pixels with [label] at its left and [child] at
/// its right end.
class ModRow extends StatelessWidget {
  const ModRow({
    super.key,
    required this.label,
    required this.width,
    required this.lit,
    required this.enabled,
    required this.child,
  });

  final String label;
  final double width;
  final bool lit, enabled;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    return SizedBox(
      width: width * px,
      height: UiSettingsLayout.rowHeight * px,
      child: UiFocusFrame(
        on: lit,
        locked: !enabled,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: UiSettingsLayout.labelLeft * px,
          ),
          child: Row(
            children: [
              Expanded(
                child: ClipRect(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: UiText(
                      label,
                      style: UiStyles.rowLabel.copyWith(
                        color: !enabled
                            ? const Color(0xFF777777)
                            : lit
                            ? const Color(0xFFFFFFFF)
                            : const Color(0xFFCCCCCC),
                      ),
                      align: UiAlign.left,
                      maxLines: 1,
                    ),
                  ),
                ),
              ),
              SizedBox(width: 16 * px),
              child,
            ],
          ),
        ),
      ),
    );
  }
}

/// A slider row from [min] to [max] in steps of [step]. It shows a new value
/// at once and calls [onChange] with it. The mod's own [value] takes over as
/// it changes.
class ModSlider extends StatefulWidget {
  const ModSlider({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    required this.text,
    required this.width,
    required this.enabled,
    required this.autofocus,
    this.onChange,
    this.onSelect,
  });

  final String label;

  /// The value's text at the right end, the value itself while empty.
  final String text;
  final double value, min, max, step, width;
  final bool enabled, autofocus;
  final ValueChanged<double>? onChange;
  final VoidCallback? onSelect;

  @override
  State<ModSlider> createState() => _ModSliderState();
}

class _ModSliderState extends State<ModSlider> {
  late double _value = widget.value;

  @override
  void didUpdateWidget(ModSlider old) {
    super.didUpdateWidget(old);
    if (widget.value != old.value) _value = widget.value;
  }

  double get _range => widget.max - widget.min;

  void _set(double v) {
    if (!widget.enabled || _range <= 0) return;
    var to = v;
    if (widget.step > 0) {
      to = widget.min + ((v - widget.min) / widget.step).round() * widget.step;
    }
    to = to.clamp(widget.min, widget.max);
    if ((to - _value).abs() < 1e-9) return;
    UiTheme.of(
      context,
    ).sounds.play(to > _value ? UiSound.sliderUp : UiSound.sliderDown);
    setState(() => _value = to);
    widget.onChange?.call(to);
  }

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    final share = _range <= 0 ? 0.0 : (_value - widget.min) / _range;
    return ModControl(
      enabled: widget.enabled,
      autofocus: widget.autofocus,
      onSelect: widget.onSelect,
      onStep: (s) =>
          _set(_value + s * (widget.step > 0 ? widget.step : _range / 10)),
      look: (context, lit, _) => ModRow(
        label: widget.label,
        width: widget.width,
        lit: lit,
        enabled: widget.enabled,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            UiSliderBar(
              value: share,
              selected: lit,
              enabled: widget.enabled,
              width: UiSettingsLayout.sliderWidth,
              onSet: (v) => _set(widget.min + v * _range),
            ),
            SizedBox(
              width:
                  (UiSettingsLayout.valueWidth - UiSettingsLayout.sliderWidth) *
                  px,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: UiText(
                  widget.text.isNotEmpty
                      ? widget.text
                      : modText((_value * 100).round() / 100),
                  style: UiStyles.rowLabel.copyWith(glyphScale: 0.85),
                  align: UiAlign.right,
                  maxLines: 1,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
