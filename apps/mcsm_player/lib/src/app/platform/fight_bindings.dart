// The player's keys for a free fight, the fights of the mod Free Combat. They
// count only while one runs, so that a key can do another thing there than in
// the rest of the game. The mod reads the game's own inputs.
import 'package:flutter/gestures.dart' show kPrimaryButton, kSecondaryButton;
import 'package:flutter/services.dart';
import 'package:mcsm_ui/mcsm_ui.dart' show UiBindResult, UiInput, uiInputLabel;

import 'bindings.dart' show GameAction;

/// The id of the mod with the fights and the name of its screen, which is open
/// while one runs.
const fightMod = 'combat', fightScreen = 'fight';

UiInput _k(LogicalKeyboardKey k) => UiInput.key(k.keyId);

/// The actions of a free fight beside the steps, which have the keys of the
/// game.
final fightActions = [
  const GameAction(
    'attack',
    'Attack',
    UiInput.mouse(kPrimaryButton),
    'Swings the sword. A swing does its whole harm once the bar under the aim '
        'is full. With blocks in the hand it takes the sword first.',
  ),
  const GameAction(
    'guard',
    'Use What You Hold',
    UiInput.mouse(kSecondaryButton),
    'With the sword it raises the shield while you hold it, and a press just '
        'before a blow parries it. With the bow it draws, and letting go '
        'shoots. With blocks it puts one, in a jump under your feet, and held '
        'it goes on.',
  ),
  GameAction(
    'jump',
    'Jump',
    _k(LogicalKeyboardKey.space),
    'Jumps. A whole swing on the way down is a critical hit.',
  ),
  GameAction(
    'sprint',
    'Dodge and Sprint',
    _k(LogicalKeyboardKey.shiftLeft),
    'A press leaps in the direction that you hold while an enemy is near, and '
        'backward without one. Held, it runs forward. Both use stamina.',
  ),
  GameAction(
    'dodge',
    'Dodge Only',
    // The game's code of it. The first key is another one, see [FightBindings].
    _k(LogicalKeyboardKey.keyC),
    'Leaps like the key above and never runs.',
  ),
  GameAction(
    'sword',
    'Take the Sword',
    _k(LogicalKeyboardKey.digit1),
    'Takes the sword and the shield. The wheel of the mouse goes through all '
        'that you have.',
  ),
  GameAction(
    'bow',
    'Take the Bow',
    _k(LogicalKeyboardKey.digit2),
    'Takes the bow in a fight in which you have one.',
  ),
  GameAction(
    'blocks',
    'Take the Blocks',
    _k(LogicalKeyboardKey.digit3),
    'Takes the blocks to build with. An outline shows where the next one goes.',
  ),
];

/// What a button of a controller does in a free fight, by the ids of the game's
/// pad actions.
const fightPad = {
  'a': 'It jumps in a free fight.',
  'b': 'It dodges in a free fight, and held it runs.',
  'lb': 'It takes the thing before the one that you hold in a free fight.',
  'rb': 'It takes the next thing in a free fight.',
  'lt': 'It uses what you hold in a free fight: shield, bow or blocks.',
  'rt': 'It attacks or draws the bow in a free fight.',
  'ls': 'It runs in a free fight.',
};

/// The two inputs of each action of a free fight.
final class FightBindings {
  FightBindings()
    : keys = {
        for (final a in fightActions)
          a.id: [
            a.id == 'dodge' ? _k(LogicalKeyboardKey.altLeft) : a.game,
            a.id == 'sprint' ? _k(LogicalKeyboardKey.shiftRight) : null,
          ],
      };

  final Map<String, List<UiInput?>> keys;

  /// Whether a free fight runs.
  bool running = false;

  /// Whether the actions have their first inputs.
  bool get isDefault {
    final own = FightBindings().keys;
    return keys.entries.every((e) {
      final [a, b] = own[e.key]!;
      return e.value[0] == a && e.value[1] == b;
    });
  }

  /// The input that the game gets for [input] in a fight. [usual] is the one
  /// outside of it, which gives none where another action of the fight has it.
  UiInput? gameInput(UiInput input, UiInput? usual) {
    for (final a in fightActions) {
      if (keys[a.id]!.contains(input)) return a.game;
    }
    for (final a in fightActions) {
      if (a.game == usual) return null;
    }
    return usual;
  }

  // alloc-cold: once per press in the Controls tab.
  /// Binds [input] to the [slot] of [action], or clears the slot for null. An
  /// action that had it takes the old one. [taken] names the game's action that
  /// needs the input in a fight too, such as a step.
  UiBindResult bind(String action, int slot, UiInput? input, {String? taken}) {
    final slots = keys[action]!, old = slots[slot];
    final label = fightActions.firstWhere((a) => a.id == action).label;
    if (input == null) {
      if (old == null) return const UiBindResult('This box is already empty.');
      slots[slot] = null;
      return UiBindResult('${uiInputLabel(old)} no longer does $label.');
    }
    if (taken != null) {
      return UiBindResult(
        '${uiInputLabel(input)} does $taken in a fight too.',
        refused: true,
      );
    }
    if (old == input) {
      return UiBindResult('${uiInputLabel(input)} already does $label.');
    }
    String? moved;
    var note = '${uiInputLabel(input)} now does $label in a free fight.';
    for (final a in fightActions) {
      final at = keys[a.id]!.indexOf(input);
      if (at < 0) continue;
      keys[a.id]![at] = old;
      if (a.id == action) continue;
      moved = a.id;
      note = old == null
          ? '${uiInputLabel(input)} no longer does ${a.label}.'
          : '${uiInputLabel(input)} no longer does ${a.label}. ${a.label} now '
                'uses ${uiInputLabel(old)}.';
    }
    slots[slot] = input;
    return UiBindResult(note, moved: moved);
  }
}
