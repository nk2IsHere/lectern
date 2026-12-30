// The slider and the button of Lectern's own pages for the screens of mods.
import 'package:flutter/widgets.dart';

import '../settings/settings_controls.dart';
import '../theme/ui_focus.dart';
import '../theme/ui_sounds.dart';
import '../theme/ui_theme.dart';
import 'mod_scope.dart';

/// The slider of the settings alone, without a row around it, from 0 to 1.
/// The left and right keys move it by [step] and Enter calls [onPress]. It
/// shows a new value at once and calls [onChange] with it. The mod's own
/// [value] takes over as it changes.
class ModSettingSlider extends StatefulWidget {
  const ModSettingSlider({
    super.key,
    required this.value,
    required this.step,
    required this.width,
    required this.autofocus,
    this.onChange,
    this.onPress,
  });

  final double value, step, width;
  final bool autofocus;
  final ValueChanged<double>? onChange;
  final VoidCallback? onPress;

  @override
  State<ModSettingSlider> createState() => _ModSettingSliderState();
}

class _ModSettingSliderState extends State<ModSettingSlider> {
  late double _value = widget.value;

  @override
  void didUpdateWidget(ModSettingSlider old) {
    super.didUpdateWidget(old);
    if (widget.value != old.value) _value = widget.value;
  }

  void _set(double v) {
    final step = widget.step;
    final to = ((v / step).round() * step).clamp(0.0, 1.0);
    final sounds = UiTheme.of(context).sounds;
    if ((to - _value).abs() < 1e-9) {
      if ((v < 0 || v > 1) && UiSliderPace.due()) sounds.play(UiSound.locked);
      return;
    }
    if (UiSliderPace.due()) {
      sounds.play(to > _value ? UiSound.sliderUp : UiSound.sliderDown);
    }
    setState(() => _value = to);
    widget.onChange?.call(to);
  }

  @override
  Widget build(BuildContext context) => Actions(
    actions: {
      UiAdjustIntent: CallbackAction<UiAdjustIntent>(
        onInvoke: (i) {
          _set(_value + i.step * widget.step);
          return null;
        },
      ),
      ActivateIntent: CallbackAction<ActivateIntent>(
        onInvoke: (_) {
          if (widget.onPress case final press?) {
            UiTheme.of(context).sounds.play(UiSound.press);
            press();
          }
          return null;
        },
      ),
    },
    child: Focus(
      autofocus: widget.autofocus && ModScope.of(context).keys,
      child: UiSliderBar(
        value: _value,
        selected: true,
        width: widget.width,
        onSet: _set,
      ),
    ),
  );
}

/// The stone button of Lectern's own pages, as wide as a value of the settings
/// unless [width] is given.
class ModStoneButton extends StatelessWidget {
  const ModStoneButton({
    super.key,
    required this.label,
    required this.width,
    required this.autofocus,
    this.onPress,
  });

  final String label;
  final double? width;
  final bool autofocus;
  final VoidCallback? onPress;

  @override
  Widget build(BuildContext context) => ModControl(
    autofocus: autofocus,
    onPress: onPress,
    look: (context, lit, pressed) => UiStoneButton(
      label: label,
      hover: lit,
      pressed: pressed,
      width: width ?? UiMetrics.value,
      height: UiMetrics.button,
    ),
  );
}
