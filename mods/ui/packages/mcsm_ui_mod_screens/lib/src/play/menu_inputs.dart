// The inputs that act on the menus inside an episode, from the codes that
// the game's active input maps bind to the press, the way back and the step
// of a value (Menu_Pause.lua's inputs binding). The hint line of the pause
// and settings menus shows only these.
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:mcsm_ui/mcsm_ui.dart';

/// The input of the game's input code [code]. The codes are a key's Windows
/// virtual-key code, the mouse's left and right buttons and a pad's buttons,
/// as formats/telltale/engine-api/input.md gives them. Null for any other
/// code.
UiInput? gameInputOfCode(int code) {
  // Letters are their upper-case ASCII codes as virtual keys and their
  // lower-case ones as Flutter's key ids. Digits are ASCII in both.
  if (code >= 0x41 && code <= 0x5a) return UiInput.key(code + 0x20);
  if (code >= 0x30 && code <= 0x39) return UiInput.key(code);
  if (code >= 0x70 && code <= 0x7b) {
    return UiInput.key(LogicalKeyboardKey.f1.keyId + code - 0x70);
  }
  final key = switch (code) {
    0x08 => LogicalKeyboardKey.backspace,
    0x09 => LogicalKeyboardKey.tab,
    0x0d => LogicalKeyboardKey.enter,
    0x10 => LogicalKeyboardKey.shiftLeft,
    0x1b => LogicalKeyboardKey.escape,
    0x20 => LogicalKeyboardKey.space,
    0x25 => LogicalKeyboardKey.arrowLeft,
    0x26 => LogicalKeyboardKey.arrowUp,
    0x27 => LogicalKeyboardKey.arrowRight,
    0x28 => LogicalKeyboardKey.arrowDown,
    _ => null,
  };
  if (key != null) return UiInput.key(key.keyId);
  return switch (code) {
    0x330 => const UiInput.mouse(1),
    0x331 => const UiInput.mouse(2),
    // The codes of A, B, X, Y, the bumpers, Back and Start.
    >= 0x200 && <= 0x207 => UiInput.pad(code - 0x200),
    0x208 => const UiInput.pad(UiInput.padLeftTrigger),
    0x209 => const UiInput.pad(UiInput.padRightTrigger),
    0x20a => const UiInput.pad(8),
    0x20b => const UiInput.pad(9),
    // The codes of the d-pad's up, down, right and left.
    0x20c => const UiInput.pad(10),
    0x20d => const UiInput.pad(11),
    0x20e => const UiInput.pad(13),
    0x20f => const UiInput.pad(12),
    _ => null,
  };
}

/// The inputs of the codes [text], decimal codes joined by commas.
List<UiInput> gameInputsOf(String text) => [
  for (final part in text.split(','))
    if (int.tryParse(part.trim()) case final code?) ?gameInputOfCode(code),
];

/// The inputs that act on the screen `menu` of [c], or null while the game
/// gives none, as in a session whose menu module ran before the binding
/// existed.
UiActingInputs? menuActingInputs(UiScreenContext c) {
  final values = c.screen.items['inputs']?.values;
  final press = values?['press'];
  if (press is! String) return null;
  List<UiInput> of(String key) => switch (values![key]) {
    final String t => gameInputsOf(t),
    _ => const [],
  };
  return UiActingInputs(
    press: gameInputsOf(press),
    back: of('back'),
    sides: of('sides'),
  );
}
