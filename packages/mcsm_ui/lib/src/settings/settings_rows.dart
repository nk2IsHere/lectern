// One row of the settings list: its label in a fixed column and its value
// control in a second one, on S2's selection while it has the focus.
import 'package:flutter/widgets.dart';

import '../theme/ui_focus.dart';
import '../theme/ui_skin.dart';
import '../theme/ui_sounds.dart';
import '../theme/ui_text.dart';
import '../theme/ui_theme.dart';
import '../widgets/list_items.dart';
import 'settings_binding.dart';
import 'settings_controls.dart';
import 'settings_data.dart';
import 'settings_screen.dart' show UiSettingsLayout;

/// Changes the value of [s] by [step], as the left and right keys do, with
/// the sounds of [sounds]. A disabled row, a value at its end and a row
/// without a value answer with the locked sound.
void uiStepSetting(UiSetting s, int step, UiSounds sounds) {
  if (!s.enabled) return sounds.play(UiSound.locked);
  switch (s) {
    case UiSettingCheck(switchable: false):
      sounds.play(UiSound.locked);
    case UiSettingCheck():
      sounds.play(UiSound.select);
      s.onChanged(!s.value);
    case UiSettingChoice():
      var to = s.index + step;
      while (to >= 0 && to < s.values.length && !s.valueEnabled(to)) {
        to += step.sign;
      }
      if (step == 0 || to < 0 || to >= s.values.length) {
        return sounds.play(UiSound.locked);
      }
      sounds.play(UiSound.select);
      s.onChanged(to);
    case UiSettingSlider():
      uiSetSlider(s, s.value + step * s.step, sounds);
    case UiSettingCycle():
      sounds.play(UiSound.select);
      s.onStep(step);
    case UiSettingBinding() ||
        UiSettingButton() ||
        UiSettingHeading() ||
        UiSettingInfo():
      sounds.play(UiSound.locked);
  }
}

/// Sets the slider [s] to [v] rounded to its step, with the sounds of
/// [sounds]. A value past an end answers with the locked sound.
void uiSetSlider(UiSetting s, double v, UiSounds sounds) {
  if (s is! UiSettingSlider) return;
  final c = ((v / s.step).round() * s.step).clamp(0.0, 1.0);
  if ((c - s.value).abs() < 1e-9) {
    if (v < 0 || v > 1) sounds.play(UiSound.locked);
    return;
  }
  if (UiSliderPace.due()) {
    sounds.play(c > s.value ? UiSound.sliderUp : UiSound.sliderDown);
  }
  s.onChanged(c);
}

/// Presses the enabled row [s] as a press of the keys does: a check opens
/// its page or toggles, a choice and a cycle step on and a button runs.
void uiPressSetting(UiSetting s) {
  if (!s.enabled) return;
  switch (s) {
    case UiSettingCheck(:final onOpen?):
      onOpen();
    case UiSettingCheck(switchable: false):
      break;
    case UiSettingCheck():
      s.onChanged(!s.value);
    case UiSettingChoice():
      s.onChanged((s.index + 1) % s.values.length);
    case UiSettingCycle():
      s.onStep(1);
    case UiSettingButton():
      s.onPressed();
    case UiSettingSlider() ||
        UiSettingBinding() ||
        UiSettingHeading() ||
        UiSettingInfo():
      break;
  }
}

/// The row of [setting]. The mouse over it or the keys give it the focus,
/// which calls [onSelected]; left and right change its value, a press
/// toggles, steps, opens its dropdown ([onOpen]) or presses its button. A
/// disabled row answers each change with the locked sound. [link] places
/// the dropdown's list under the row's box while [open]. A binding row's
/// left and right move the focused [slot] ([onSlot]), a press or a click on
/// a slot waits for its new input ([onCapture]) and [capturing] is the slot
/// that waits, or -1. An [own] row of an [external] page takes the pointer
/// itself. The pointer over it calls [onSelected] and [onLeave] as it
/// leaves.
class UiSettingRow extends StatelessWidget {
  const UiSettingRow(
    this.setting, {
    super.key,
    required this.onSelected,
    required this.onOpen,
    required this.link,
    this.autofocus = false,
    this.open = false,
    this.external = false,
    this.selected = false,
    this.focusNode,
    this.slot = 0,
    this.capturing = -1,
    this.onSlot,
    this.onCapture,
    this.onReset,
    this.own = false,
    this.onLeave,
  });

