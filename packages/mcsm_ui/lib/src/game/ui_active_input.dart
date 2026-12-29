// The device that the menus show their glyphs for, which follows the device
// the player last touched.
import 'package:flutter/widgets.dart';

import '../settings/settings_data.dart' show UiInput, UiInputKind;

/// The look of a pad's buttons in the menus.
enum UiPadStyle { xbox, playStation, nintendo }

/// The glyphs that the menus show, the keys and the mouse or a pad's
/// buttons in [style].
@immutable
final class UiGlyphs {
  const UiGlyphs({required this.pad, this.style = UiPadStyle.xbox});

  final bool pad;
  final UiPadStyle style;

  @override
  bool operator ==(Object other) =>
      other is UiGlyphs && other.pad == pad && other.style == style;

  @override
  int get hashCode => Object.hash(pad, style);

  @override
  String toString() => pad ? 'pad:${style.name}' : 'keys';
}

/// The device of the player's last input and the pad style of the glyphs.
/// The player sets them from its reads of the pad, the keyboard and the
/// mouse. Widgets read them with [of] under a [UiActiveInputScope].
abstract final class UiActiveInput {
  /// The glyphs shown now.
  static final glyphs = ValueNotifier(const UiGlyphs(pad: false));

  /// The pad style that the player chose, or null to take [padType].
  static UiPadStyle? prompts;

  /// The style of the pad in use, from its name and maker.
  static UiPadStyle padType = UiPadStyle.xbox;

  /// The inputs that the player bound to the game's inputs, which the
  /// prompts in play show. A run without the player's bindings keeps
  /// [UiBoundInputs.none].
  static final bound = ValueNotifier(UiBoundInputs.none);

  /// The same for the fights of a mod that have keys of their own.
  static var fight = UiBoundInputs.none;

  /// The pad was used last.
  static bool get pad => glyphs.value.pad;

  /// The style that a pad's glyphs take now.
  static UiPadStyle get style => prompts ?? padType;

  /// Shows a pad's glyphs while [pad], else the keys. Call again after a
  /// change of [prompts] or [padType].
  static void use({required bool pad}) =>
      glyphs.value = UiGlyphs(pad: pad, style: style);

  /// The glyphs under [context], which rebuilds when they change under a
  /// [UiActiveInputScope].
  static UiGlyphs of(BuildContext context) {
    context.dependOnInheritedWidgetOfExactType<UiActiveInputScope>();
    return glyphs.value;
  }
}

/// The input that the player bound to each of the game's inputs. A key or
/// mouse button of the game shows the input of its action's first slot,
/// else its second, and null when both are empty. A pad button of the game
/// shows the physical button that drives it.
@immutable
final class UiBoundInputs {
  const UiBoundInputs._(this._keys, this._pad, this.revision);

  /// The game's own inputs.
  static const none = UiBoundInputs._({}, null, 0);

  /// [keys] gives each moved input of the game's keyboard and mouse the
  /// player's slots. [pad] gives the physical button of each of the game's
  /// pad buttons by its code.
  factory UiBoundInputs(Map<UiInput, List<UiInput?>> keys, List<int> pad) {
    final shown = <UiInput, UiInput?>{};
    for (final MapEntry(:key, :value) in keys.entries) {
      final s = value.firstWhere((i) => i != null, orElse: () => null);
      if (s != key) shown[key] = s;
    }
    var identity = true;
    for (var i = 0; i < pad.length; i++) {
      if (pad[i] != i) identity = false;
    }
    if (shown.isEmpty && identity) return none;
    return UiBoundInputs._(
      shown,
      identity ? null : List.unmodifiable(pad),
      ++_revisions,
    );
  }

  static var _revisions = 0;

  final Map<UiInput, UiInput?> _keys;
  final List<int>? _pad;

  /// Counts the sets of bindings made, 0 for [none]. Caches of the prompts'
  /// pictures key on it.
  final int revision;

  /// The input that the prompts show for the game's [input].
  UiInput? shown(UiInput input) {
    if (input.kind == UiInputKind.pad) {
      final p = _pad;
      return p == null || input.code >= p.length
          ? input
          : UiInput.pad(p[input.code]);
    }
    return _keys.containsKey(input) ? _keys[input] : input;
  }
}

/// Rebuilds the widgets below that read [UiActiveInput.of] when the
/// glyphs change. The player puts one over the whole app.
class UiActiveInputScope extends InheritedNotifier<ValueNotifier<UiGlyphs>> {
  UiActiveInputScope({super.key, required super.child})
    : super(notifier: UiActiveInput.glyphs);
}

/// The ground of a pad's style in [uiPadStyleFor].
enum UiPadStyleBy {
  /// The USB vendor id of the pad's maker, Sony's or Nintendo's.
  vendor,

  /// A word in the pad's name, such as DualSense or Joy-Con.
  name,

  /// Neither, which gives the Xbox style.
  other,
}

/// The pad style of a pad from its [name] as SDL gives it and the USB
/// [vendor] id of its maker, 0 when unknown. Sony's pads take the
/// PlayStation glyphs, Nintendo's the Nintendo ones and every other pad the
/// Xbox ones.
UiPadStyle uiPadStyleOf(String name, int vendor) =>
    uiPadStyleFor(name, vendor).style;

/// The pad style of [uiPadStyleOf] with the ground it was found on.
({UiPadStyle style, UiPadStyleBy by}) uiPadStyleFor(String name, int vendor) {
  const sony = 0x054c, nintendo = 0x057e;
  if (vendor == sony) {
    return (style: UiPadStyle.playStation, by: UiPadStyleBy.vendor);
  }
  if (vendor == nintendo) {
    return (style: UiPadStyle.nintendo, by: UiPadStyleBy.vendor);
  }
  final n = name.toLowerCase();
  for (final w in const ['playstation', 'dualshock', 'dualsense', 'ps3 ']) {
    if (n.contains(w)) {
      return (style: UiPadStyle.playStation, by: UiPadStyleBy.name);
    }
  }
  if (RegExp(r'\bps[345]\b').hasMatch(n)) {
    return (style: UiPadStyle.playStation, by: UiPadStyleBy.name);
  }
  for (final w in const ['nintendo', 'joy-con', 'switch']) {
    if (n.contains(w)) {
      return (style: UiPadStyle.nintendo, by: UiPadStyleBy.name);
    }
  }
  return (style: UiPadStyle.xbox, by: UiPadStyleBy.other);
}
