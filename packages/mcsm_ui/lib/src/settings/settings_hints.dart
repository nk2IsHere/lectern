// The inputs of a menu page shown beside what they do. The keys or a pad's
// buttons are beside the tab bar's arrows. A line of the page's inputs is at
// the bottom right.
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';

import '../game/ui_active_input.dart';
import '../theme/ui_text.dart';
import '../theme/ui_theme.dart';
import '../widgets/list_items.dart';
import 'settings_binding.dart';
import 'settings_controls.dart';
import 'settings_data.dart';

/// A glyph's height in reference pixels.
const _glyph = 38.0;

/// [input] at the hints' size, or the input that the player bound in its
/// place in play ([UiActiveInput.bound]). A key draws as a key cap and a
/// pad's button as S2's legend picture.
class UiHintGlyph extends StatelessWidget {
  const UiHintGlyph(this.input, {super.key});

  final UiInput input;

  /// The glyph's height in reference pixels.
  static const height = _glyph;

  @override
  Widget build(BuildContext context) {
    final shown = UiActiveInput.bound.value.shown(input);
    return shown != null && shown.kind == UiInputKind.key
        ? UiKeyCap(uiInputLabel(shown), height: _glyph)
        : UiInputGlyph(shown, height: _glyph);
  }
}

/// The part of a page's input that a hint gives. It is the press of the
/// focused control, the way back, the step of a value or an input of the
/// page's own.
enum UiHintRole { press, back, sides, own }

/// One entry of a hint line with what it does and its inputs on the keys
/// and on a pad. A hint without inputs on the device in use does not show.
@immutable
class UiHint {
  const UiHint(
    this.label, {
    required this.keys,
    required this.pad,
    this.role = UiHintRole.own,
  });

  final String label;
  final List<UiInput> keys, pad;
  final UiHintRole role;
}

/// The inputs that act on a page whose input the game takes, the game's
/// inputs that its input maps bind to each [UiHintRole].
@immutable
final class UiActingInputs {
  const UiActingInputs({
    this.press = const [],
    this.back = const [],
    this.sides = const [],
  });

  final List<UiInput> press, back, sides;

  List<UiInput>? _of(UiHintRole role) => switch (role) {
    UiHintRole.press => press,
    UiHintRole.back => back,
    UiHintRole.sides => sides,
    UiHintRole.own => null,
  };

  /// [hints] with only the inputs that act. A press or a way back whose own
  /// inputs do not act on a device shows the first acting input of that
  /// device in their place, such as the click of S1's menus, which bind no
  /// key to the press. A hint without acting inputs on a device does not
  /// show there. A hint of the page's own role keeps its inputs.
  List<UiHint> filter(List<UiHint> hints) => [
    for (final h in hints)
      if (_of(h.role) case final acting?)
        UiHint(
          h.label,
          keys: _kept(h, h.keys, acting, pad: false),
          pad: _kept(h, h.pad, acting, pad: true),
          role: h.role,
        )
      else
        h,
  ];

  static List<UiInput> _kept(
    UiHint h,
    List<UiInput> own,
    List<UiInput> acting, {
    required bool pad,
  }) {
    final kept = [
      for (final i in own)
        if (_acts(i, acting)) i,
    ];
    if (kept.isNotEmpty || h.role == UiHintRole.sides) return kept;
    final other = acting.where((i) => (i.kind == UiInputKind.pad) == pad);
    return other.isEmpty ? const [] : [other.first];
  }

  /// Whether [input] is among [acting]. The d-pad's sides act with either
  /// side.
  static bool _acts(UiInput input, List<UiInput> acting) =>
      input == const UiInput.pad(UiInput.padDpadSides)
      ? acting.contains(const UiInput.pad(12)) ||
            acting.contains(const UiInput.pad(13))
      : acting.contains(input);
}

UiInput _key(LogicalKeyboardKey k) => UiInput.key(k.keyId);

final _enter = _key(LogicalKeyboardKey.enter);
final _escape = _key(LogicalKeyboardKey.escape);
final _sides = [
  _key(LogicalKeyboardKey.arrowLeft),
  _key(LogicalKeyboardKey.arrowRight),
];
const _a = UiInput.pad(0), _b = UiInput.pad(1);
const _x = UiInput.pad(2), _y = UiInput.pad(3);
const _padSides = [UiInput.pad(UiInput.padDpadSides)];
const _press = UiHintRole.press, _back = UiHintRole.back;

