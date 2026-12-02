// The device that the menus show their glyphs for, which follows the device
// the player last touched.
import 'package:flutter/widgets.dart';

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

/// Rebuilds the widgets below that read [UiActiveInput.of] when the
/// glyphs change. The player puts one over the whole app.
class UiActiveInputScope extends InheritedNotifier<ValueNotifier<UiGlyphs>> {
  UiActiveInputScope({super.key, required super.child})
    : super(notifier: UiActiveInput.glyphs);
}

/// The pad style of a pad from its [name] as SDL gives it and the USB
/// [vendor] id of its maker, 0 when unknown. Sony's pads take the
/// PlayStation glyphs, Nintendo's the Nintendo ones and every other pad the
/// Xbox ones.
UiPadStyle uiPadStyleOf(String name, int vendor) {
  const sony = 0x054c, nintendo = 0x057e;
  if (vendor == sony) return UiPadStyle.playStation;
  if (vendor == nintendo) return UiPadStyle.nintendo;
  final n = name.toLowerCase();
  for (final w in const ['playstation', 'dualshock', 'dualsense', 'ps3 ']) {
    if (n.contains(w)) return UiPadStyle.playStation;
  }
  if (RegExp(r'\bps[345]\b').hasMatch(n)) return UiPadStyle.playStation;
  for (final w in const ['nintendo', 'joy-con', 'switch']) {
    if (n.contains(w)) return UiPadStyle.nintendo;
  }
  return UiPadStyle.xbox;
}
