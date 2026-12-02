// The inputs that the game's prompt meshes stand for and the look that each
// takes for the input the player bound in its place, in the pad style in
// use. The game picks a pad's or the keyboard's prompt mesh by the button of
// a QTE's action [LOCAL S2 QuickTimeEvent_UI.lua overrideButtonMeshes, a, b,
// x and y as the face buttons down, right, left and up, lt and rt as the
// triggers, the keyboard's arrows or Q and E, the mouse's buttons for the
// triggers].
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:mcsm_ui/mcsm_ui.dart';

import 'prompt_shapes.dart';

const _q = 'ui_quicktimeEvent_';

/// The face buttons' prompt meshes by the pad codes of A, B, X and Y.
const promptFaceMeshes = [
  '${_q}promptFacebuttonDown',
  '${_q}promptFacebuttonRight',
  '${_q}promptFacebuttonLeft',
  '${_q}promptFacebuttonUp',
];

const _triggerMeshes = ['${_q}promptTriggerLeft', '${_q}promptTriggerRight'];

/// The key prompt that a key's look starts from, and the wide one of a
/// label longer than two letters.
const promptKeyMesh = '${_q}promptKeyboardQ';
const promptWideKeyMesh = '${_q}promptKeyboardShift';
const _mouseMeshes = ['${_q}promptMouseLeft', '${_q}promptMouseRight'];

/// The surfaces of the drawn shapes, the game's grey stone of the trigger
/// letters, the game's dark stone of the key letters, and the UI mod's own
/// stones in the PlayStation symbols' colours and Nintendo's light grey.
const promptTriggerStone = '${_q}PromptTriggerInner';
const promptKeyStone = '${_q}PromptKeyboardInner';
const promptLightStone = 'prompt_stone_light';
const promptPlayStationStones = [
  'prompt_stone_ps_cross',
  'prompt_stone_ps_circle',
  'prompt_stone_ps_square',
  'prompt_stone_ps_triangle',
];

/// The game's input of each prompt mesh, by its stem in lower case.
final promptMeshInputs = <String, UiInput>{
  for (var i = 0; i < 4; i++) promptFaceMeshes[i].toLowerCase(): UiInput.pad(i),
  _triggerMeshes[0].toLowerCase(): const UiInput.pad(UiInput.padLeftTrigger),
  _triggerMeshes[1].toLowerCase(): const UiInput.pad(UiInput.padRightTrigger),
  '${_q}promptkeyboardq'.toLowerCase(): _key(LogicalKeyboardKey.keyQ),
  '${_q}promptkeyboarde'.toLowerCase(): _key(LogicalKeyboardKey.keyE),
  '${_q}promptkeyboardshift'.toLowerCase(): _key(LogicalKeyboardKey.shiftLeft),
  _mouseMeshes[0].toLowerCase(): const UiInput.mouse(1),
  _mouseMeshes[1].toLowerCase(): const UiInput.mouse(2),
};

UiInput _key(LogicalKeyboardKey k) => UiInput.key(k.keyId);

/// The look of a prompt, the mesh [base] with its own letter, or with the
/// cells of [rows] extruded in its letter's place, on the surface [stone]
/// when it is not the letter's own.
@immutable
final class PromptLook {
  const PromptLook(this.base, {this.rows, this.stone});

  final String base;
  final List<String>? rows;
  final String? stone;

  /// The key of the look in the caches.
  String get id => '$base|${rows?.join('/')}|$stone';

