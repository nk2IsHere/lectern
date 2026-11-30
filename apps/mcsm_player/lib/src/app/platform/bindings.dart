// The player's remapping of the keyboard, the mouse and a pad. Each game
// action keeps the input that the seasons' input maps expect [SRC the
// seasons' *.imap], and the player turns the inputs bound to it into that
// input before the game receives them. The game's maps stay as shipped.
import 'dart:typed_data';

import 'package:flutter/gestures.dart'
    show kMiddleMouseButton, kPrimaryButton, kSecondaryButton;
import 'package:flutter/services.dart';
import 'package:mcsm_ui/mcsm_ui.dart'
    show UiBindResult, UiInput, UiInputKind, uiInputLabel;

/// A game action, the input the game expects for it and its text.
final class GameAction {
  const GameAction(this.id, this.label, this.game, this.description);

  final String id, label, description;

  /// The input of the game's maps, a key by its Flutter key id, the
  /// mouse's left or right button or a pad's button by its code.
  final UiInput game;
}

UiInput _k(LogicalKeyboardKey k) => UiInput.key(k.keyId);

/// The actions of the keyboard and mouse, by the keys and buttons the
/// game's maps bind (both seasons' Navigate, Combat, QuickTimeEvent,
/// Struggle, Dialog, UI and ReticleSelection maps). Debug keys are left out.
final keyActions = [
  GameAction(
    'forward',
    'Move Forward',
    _k(LogicalKeyboardKey.keyW),
    'Walks forward in free walk and combat. W in the game\'s prompts.',
  ),
  GameAction(
    'backward',
    'Move Back',
    _k(LogicalKeyboardKey.keyS),
    'Walks back in free walk and combat. S in the game\'s prompts.',
  ),
  GameAction(
    'left',
    'Move Left',
    _k(LogicalKeyboardKey.keyA),
    'Walks left in free walk and combat. A in the game\'s prompts.',
  ),
  GameAction(
    'right',
    'Move Right',
    _k(LogicalKeyboardKey.keyD),
    'Walks right in free walk and combat. D in the game\'s prompts.',
  ),
  GameAction(
    'up',
    'Up',
    _k(LogicalKeyboardKey.arrowUp),
    'Moves up in dialogs, menus and the inventory, and walks forward as W '
        'does.',
  ),
  GameAction(
    'down',
    'Down',
    _k(LogicalKeyboardKey.arrowDown),
    'Moves down in dialogs, menus and the inventory, and walks back as S '
        'does.',
  ),
  GameAction(
    'arrowLeft',
    'Left',
    _k(LogicalKeyboardKey.arrowLeft),
    'Moves left in dialogs and menus, and walks left as A does.',
  ),
  GameAction(
    'arrowRight',
    'Right',
    _k(LogicalKeyboardKey.arrowRight),
    'Moves right in dialogs and menus, and walks right as D does.',
  ),
  GameAction(
    'run',
    'Run',
    _k(LogicalKeyboardKey.shiftLeft),
    'Runs while held in free walk. Shift in the game\'s prompts.',
  ),
  GameAction(
    'confirm',
    'Confirm',
    _k(LogicalKeyboardKey.enter),
    'Confirms a dialog box or a choice and attacks in combat.',
  ),
  GameAction(
    'select',
    'Select',
    const UiInput.mouse(kPrimaryButton),
    'Picks what the cursor is on: a choice, an object or a menu\'s button.',
  ),
  GameAction(
    'cancel',
    'Cancel',
    const UiInput.mouse(kSecondaryButton),
    'Leaves a station and answers the game\'s prompts for going back.',
  ),
  GameAction(
    'actionQ',
    'Q Action',
    _k(LogicalKeyboardKey.keyQ),
    'The Q of quick time events and struggles, and the target at the left '
        'in combat. The game\'s prompts keep showing Q.',
  ),
  GameAction(
    'actionE',
    'E Action',
    _k(LogicalKeyboardKey.keyE),
    'The E of quick time events and death blows, and the target at the '
        'right in combat. The game\'s prompts keep showing E.',
  ),
  GameAction(
    'pause',
    'Pause',
    _k(LogicalKeyboardKey.space),
    'Pauses and resumes the game.',
  ),
  GameAction(
    'menu',
    'Pause Menu',
    _k(LogicalKeyboardKey.escape),
    'Opens the pause menu and goes back a page in it.',
  ),
  GameAction(
    'selectables',
    'Show Selectables',
    _k(LogicalKeyboardKey.keyT),
    'Shows the objects that can be used while held.',
  ),
];

