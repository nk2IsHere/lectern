// The panel beside the settings list with the focused row's label, example,
// description and second actions.
import 'dart:math' as math;

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';

import '../game/ui_active_input.dart';
import '../theme/ui_focus.dart';
import '../theme/ui_scroll.dart';
import '../theme/ui_text.dart';
import '../theme/ui_theme.dart';
import 'settings_bars.dart';
import 'settings_controls.dart' show UiKeyCap, UiStoneButton;
import 'settings_data.dart';
import 'settings_hints.dart' show UiHintGlyph, uiRowActionButtons;
import 'settings_screen.dart' show UiSettingsLayout;

/// The panel beside the list for the focused [setting]: its label, its
/// example, its description and the reason a disabled row takes no
/// change. A new setting's content fades in. The panel fades out for a
/// setting that has nothing to show but its label. The list keeps its
/// place.
class UiSettingPanel extends StatelessWidget {
  const UiSettingPanel(
    this.setting, {
    super.key,
    this.capturing = false,
    this.note,
    this.peek,
  });

  final UiSetting? setting;

  /// The index of the value that the open dropdown of a choice focuses.
  /// The example shows that value in place of the set one.
  final int? peek;

  /// The setting waits for its new input.
  final bool capturing;

  /// The answer to the setting's last new input.
  final UiBindResult? note;

  String? _peekDisabled(UiSetting s) => switch (s) {
    UiSettingChoice(:final valueDisabled?) when peek != null => valueDisabled(
      peek!,
    ),
    _ => null,
  };

  static String? _warning(UiSetting s) =>
      s is UiSettingCheck ? s.warning : null;

  String _title(UiSetting s) => switch (s) {
    UiSettingChoice(valueExample: _?, :final values, :final index) =>
      values[peek ?? index],
    _ => s.label,
  };

  WidgetBuilder? _example(UiSetting s) {
    if (s case UiSettingChoice(:final valueExample?, :final index)) {
      final i = peek ?? index;
      return (context) =>
          KeyedSubtree(key: ValueKey(i), child: valueExample(context, i));
    }
    return s.example;
  }

  /// Whether [s] has more to show than its label.
  bool _shows(UiSetting s) =>
      _example(s) != null ||
      s.description.isNotEmpty ||
      s.disabled != null ||
      _peekDisabled(s) != null ||
      s is UiSettingBinding ||
      (s is UiSettingButton && s.actions.isNotEmpty);