  final FocusNode? focusNode;
  final int slot, capturing;
  final ValueChanged<int>? onSlot, onCapture;

  /// Gives a binding row's action its default inputs again.
  final VoidCallback? onReset;

  final UiSetting setting;
  final VoidCallback onSelected;
  final VoidCallback onOpen;
  final LayerLink link;
  final bool autofocus, open;

  /// The game owns the row: it draws [selected] as the game selects it and
  /// takes no input, the game receiving the pointer and the keys.
  final bool external, selected;

  final bool own;
  final VoidCallback? onLeave;

  void _sound(BuildContext context, UiSound s) =>
      UiTheme.of(context).sounds.play(s);

  /// Changes the value by [step], or answers a disabled row or a value at
  /// its end with the locked sound.
  void _adjust(BuildContext context, int step) {
    final s = setting;
    if (s is! UiSettingBinding || !s.enabled) {
      return uiStepSetting(s, step, UiTheme.of(context).sounds);
    }
    final to = slot + step;
    if (to < 0 || to >= s.slots.length) {
      return _sound(context, UiSound.locked);
    }
    _sound(context, UiSound.select);
    onSlot?.call(to);
  }

  void _press() {
    final s = setting;
    if (!s.enabled) return;
    switch (s) {
      case UiSettingChoice() when s.dropdown:
        onOpen();
      case UiSettingBinding():
        onCapture?.call(slot);
      default:
        uiPressSetting(s);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = setting;
    if (s is UiSettingHeading) return _heading(context);
    if (external) {
      final look = _look(context, selected, false);
      if (own) {
        return MouseRegion(
          onEnter: (_) => onSelected(),
          onExit: (_) => onLeave?.call(),
          child: look,
        );
      }
      return s is UiSettingCycle && s.ownClicks
          ? look
          : IgnorePointer(child: look);
    }
    return UiControl(
      autofocus: autofocus,
      focusNode: focusNode,
      onSelected: onSelected,
      onPressed: _press,
      onAdjust: (step) => _adjust(context, step),
      pressSound: !s.enabled
          ? UiSound.locked
          : s is UiSettingButton ||
                s is UiSettingBinding ||
                s is UiSettingCheck && s.onOpen != null
          ? UiSound.press
          : UiSound.select,
      stateBuilder: _look,
    );
  }

  Widget _heading(BuildContext context) {
    final px = UiScale.of(context);
    final width = UiSettingsLayout.listWidthIn(UiScale.widthOf(context));
    return SizedBox(
      width: width * px,
      height: UiSettingsLayout.rowHeight * px,
      child: Padding(
        padding: EdgeInsets.only(left: UiSettingsLayout.labelLeft * px),
        child: Align(
          alignment: Alignment.bottomLeft,
          child: UiText(
            setting.label,
            style: UiStyles.header.copyWith(color: const Color(0xFFFFD866)),
            align: UiAlign.left,
            width: width,
            maxLines: 1,
          ),
        ),
      ),
    );
  }

  Widget _look(BuildContext context, bool selected, bool pressed) {
    final px = UiScale.of(context);
    final s = setting;
    final viewWidth = UiScale.widthOf(context);
    final valueLeft = UiSettingsLayout.valueLeftIn(viewWidth);
    return SizedBox(
      width: UiSettingsLayout.listWidthIn(viewWidth) * px,
      height: UiSettingsLayout.rowHeight * px,
      child: Stack(
        children: [
          if (selected)
            // A disabled row in focus is S2's locked and selected row, dark
            // with the yellow frame.
            Positioned.fill(
              child: UiFocusFrame(
                on: true,
                locked: !s.enabled,
                child: const SizedBox.expand(),
              ),
            ),
          if (s is UiSettingInfo && s.value.isNotEmpty)
            Positioned.fill(child: _infoLine(s, selected, px))
          else ...[
            Positioned(
              left: UiSettingsLayout.labelLeft * px,
              top: 0,
              bottom: 0,
              child: Align(
                alignment: Alignment.centerLeft,
                child: UiText(
                  s.label,
                  style: UiStyles.rowLabel.copyWith(
                    color: !s.enabled
                        ? const Color(0xFF777777)
                        : selected
                        ? const Color(0xFFFFFFFF)
                        : const Color(0xFFCCCCCC),
                  ),
                  align: UiAlign.left,
                  width: UiSettingsLayout.labelWidth,
                  maxLines: 1,
                ),
              ),
            ),
            Positioned(
              left: valueLeft * px,
              top: 0,
              bottom: 0,
              child: Align(
                alignment: Alignment.centerLeft,
                child: UiPressedLook(
                  pressed:
                      pressed &&
                      s is! UiSettingSlider &&
                      s is! UiSettingBinding &&
                      !(s is UiSettingChoice && !s.dropdown),
                  child: _value(context, selected),
                ),
              ),
            ),
          ],
          if (s is UiSettingBinding && s.changed && onReset != null)
            Positioned(
              right:
                  (UiSettingsLayout.listWidthIn(viewWidth) - valueLeft + 12) *
                  px,
              top: 0,
              bottom: 0,
              child: Center(
                child: UiPressable(
                  onTap: () {
                    _sound(context, UiSound.press);
                    onReset!();
                  },
                  child: const UiStoneButton(label: 'Default', width: null),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// An info row's label and value on one line: the value at its own
  /// width at the row's right end and the label in the room left of it.
  Widget _infoLine(UiSettingInfo s, bool selected, double px) => Padding(
    padding: EdgeInsets.symmetric(horizontal: UiSettingsLayout.labelLeft * px),
    child: Row(
      children: [
        Expanded(
          child: ClipRect(
            child: Align(
              alignment: Alignment.centerLeft,
              child: UiText(
                s.label,
                style: UiStyles.rowLabel.copyWith(
                  color: selected
                      ? const Color(0xFFFFFFFF)
                      : const Color(0xFFCCCCCC),
                ),
                align: UiAlign.left,
                maxLines: 1,
              ),
            ),
          ),
        ),
        SizedBox(width: 24 * px),
        UiText(
          s.value,
          style: UiStyles.rowLabel.copyWith(
            glyphScale: 0.85,
            color: const Color(0xFFCCCCCC),
          ),
          align: UiAlign.right,
          maxLines: 1,
        ),
      ],
    ),
  );

  /// The [box] of [s], its status and the chevron of its page.
  Widget _opening(BuildContext context, UiSettingCheck s, Widget box) {
    final px = UiScale.of(context);
    return SizedBox(
      width: UiSettingsLayout.valueWidth * px,
      child: Row(
        children: [
          box,
          SizedBox(width: 20 * px),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: UiText(
                s.status,
                style: UiStyles.rowLabel.copyWith(
                  glyphScale: 0.85,
                  color: const Color(0xFFFFD866),
                ),
                align: UiAlign.left,
                maxLines: 1,
              ),
            ),
          ),
          SizedBox(width: 12 * px),
          if (s.kind.isNotEmpty) ...[
            UiText(
              s.kind,
              style: UiStyles.rowLabel.copyWith(
                glyphScale: 0.75,
                color: const Color(0xFF9A9A9A),
              ),
              align: UiAlign.right,
              maxLines: 1,
            ),
            SizedBox(width: 16 * px),
          ],
          const UiChevron(quarterTurns: 1, size: 30),
        ],
      ),
    );
  }

  Widget _value(BuildContext context, bool selected) {
    final s = setting;
    const w = UiSettingsLayout.valueWidth;
    switch (s) {
      case UiSettingCheck():
        final box = GestureDetector(
          onTap: () => _adjust(context, 1),
          child: UiCheckBox(value: s.value, enabled: s.enabled && s.switchable),
        );
        return s.onOpen == null ? box : _opening(context, s, box);
      case UiSettingChoice() when s.dropdown:
        return CompositedTransformTarget(
          link: link,
          child: GestureDetector(
            onTap: s.enabled ? onOpen : () => _adjust(context, 0),
            child: UiDropdownBox(
              value: s.index >= 0 && s.index < s.values.length
                  ? s.values[s.index]
                  : '',
              open: open,
              enabled: s.enabled,
              width: w,
            ),
          ),
        );
      case UiSettingChoice():
        return UiSegments(
          values: s.values,
          index: s.index,
          enabled: s.enabled,
          width: w,
          onTap: (i) {
            if (!s.enabled) return _sound(context, UiSound.locked);
            if (i == s.index) return;
            _sound(context, UiSound.select);
            s.onChanged(i);
          },
        );
      case UiSettingSlider():
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            UiSliderBar(
              value: s.value,
              selected: selected,
              enabled: s.enabled,
              width: UiSettingsLayout.sliderWidth,
              onSet: (v) => uiSetSlider(s, v, UiTheme.of(context).sounds),
            ),
            // A longer value than the room shrinks to fit it.
            SizedBox(
              width: (w - UiSettingsLayout.sliderWidth) * UiScale.of(context),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: UiText(
                  s.text ?? '${(s.value * 100).round()} %',
                  style: UiStyles.rowLabel.copyWith(glyphScale: 0.85),
                  align: UiAlign.right,
                  maxLines: 1,
                ),
              ),
            ),
          ],
        );
      case UiSettingCycle():
        return UiCycleBox(
          value: s.value,
          enabled: s.enabled,
          width: w,
          onStep: (step) => _adjust(context, step),
        );
      case UiSettingBinding():
        return UiBindingCells(
          s,
          selected: selected,
          slot: slot,
          capturing: capturing,
          width: w,
          onTap: (i) {
            if (!s.enabled) return _sound(context, UiSound.locked);
            _sound(context, UiSound.press);
            onCapture?.call(i);
          },
        );
      case UiSettingHeading():
        return const SizedBox.shrink();
      case UiSettingInfo():
        return UiText(
          s.value,
          style: UiStyles.rowLabel.copyWith(
            glyphScale: 0.85,
            color: const Color(0xFFCCCCCC),
          ),
          align: UiAlign.right,
          width: w,
          maxLines: 1,
        );
      case UiSettingButton() when s.plain:
        return UiText(
          s.action,
          style: UiStyles.rowLabel.copyWith(
            glyphScale: 0.85,
            color: selected ? const Color(0xFFFFFFFF) : const Color(0xFFCCCCCC),
          ),
          align: UiAlign.right,
          width: w,
          maxLines: 1,
          ellipsis: true,
        );
      case UiSettingButton() when s.action.isEmpty:
        return SizedBox(
          width: w * UiScale.of(context),
          child: const Align(
            alignment: Alignment.centerRight,
            child: UiChevron(quarterTurns: 1, size: 30),
          ),
        );
      case UiSettingButton():
        return GestureDetector(
          onTap: s.enabled
              ? () {
                  _sound(context, UiSound.press);
                  s.onPressed();
                }
              : () => _adjust(context, 0),
          child: UiStoneButton(
            label: s.action,
            hover: false,
            enabled: s.enabled,
            width: null,
          ),
        );
    }
  }
}