/// The pad's buttons by the codes of [UiInput.pad], as the game's prompts
/// show them, and what the game's maps do with them.
const padActions = [
  GameAction(
    'a',
    'A Button',
    UiInput.pad(0),
    'Confirms, picks the first choice and attacks.',
  ),
  GameAction(
    'b',
    'B Button',
    UiInput.pad(1),
    'Goes back and picks the second choice.',
  ),
  GameAction(
    'x',
    'X Button',
    UiInput.pad(2),
    'Picks the third choice and answers the X of quick time events.',
  ),
  GameAction(
    'y',
    'Y Button',
    UiInput.pad(3),
    'Picks the fourth choice and answers the Y of quick time events.',
  ),
  GameAction(
    'lb',
    'Left Bumper',
    UiInput.pad(4),
    'Cycles the inventory and moves left in combat.',
  ),
  GameAction(
    'rb',
    'Right Bumper',
    UiInput.pad(5),
    'Runs while held in free walk and moves right in combat.',
  ),
  GameAction(
    'lt',
    'Left Trigger',
    UiInput.pad(UiInput.padLeftTrigger),
    'Answers the left trigger of quick time events and crafting.',
  ),
  GameAction(
    'rt',
    'Right Trigger',
    UiInput.pad(UiInput.padRightTrigger),
    'Answers the right trigger of quick time events, crafting and archery.',
  ),
  GameAction('view', 'View Button', UiInput.pad(6), 'Unused outside debug.'),
  GameAction('start', 'Menu Button', UiInput.pad(7), 'Opens the pause menu.'),
  GameAction('ls', 'Left Stick Press', UiInput.pad(8), 'Unused outside debug.'),
  GameAction(
    'rs',
    'Right Stick Press',
    UiInput.pad(9),
    'Calls Reuben in S1\'s wilderness.',
  ),
  GameAction(
    'dUp',
    'D-pad Up',
    UiInput.pad(10),
    'Moves up in dialogs, menus, the inventory and crafting.',
  ),
  GameAction(
    'dDown',
    'D-pad Down',
    UiInput.pad(11),
    'Moves down in dialogs, menus, the inventory and crafting.',
  ),
  GameAction(
    'dLeft',
    'D-pad Left',
    UiInput.pad(12),
    'Moves left in dialogs, menus and crafting.',
  ),
  GameAction(
    'dRight',
    'D-pad Right',
    UiInput.pad(13),
    'Moves right in dialogs, menus and crafting.',
  ),
];

/// The player's keys, which no action takes [player.md "Debug tools"].
final _reserved = {
  for (final k in [
    LogicalKeyboardKey.f1,
    LogicalKeyboardKey.f3,
    LogicalKeyboardKey.f5,
    LogicalKeyboardKey.f6,
    LogicalKeyboardKey.f7,
    LogicalKeyboardKey.f12,
    LogicalKeyboardKey.keyP,
    LogicalKeyboardKey.bracketLeft,
  ])
    k.keyId,
};

/// The inputs bound to each action. An action of the keyboard and mouse
/// has two slots, each of the game's pad buttons the physical button that
/// drives it. The pad's bindings are a permutation of its buttons.
final class InputBindings {
  InputBindings._(this.keys, this.pad) {
    _index();
  }

  /// The game's own inputs. Each action has its default input and Run has
  /// both Shift keys.
  factory InputBindings.defaults() => InputBindings._({
    for (final a in keyActions)
      a.id: [a.game, a.id == 'run' ? _k(LogicalKeyboardKey.shiftRight) : null],
  }, Int8List.fromList([for (var i = 0; i < 16; i++) i]));

  /// The bindings that [json] keeps, the defaults for any action it lacks
  /// or holds badly.
  factory InputBindings.fromJson(Object? json) {
    final b = InputBindings.defaults();
    if (json is! Map) return b;
    if (json['keys'] case final Map keys) {
      for (final a in keyActions) {
        if (keys[a.id] case [final Object? s0, final Object? s1]) {
          b.keys[a.id] = [_input(s0), _input(s1)];
        }
      }
    }
    if (json['pad'] case final Map pad) {
      final used = <int>{};
      final source = Int8List(16);
      for (final a in padActions) {
        final v = _input(pad[a.id]);
        if (v == null || v.kind != UiInputKind.pad || !used.add(v.code)) {
          return InputBindings._(b.keys, b.pad);
        }
        source[a.game.code] = v.code;
      }
      return InputBindings._(b.keys, source);
    }
    return InputBindings._(b.keys, b.pad);
  }

  static UiInput? _input(Object? v) {
    if (v is! String) return null;
    final at = v.indexOf(':');
    if (at < 0) return null;
    final kind = UiInputKind.values.where((k) => k.name == v.substring(0, at));
    final code = int.tryParse(v.substring(at + 1));
    if (kind.isEmpty || code == null) return null;
    return UiInput(kind.first, code);
  }

