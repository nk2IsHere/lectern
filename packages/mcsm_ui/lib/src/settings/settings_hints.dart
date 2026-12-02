// The inputs of a menu page shown beside what they do. The keys or a pad's
// buttons are beside the tab bar's arrows. A line of the page's inputs is at
// the bottom right.
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';

import '../theme/ui_text.dart';
import '../theme/ui_theme.dart';
import '../widgets/list_items.dart';
import 'settings_binding.dart';
import 'settings_controls.dart';
import 'settings_data.dart';

/// A glyph's height in reference pixels.
const _glyph = 38.0;

/// [input] at the hints' size. A key draws as a key cap and a pad's button
/// as S2's legend picture.
class UiHintGlyph extends StatelessWidget {
  const UiHintGlyph(this.input, {super.key});

  final UiInput input;

  @override
  Widget build(BuildContext context) => input.kind == UiInputKind.key
      ? UiKeyCap(uiInputLabel(input), height: _glyph)
      : UiInputGlyph(input, height: _glyph);
}

/// One entry of a hint line with the inputs and what they do.
@immutable
class UiHint {
  const UiHint(this.label, this.inputs);

  final String label;
  final List<UiInput> inputs;
}

UiInput _key(LogicalKeyboardKey k) => UiInput.key(k.keyId);

/// The hints of a settings page for its focused [row]. They give what a
/// press, the left and right keys and the row's second action do, the way
/// back and the tab keys with more than one tab. [pad] gives a pad's buttons
/// in place of the keys.
List<UiHint> uiSettingsHints(
  UiSetting? row, {
  required bool pad,
  required bool tabs,
}) {
  final press = pad ? const UiInput.pad(0) : _key(LogicalKeyboardKey.enter);
  final sides = pad
      ? const [UiInput.pad(12), UiInput.pad(13)]
      : [
          _key(LogicalKeyboardKey.arrowLeft),
          _key(LogicalKeyboardKey.arrowRight),
        ];
  final clear = pad ? const UiInput.pad(3) : _key(LogicalKeyboardKey.delete);
  return [
    if (row != null && row.enabled)
      ...switch (row) {
        UiSettingBinding() => [
          UiHint('Change', [press]),
          UiHint('Clear', [clear]),
        ],
        UiSettingButton(:final actions) => [
          UiHint('Select', [press]),
          if (actions.isNotEmpty) UiHint(actions.first.label, [clear]),
        ],
        UiSettingCheck() => [
          UiHint('Toggle', [press]),
        ],
        UiSettingChoice(dropdown: true) => [
          UiHint('Open', [press]),
        ],
        UiSettingChoice() ||
        UiSettingSlider() ||
        UiSettingCycle() => [UiHint('Change', sides)],
        _ => const <UiHint>[],
      },
    UiHint('Back', [
      pad ? const UiInput.pad(1) : _key(LogicalKeyboardKey.escape),
    ]),
    if (tabs)
      UiHint(
        'Tabs',
        pad
            ? const [UiInput.pad(4), UiInput.pad(5)]
            : [_key(LogicalKeyboardKey.keyQ), _key(LogicalKeyboardKey.keyE)],
      ),
  ];
}

/// The hints of a list page or the episode select. A press selects, the
/// left and right keys move along the [cards] and every page but the [main]
/// one has the way back.
List<UiHint> uiListHints({
  required bool pad,
  bool main = false,
  bool cards = false,
}) => [
  UiHint('Select', [
    pad ? const UiInput.pad(0) : _key(LogicalKeyboardKey.enter),
  ]),
  if (cards)
    UiHint(
      'Episodes',
      pad
          ? const [UiInput.pad(12), UiInput.pad(13)]
          : [
              _key(LogicalKeyboardKey.arrowLeft),
              _key(LogicalKeyboardKey.arrowRight),
            ],
    ),
  if (!main)
    UiHint('Back', [
      pad ? const UiInput.pad(1) : _key(LogicalKeyboardKey.escape),
    ]),
];

/// A line of [hints] at the view's bottom right, inside its right margin.
/// Put it in a [Stack] over the view.
class UiHintLine extends StatelessWidget {
  const UiHintLine(this.hints, {super.key});

  final List<UiHint> hints;

  /// The line's distance from the view's bottom, in reference pixels.
  static const bottom = 40.0;

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    final style = UiStyles.rowLabel.copyWith(
      glyphScale: 0.8,
      color: const Color(0xDDFFFFFF),
    );
    return Positioned(
      right: UiSpace.margin * px,
      bottom: bottom * px,
      child: IgnorePointer(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (i, h) in hints.indexed) ...[
              if (i > 0) SizedBox(width: 36 * px),
              for (final (j, input) in h.inputs.indexed) ...[
                if (j > 0) SizedBox(width: 4 * px),
                UiHintGlyph(input),
              ],
              SizedBox(width: 10 * px),
              UiText(h.label, style: style, maxLines: 1),
            ],
          ],
        ),
      ),
    );
  }
}