  /// The input of the row's second action [i] on the device in use, as
  /// the legend draws it: key caps, or the pad's button.
  static Widget _actionHint(
    BuildContext context,
    List<UiRowAction> actions,
    int i,
  ) {
    if (UiActiveInput.of(context).pad) {
      return UiHintGlyph(uiRowActionButtons[i]);
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final k in uiRowActionKeys(actions, i))
          if (k == LogicalKeyboardKey.shift) ...[
            const UiKeyCap('Shift', height: UiHintGlyph.height),
            SizedBox(width: 6 * UiScale.of(context)),
          ] else
            UiHintGlyph(UiInput.key(k.keyId)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = setting;
    return AnimatedOpacity(
      opacity: s != null && _shows(s) ? 1 : 0,
      duration: UiMotion.of(const Duration(milliseconds: 220)),
      curve: Curves.easeOut,
      child: _box(context, s),
    );
  }

  Widget _box(BuildContext context, UiSetting? s) {
    final px = UiScale.of(context);
    const pad = 36.0;
    final w = UiSettingsLayout.panelWidthIn(UiScale.widthOf(context));
    return UiPanelBox(
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 140),
        child: s == null
            ? const SizedBox.expand()
            : Padding(
                key: ValueKey(s.id),
                padding: EdgeInsets.all(pad * px),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    UiText(
                      _title(s),
                      style: const UiTextStyle(
                        font: 'GameplayDisplayMedium',
                        shadowHeight: 4,
                        shadowColor: Color(0xFF000000),
                      ),
                      align: UiAlign.left,
                      width: w - 2 * pad,
                      maxLines: 2,
                    ),
                    SizedBox(height: 20 * px),
                    if (_example(s) case final e?) ...[
                      SizedBox(
                        width: (w - 2 * pad) * px,
                        height: math.min(380, (w - 2 * pad) * 9 / 16) * px,
                        child: UiInsetBox(child: Builder(builder: e)),
                      ),
                      SizedBox(height: 24 * px),
                    ],
                    if (s.description.isNotEmpty)
                      Flexible(
                        child: _PanelText(s.description, width: w - 2 * pad),
                      ),
                    if (s is UiSettingBinding) ...[
                      SizedBox(height: 16 * px),
                      UiText(
                        capturing
                            ? s.pad
                                  ? 'Press the new button on your '
                                        'controller. Press Escape to cancel.'
                                  : s.keysOnly
                                  ? 'Press the new key. Press Escape to '
                                        'cancel.'
                                  : 'Press the new key or mouse button. '
                                        'Press Escape to cancel.'
                            : note?.note ??
                                  (s.pad
                                      ? 'Press A or click the box, then '
                                            'press the new button.'
                                      : s.keysOnly
                                      ? 'Press Enter or click a box, then '
                                            'press the new key. Delete clears '
                                            'a box.'
                                      : 'Press Enter or click a box, then '
                                            'press the new key or mouse '
                                            'button. Delete clears a box.'),
                        style: _description.copyWith(
                          color: capturing || note != null
                              ? const Color(0xFFFFD866)
                              : const Color(0xFFAAAAAA),
                        ),
                        align: UiAlign.left,
                        width: w - 2 * pad,
                      ),
                    ],
                    if (s case UiSettingButton(
                      :final actions,
                    ) when actions.isNotEmpty) ...[
                      SizedBox(height: 24 * px),
                      // One line while the panel is wide enough, which
                      // leaves the description its room.
                      Wrap(
                        spacing: 24 * px,
                        runSpacing: 12 * px,
                        children: [
                          for (final (i, a) in actions.take(2).indexed)
                            _ActionButton(
                              a,
                              hint: _actionHint(context, actions, i),
                            ),
                        ],
                      ),
                    ],
                    if (s.disabled ?? _peekDisabled(s) ?? _warning(s)
                        case final why?) ...[
                      SizedBox(height: 16 * px),
                      UiText(
                        why,
                        style: _description.copyWith(
                          color: const Color(0xFFFFD866),
                        ),
                        align: UiAlign.left,
                        width: w - 2 * pad,
                      ),
                    ],
                  ],
                ),
              ),
      ),
    );
  }

  static const _description = UiTextStyle(
    font: 'GameplayBodySmall',
    color: Color(0xFFDDDDDD),
    shadowHeight: 2,
    shadowColor: Color(0xFF000000),
  );
}

/// A description that scrolls with the wheel where it is longer
/// than the panel, such as a licence.
class _PanelText extends StatefulWidget {
  const _PanelText(this.text, {required this.width});

  final String text;
  final double width;

  @override
  State<_PanelText> createState() => _PanelTextState();
}

class _PanelTextState extends State<_PanelText> {
  late final _scroll = UiScrollController(
    step: () => 3 * 30 * UiScale.of(context),
  );

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    return Stack(
      children: [
        SingleChildScrollView(
          controller: _scroll,
          child: UiText(
            widget.text,
            style: UiSettingPanel._description,
            align: UiAlign.left,
            width: widget.width - 24,
          ),
        ),
        Positioned(
          right: 0,
          top: 0,
          bottom: 0,
          width: UiSettingsLayout.scrollbarWidth * px,
          child: UiScrollbar(_scroll),
        ),
      ],
    );
  }
}

/// A row's second action as a stone button, which a click presses, with
/// the key or the pad's button that presses it beside it, or under it
/// where the panel is narrow. It takes no focus. The row keeps it.
class _ActionButton extends StatelessWidget {
  const _ActionButton(this.action, {required this.hint});

  final UiRowAction action;
  final Widget hint;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 16 * UiScale.of(context),
    runSpacing: 8 * UiScale.of(context),
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      UiControl(
        hoverFocus: false,
        onPressed: action.onPressed,
        stateBuilder: (context, _, pressed) => UiStoneButton(
          label: action.label,
          hover: UiHover.of(context),
          pressed: pressed,
          width: null,
        ),
      ),
      hint,
    ],
  );
}