  Map<String, Object?> toJson() => {
    'keys': {
      for (final MapEntry(:key, :value) in keys.entries)
        key: [for (final i in value) i?.toString()],
    },
    'pad': {
      for (final a in padActions)
        a.id: UiInput.pad(pad[a.game.code]).toString(),
    },
  };

  /// Each action's two inputs by action id.
  final Map<String, List<UiInput?>> keys;

  /// The physical button that drives each of the game's pad buttons, by
  /// its code.
  final Int8List pad;

  /// The game's input for each bound input of the keyboard and mouse.
  final _bound = <UiInput, UiInput>{};

  /// The pad bindings move no button.
  bool padIdentity = true;

  void _index() {
    _bound.clear();
    for (final a in keyActions) {
      for (final i in keys[a.id]!) {
        if (i != null) _bound[i] = a.game;
      }
    }
    padIdentity = true;
    for (var i = 0; i < pad.length; i++) {
      if (pad[i] != i) padIdentity = false;
    }
  }

  /// The input that the game receives for the pressed [input]. A bound
  /// input gives its action's, an action's default input that the player
  /// moved away gives none and an input of no action gives itself.
  UiInput? gameInput(UiInput input) {
    if (_bound[input] case final g?) return g;
    for (final a in keyActions) {
      if (a.game == input) return null;
    }
    // The right Shift is Run's by default too.
    if (input == _k(LogicalKeyboardKey.shiftRight)) return null;
    return input;
  }

  /// Binds [input] to [action]'s [slot], or clears the slot for null. An
  /// input of another slot moves there the slot's old input. Returns the
  /// note for the panel.
  UiBindResult bindKey(String action, int slot, UiInput? input) {
    final slots = keys[action]!;
    final label = keyActions.firstWhere((a) => a.id == action).label;
    if (input == null) {
      final old = slots[slot];
      if (old == null) return const UiBindResult('The slot is empty.');
      slots[slot] = null;
      _index();
      return UiBindResult('${uiInputLabel(old)} no longer does $label.');
    }
    if (input.kind == UiInputKind.pad) {
      return const UiBindResult(
        'A pad\'s buttons are bound in the Controller rows.',
        refused: true,
      );
    }
    if (input.kind == UiInputKind.key && _reserved.contains(input.code)) {
      return UiBindResult(
        '${uiInputLabel(input)} belongs to the player\'s debug tools.',
        refused: true,
      );
    }
    final old = slots[slot];
    if (old == input) {
      return UiBindResult('${uiInputLabel(input)} already does $label.');
    }
    String? moved;
    var note = '${uiInputLabel(input)} now does $label.';
    for (final a in keyActions) {
      final other = keys[a.id]!;
      final at = other.indexOf(input);
      if (at < 0 || (a.id == action && at == slot)) continue;
      other[at] = old;
      moved = a.id == action ? null : a.id;
      if (a.id != action) {
        note =
            '${uiInputLabel(input)} did ${a.label}, which now has '
            '${old == null ? 'no input in that slot' : uiInputLabel(old)}.';
      }
    }
    slots[slot] = input;
    _index();
    return UiBindResult(note, moved: moved);
  }

  /// Binds the physical pad [button] to the game's pad button of [action].
  /// The game's button that [button] drove takes the action's old one.
  UiBindResult bindPad(String action, UiInput? button) {
    final a = padActions.firstWhere((a) => a.id == action);
    if (button == null || button.kind != UiInputKind.pad) {
      return const UiBindResult(
        'Each of the game\'s pad buttons keeps a button: press another to '
        'swap them.',
        refused: true,
      );
    }
    final g = a.game.code;
    final old = pad[g];
    if (old == button.code) {
      return UiBindResult('${uiInputLabel(button)} already is the ${a.label}.');
    }
    final from = pad.indexOf(button.code);
    pad[from] = old;
    pad[g] = button.code;
    _index();
    final other = padActions.firstWhere((p) => p.game.code == from);
    return UiBindResult(
      '${uiInputLabel(button)} was the ${other.label}, which is now '
      '${uiInputLabel(UiInput.pad(old))}.',
      moved: other.id,
    );
  }

  /// The game's pad buttons from the physical [buttons] (bit n for the pad
  /// code n, the triggers as pressed past half way). Returns [buttons]
  /// while no button moved.
  int padButtons(int buttons) {
    if (padIdentity) return buttons;
    var out = 0;
    for (var g = 0; g < 16; g++) {
      if ((buttons >> pad[g]) & 1 != 0) out |= 1 << g;
    }
    return out;
  }
}

/// The Flutter mouse buttons that the game receives, left, right and
/// middle, as [UiInput.mouse] codes.
const gameMouseButtons = [kPrimaryButton, kSecondaryButton, kMiddleMouseButton];