  @override
  bool operator ==(Object other) => other is PromptLook && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// The look of the prompt mesh [stem] (in lower case) for the inputs
/// [bound] in the pad [style], null where the game's own mesh is right.
PromptLook? promptLookOf(String stem, UiPadStyle style, UiBoundInputs bound) {
  final game = promptMeshInputs[stem];
  if (game == null) return null;
  final shown = bound.shown(game);
  if (shown == null) return null;
  if (game.kind == UiInputKind.pad) {
    if (shown == game && style == UiPadStyle.xbox) return null;
    return promptPadLook(shown.code, style);
  }
  if (shown == game) return null;
  return promptKeyLook(shown);
}

/// The look of the pad's button [code] in [style], a face button's or a
/// trigger's own prompt or else a face button's body with the button's shape.
PromptLook promptPadLook(int code, UiPadStyle style) {
  if (code < 4) {
    return switch (style) {
      UiPadStyle.xbox => PromptLook(promptFaceMeshes[code]),
      UiPadStyle.playStation => PromptLook(
        promptFaceMeshes[code],
        rows: promptPlayStation[code],
        stone: promptPlayStationStones[code],
      ),
      // Nintendo's letters go by the place of their button, B at the
      // bottom, A at the right, Y at the left and X at the top. Each is S2's own
      // letter of that name.
      UiPadStyle.nintendo => PromptLook(
        promptFaceMeshes[const [1, 0, 3, 2][code]],
        stone: promptLightStone,
      ),
    };
  }
  if (code == UiInput.padLeftTrigger || code == UiInput.padRightTrigger) {
    final mesh = _triggerMeshes[code - UiInput.padLeftTrigger];
    if (style == UiPadStyle.xbox) return PromptLook(mesh);
    return PromptLook(
      mesh,
      rows: promptPadRows(code, style),
      stone: promptTriggerStone,
    );
  }
  return PromptLook(
    promptFaceMeshes[0],
    rows: promptPadRows(code, style),
    stone: promptLightStone,
  );
}

/// The shape of the pad's button [code] in [style], a PlayStation symbol,
/// a letter or a short label, a middle button's symbol or a d-pad arrow.
List<String> promptPadRows(int code, UiPadStyle style) {
  final i = style.index;
  if (code < 4 && style == UiPadStyle.playStation) {
    return promptPlayStation[code];
  }
  final text = switch (code) {
    < 4 => const [
      ['A', 'B', 'X', 'Y'],
      [],
      ['B', 'A', 'Y', 'X'],
    ][i][code],
    4 => const ['LB', 'L1', 'L'][i],
    5 => const ['RB', 'R1', 'R'][i],
    8 => const ['LS', 'L3', 'LS'][i],
    9 => const ['RS', 'R3', 'RS'][i],
    UiInput.padLeftTrigger => const ['LT', 'L2', 'ZL'][i],
    UiInput.padRightTrigger => const ['RT', 'R2', 'ZR'][i],
    _ => null,
  };
  if (text != null) return promptLabel(text)!;
  return switch (code) {
    6 => promptMiddle[const ['view', 'share', 'minus'][i]]!,
    7 => promptMiddle[const ['menu', 'menu', 'plus'][i]]!,
    >= 10 && <= 13 => promptTurned(
      promptArrowUp,
      const [0, 2, 3, 1][code - 10],
    ),
    _ => promptLabel('?')!,
  };
}

/// The look of the key or mouse button [input] on a key prompt.
PromptLook promptKeyLook(UiInput input) {
  if (input.kind == UiInputKind.mouse && input.code <= 2) {
    return PromptLook(_mouseMeshes[input.code - 1]);
  }
  final rows = promptKeyRows(input);
  return PromptLook(
    rows != null && rows[0].length > 11 ? promptWideKeyMesh : promptKeyMesh,
    rows: rows,
    stone: promptKeyStone,
  );
}

/// The cells of the label of [input] on a key, an arrow for an arrow key
/// or else its name in [promptFont], shortened where a key has a long one.
List<String>? promptKeyRows(UiInput input) {
  if (input.kind == UiInputKind.mouse) {
    return promptLabel('M${input.code.bitLength}');
  }
  final k = LogicalKeyboardKey.findKeyByKeyId(input.code);
  if (k == null) return promptLabel('?');
  final arrow = const [
    LogicalKeyboardKey.arrowUp,
    LogicalKeyboardKey.arrowRight,
    LogicalKeyboardKey.arrowDown,
    LogicalKeyboardKey.arrowLeft,
  ].indexOf(k);
  if (arrow >= 0) return promptTurned(promptArrowUp, arrow);
  final text = switch (k) {
    LogicalKeyboardKey.space => 'SPACE',
    LogicalKeyboardKey.escape => 'ESC',
    LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter => 'ENTER',
    LogicalKeyboardKey.tab => 'TAB',
    LogicalKeyboardKey.backspace => 'BACK',
    LogicalKeyboardKey.capsLock => 'CAPS',
    LogicalKeyboardKey.shiftLeft || LogicalKeyboardKey.shiftRight => 'SHIFT',
    LogicalKeyboardKey.controlLeft || LogicalKeyboardKey.controlRight => 'CTRL',
    LogicalKeyboardKey.altLeft || LogicalKeyboardKey.altRight => 'ALT',
    LogicalKeyboardKey.metaLeft || LogicalKeyboardKey.metaRight => 'CMD',
    LogicalKeyboardKey.delete => 'DEL',
    LogicalKeyboardKey.insert => 'INS',
    LogicalKeyboardKey.home => 'HOME',
    LogicalKeyboardKey.end => 'END',
    LogicalKeyboardKey.pageUp => 'PGUP',
    LogicalKeyboardKey.pageDown => 'PGDN',
    _ => k.keyLabel.trim().toUpperCase(),
  };
  return promptLabel(text) ?? promptLabel('?');
}