/// The hints of a settings page for its focused [row]. They give what a
/// press, the left and right keys and the row's second action do, the way
/// back and the tab keys with more than one tab.
List<UiHint> uiSettingsHints(UiSetting? row, {required bool tabs}) {
  final clear = _key(LogicalKeyboardKey.delete);
  return [
    if (row != null && row.enabled)
      ...switch (row) {
        UiSettingBinding() => [
          UiHint('Change', keys: [_enter], pad: const [_a], role: _press),
          UiHint('Clear', keys: [clear], pad: const [_y]),
        ],
        UiSettingButton(:final actions) => [
          UiHint('Select', keys: [_enter], pad: const [_a], role: _press),
          if (actions.isNotEmpty)
            UiHint(
              actions.first.label,
              keys: [for (final k in uiRowActionKeys(actions, 0)) _key(k)],
              pad: const [_y],
            ),
        ],
        UiSettingCheck(onOpen: _?, :final value, :final switchable) => [
          UiHint('Open', keys: [_enter], pad: const [_a], role: _press),
          if (switchable)
            UiHint(
              value ? 'Turn Off' : 'Turn On',
              keys: _sides,
              pad: _padSides,
              role: UiHintRole.sides,
            ),
        ],
        UiSettingCheck() => [
          UiHint('Toggle', keys: [_enter], pad: const [_a], role: _press),
        ],
        UiSettingChoice(dropdown: true) => [
          UiHint('Open', keys: [_enter], pad: const [_a], role: _press),
        ],
        UiSettingChoice() || UiSettingSlider() || UiSettingCycle() => [
          UiHint(
            'Change',
            keys: _sides,
            pad: _padSides,
            role: UiHintRole.sides,
          ),
        ],
        _ => const <UiHint>[],
      },
    UiHint('Back', keys: [_escape], pad: const [_b], role: _back),
    if (tabs)
      UiHint(
        'Tabs',
        keys: [_key(LogicalKeyboardKey.keyQ), _key(LogicalKeyboardKey.keyE)],
        pad: const [UiInput.pad(4), UiInput.pad(5)],
      ),
  ];
}

/// The hints of a list page or the episode select. A press selects unless
/// the selected card has no action ([select] false), the left and right
/// keys move along the [cards], a pad's top button opens the selected
/// card's [more] options and every page but the [main] one has the way
/// back.
List<UiHint> uiListHints({
  bool main = false,
  bool cards = false,
  bool select = true,
  String? more,
}) => [
  if (select) UiHint('Select', keys: [_enter], pad: const [_a], role: _press),
  if (cards) UiHint('Episodes', keys: _sides, pad: _padSides),
  if (more != null) UiHint(more, keys: const [], pad: const [_y]),
  if (!main) UiHint('Back', keys: [_escape], pad: const [_b], role: _back),
];

/// The hints of a popup: Select for its focused button and [back] for the
/// button that Escape presses, when it has one.
List<UiHint> uiPopupHints({String? back}) => [
  UiHint('Select', keys: [_enter], pad: const [_a], role: _press),
  if (back != null) UiHint(back, keys: [_escape], pad: const [_b], role: _back),
];

/// The hint of an input of a page's own, F on the keys and the pad's Y,
/// which press a row's first second action elsewhere.
UiHint uiOwnHint(String label) =>
    UiHint(label, keys: [_key(LogicalKeyboardKey.keyF)], pad: const [_y]);

/// The hint of a mod's screen with [label] for the [input] of that name:
/// `press`, `back`, `sides` and `upDown` for the direction keys, or `zoom`
/// for the keys that zoom a map. Returns null for another name.
UiHint? uiModHint(String label, String input) => switch (input) {
  'press' => UiHint(label, keys: [_enter], pad: const [_a], role: _press),
  'back' => UiHint(label, keys: [_escape], pad: const [_b], role: _back),
  'sides' => UiHint(label, keys: _sides, pad: _padSides),
  'upDown' => UiHint(
    label,
    keys: [
      _key(LogicalKeyboardKey.arrowUp),
      _key(LogicalKeyboardKey.arrowDown),
    ],
    pad: const [UiInput.pad(10), UiInput.pad(11)],
  ),
  'zoom' => UiHint(
    label,
    keys: [_key(LogicalKeyboardKey.keyQ), _key(LogicalKeyboardKey.keyE)],
    pad: const [UiInput.pad(4), UiInput.pad(5)],
  ),
  _ => null,
};

/// The pad's buttons of a row's second actions in their order, the top
/// button and the left one.
const uiRowActionButtons = [_y, _x];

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
    return Positioned(
      right: UiSpace.margin * px,
      bottom: bottom * px,
      child: IgnorePointer(child: UiHintRow(hints)),
    );
  }
}

/// The [hints] side by side, each with the glyphs of the device in use
/// before its label.
class UiHintRow extends StatelessWidget {
  const UiHintRow(this.hints, {super.key, this.style});

  final List<UiHint> hints;

  /// The style of the labels, [labelStyle] when null.
  final UiTextStyle? style;

  static final labelStyle = UiStyles.rowLabel.copyWith(
    glyphScale: 0.8,
    color: const Color(0xDDFFFFFF),
  );

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    final pad = UiActiveInput.of(context).pad;
    final shown = [
      for (final h in hints)
        if ((pad ? h.pad : h.keys).isNotEmpty) (h.label, pad ? h.pad : h.keys),
    ];
    final style = this.style ?? labelStyle;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, (label, inputs)) in shown.indexed) ...[
          if (i > 0) SizedBox(width: 36 * px),
          for (final (j, input) in inputs.indexed) ...[
            if (j > 0) SizedBox(width: 4 * px),
            UiHintGlyph(input),
          ],
          SizedBox(width: 10 * px),
          UiText(label, style: style, maxLines: 1),
        ],
      ],
    );
  }
}
