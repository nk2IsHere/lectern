// The names of keys, mouse buttons and pad buttons for mods, in their player
// scripts and in their screens.
import 'package:flutter/gestures.dart'
    show kMiddleMouseButton, kPrimaryButton, kSecondaryButton;
import 'package:flutter/services.dart';

import '../settings/settings_data.dart' show UiInput, UiInputKind;

/// The keys without a character of their own.
final _keys = {
  'space': LogicalKeyboardKey.space,
  'enter': LogicalKeyboardKey.enter,
  'escape': LogicalKeyboardKey.escape,
  'tab': LogicalKeyboardKey.tab,
  'backspace': LogicalKeyboardKey.backspace,
  'delete': LogicalKeyboardKey.delete,
  'insert': LogicalKeyboardKey.insert,
  'home': LogicalKeyboardKey.home,
  'end': LogicalKeyboardKey.end,
  'pageup': LogicalKeyboardKey.pageUp,
  'pagedown': LogicalKeyboardKey.pageDown,
  'up': LogicalKeyboardKey.arrowUp,
  'down': LogicalKeyboardKey.arrowDown,
  'left': LogicalKeyboardKey.arrowLeft,
  'right': LogicalKeyboardKey.arrowRight,
  'shift': LogicalKeyboardKey.shiftLeft,
  'right shift': LogicalKeyboardKey.shiftRight,
  'ctrl': LogicalKeyboardKey.controlLeft,
  'right ctrl': LogicalKeyboardKey.controlRight,
  'alt': LogicalKeyboardKey.altLeft,
  'right alt': LogicalKeyboardKey.altRight,
  'f1': LogicalKeyboardKey.f1,
  'f2': LogicalKeyboardKey.f2,
  'f3': LogicalKeyboardKey.f3,
  'f4': LogicalKeyboardKey.f4,
  'f5': LogicalKeyboardKey.f5,
  'f6': LogicalKeyboardKey.f6,
  'f7': LogicalKeyboardKey.f7,
  'f8': LogicalKeyboardKey.f8,
  'f9': LogicalKeyboardKey.f9,
  'f10': LogicalKeyboardKey.f10,
  'f11': LogicalKeyboardKey.f11,
  'f12': LogicalKeyboardKey.f12,
};

const _mouse = {
  'mouse left': kPrimaryButton,
  'mouse right': kSecondaryButton,
  'mouse middle': kMiddleMouseButton,
};

/// The pad's buttons in the order of the codes of [UiInput.pad].
const _pad = [
  'pad a',
  'pad b',
  'pad x',
  'pad y',
  'pad lb',
  'pad rb',
  'pad view',
  'pad menu',
  'pad ls',
  'pad rs',
  'pad up',
  'pad down',
  'pad left',
  'pad right',
  'pad lt',
  'pad rt',
];

final _names = {
  for (final MapEntry(:key, :value) in _keys.entries) value.keyId: key,
};

/// The name of [input], or null for one that has none. A key that types a
/// character has it as its name, in lower case.
String? inputName(UiInput input) => switch (input.kind) {
  UiInputKind.key => _names[input.code] ?? _character(input.code),
  UiInputKind.mouse => switch (input.code) {
    kPrimaryButton => 'mouse left',
    kSecondaryButton => 'mouse right',
    kMiddleMouseButton => 'mouse middle',
    _ => null,
  },
  UiInputKind.pad =>
    input.code >= 0 && input.code < _pad.length ? _pad[input.code] : null,
};

/// Flutter's id of a key that types a character is the character's code.
String? _character(int code) => code > 0x20 && code != 0x7f && code <= 0x10ffff
    ? String.fromCharCode(code)
    : null;

/// The input with the name [name], or null for no such name.
UiInput? inputNamed(String name) {
  final n = name.toLowerCase();
  if (_keys[n] case final k?) return UiInput.key(k.keyId);
  if (_mouse[n] case final b?) return UiInput.mouse(b);
  final pad = _pad.indexOf(n);
  if (pad >= 0) return UiInput.pad(pad);
  final runes = n.runes;
  if (runes.length != 1 || _character(runes.first) == null) return null;
  return UiInput.key(runes.first);
}
