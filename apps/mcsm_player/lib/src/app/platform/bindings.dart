// The player's remapping of the keyboard, the mouse and a pad. Each game
// action keeps the input that the seasons' input maps expect [SRC the
// seasons' *.imap], and the player turns the inputs bound to it into that
// input before the game receives them. The game's maps stay as shipped.
import 'dart:typed_data';

import 'package:flutter/gestures.dart'
    show kMiddleMouseButton, kPrimaryButton, kSecondaryButton;
import 'package:flutter/services.dart';
import 'package:mcsm_ui/mcsm_ui.dart'
    show UiBindResult, UiBoundInputs, UiInput, UiInputKind, uiInputLabel;

import 'fight_bindings.dart';
import 'mod_actions.dart';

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
    'Walks forward while you explore and in combat. The game\'s prompts '
        'show it as W.',
  ),
  GameAction(
    'backward',
    'Move Back',
    _k(LogicalKeyboardKey.keyS),
    'Walks back while you explore and in combat. The game\'s prompts show '
        'it as S.',
  ),
  GameAction(
    'left',
    'Move Left',
    _k(LogicalKeyboardKey.keyA),
    'Walks left while you explore and in combat. The game\'s prompts show '
        'it as A.',
  ),
  GameAction(
    'right',
    'Move Right',
    _k(LogicalKeyboardKey.keyD),
    'Walks right while you explore and in combat. The game\'s prompts '
        'show it as D.',
  ),
  GameAction(
    'up',
    'Up',
    _k(LogicalKeyboardKey.arrowUp),
    'Moves up in conversations, menus and the inventory. Also walks '
        'forward, as W does.',
  ),
  GameAction(
    'down',
    'Down',
    _k(LogicalKeyboardKey.arrowDown),
    'Moves down in conversations, menus and the inventory. Also walks '
        'back, as S does.',
  ),
  GameAction(
    'arrowLeft',
    'Left',
    _k(LogicalKeyboardKey.arrowLeft),
    'Moves left in conversations and menus. Also walks left, as A does.',
  ),
  GameAction(
    'arrowRight',
    'Right',
    _k(LogicalKeyboardKey.arrowRight),
    'Moves right in conversations and menus. Also walks right, as D does.',
  ),
  GameAction(
    'run',
    'Run',
    _k(LogicalKeyboardKey.shiftLeft),
    'Runs while you hold this key and explore. The game\'s prompts show it '
        'as Shift.',
  ),
  GameAction(
    'confirm',
    'Confirm',
    _k(LogicalKeyboardKey.enter),
    'Confirms a message or a choice and attacks in combat.',
  ),
  GameAction(
    'select',
    'Select',
    const UiInput.mouse(kPrimaryButton),
    'Picks what the cursor points at, such as a choice, an object or a '
        'button.',
  ),
  GameAction(
    'cancel',
    'Cancel',
    const UiInput.mouse(kSecondaryButton),
    'Steps away from a crafting table or a similar station. Also answers '
        'the game\'s prompts to go back.',
  ),
  GameAction(
    'actionQ',
    'Q Action',
    _k(LogicalKeyboardKey.keyQ),
    'Answers the Q prompts of quick time events and struggles. Acts on the '
        'target on the left in combat. The prompts show the key that you set '
        'here.',
  ),
  GameAction(
    'actionE',
    'E Action',
    _k(LogicalKeyboardKey.keyE),
    'Answers the E prompts of quick time events and finishing blows. '
        'Acts on the target on the right in combat. The prompts show the key '
        'that you set here.',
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
    'Shows the objects that you can use for as long as you hold this key.',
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
    'Picks the third choice and answers the X prompts of quick time '
        'events.',
  ),
  GameAction(
    'y',
    'Y Button',
    UiInput.pad(3),
    'Picks the fourth choice and answers the Y prompts of quick time '
        'events.',
  ),
  GameAction(
    'lb',
    'Left Bumper',
    UiInput.pad(4),
    'Goes through the inventory and moves left in combat.',
  ),
  GameAction(
    'rb',
    'Right Bumper',
    UiInput.pad(5),
    'Runs while you hold it and explore. Moves right in combat.',
  ),
  GameAction(
    'lt',
    'Left Trigger',
    UiInput.pad(UiInput.padLeftTrigger),
    'Answers the left trigger prompts of quick time events and crafting.',
  ),
  GameAction(
    'rt',
    'Right Trigger',
    UiInput.pad(UiInput.padRightTrigger),
    'Answers the right trigger prompts of quick time events, crafting and '
        'archery.',
  ),
  GameAction('view', 'View Button', UiInput.pad(6), 'Not used in the game.'),
  GameAction('start', 'Menu Button', UiInput.pad(7), 'Opens the pause menu.'),
  GameAction('ls', 'Left Stick Press', UiInput.pad(8), 'Not used in the game.'),
  GameAction(
    'rs',
    'Right Stick Press',
    UiInput.pad(9),
    // game-name: the game's own content that the action serves
    'Calls Reuben in the wilderness of Season One.',
  ),
  GameAction(
    'dUp',
    'D-pad Up',
    UiInput.pad(10),
    'Moves up in conversations, menus, the inventory and crafting.',
  ),
  GameAction(
    'dDown',
    'D-pad Down',
    UiInput.pad(11),
    'Moves down in conversations, menus, the inventory and crafting.',
  ),
  GameAction(
    'dLeft',
    'D-pad Left',
    UiInput.pad(12),
    'Moves left in conversations, menus and crafting.',
  ),
  GameAction(
    'dRight',
    'D-pad Right',
    UiInput.pad(13),
    'Moves right in conversations, menus and crafting.',
  ),
];

/// The developer tools' actions, which act while the player's developer
/// options are on [player.md "Debug tools"]. [GameAction.game] is the
/// action's default key. The speed keys 1 to 8 are fixed.
final developerActions = [
  GameAction(
    'panel',
    'F1 Panel',
    _k(LogicalKeyboardKey.f1),
    'Opens and closes the debug panel. It has the tracer, the frame graph, '
        'skip and restart, the saves and the game state.',
  ),
  GameAction(
    'free',
    'Free Camera',
    _k(LogicalKeyboardKey.f2),
    'Starts and ends a camera that you fly through the scene. The game goes '
        'on, or stays as it is while you hold it.',
  ),
  GameAction(
    'log',
    'Log',
    _k(LogicalKeyboardKey.f3),
    'Shows and hides the log over the game.',
  ),
  GameAction(
    'look',
    'Look Editor',
    _k(LogicalKeyboardKey.f4),
    'Opens and closes the editor of the Vibrant Visuals look. It changes the '
        'sun, the sky, the air and the colours of a scene while the game runs.',
  ),
  GameAction(
    'debugSave',
    'Debug Save',
    _k(LogicalKeyboardKey.f5),
    'Saves this moment of the game together with your input so far.',
  ),
  GameAction(
    'record',
    'Record Frames',
    _k(LogicalKeyboardKey.f6),
    'Records the frames of the next 2 seconds with their camera, lights '
        'and shadows.',
  ),
  GameAction(
    'review',
    'Review',
    _k(LogicalKeyboardKey.f7),
    'Opens and closes the review of the frames of the last 3 seconds. '
        'You can mark a problem there and save it as an issue.',
  ),
  GameAction(
    'dump',
    'Dump',
    _k(LogicalKeyboardKey.f12),
    'Saves a screenshot, the game state, your input so far and the last '
        'frames for a bug report.',
  ),
  GameAction(
    'hold',
    'Hold the Game',
    _k(LogicalKeyboardKey.keyP),
    'Freezes the game. Press it again to let the game run.',
  ),
  GameAction(
    'step',
    'Step',
    _k(LogicalKeyboardKey.bracketLeft),
    'Moves the frozen game on by one frame.',
  ),
];

/// The code of the game's pad button that opens the pause menu.
const padStart = 7;

GameAction _action(String id) => keyActions.firstWhere(
  (a) => a.id == id,
  orElse: () => developerActions.firstWhere((a) => a.id == id),
);

/// The inputs bound to each action. An action of the keyboard and mouse
/// has two slots, each of the game's pad buttons the physical button that
/// drives it. The pad's bindings are a permutation of its buttons.
final class InputBindings {
  InputBindings._(
    this.keys,
    this.pad,
    this.developer,
    this.mods, [
    FightBindings? fight,
  ]) : fight = fight ?? FightBindings() {
    _index();
  }

  /// The game's own inputs. Each action has its default input and Run has
  /// both Shift keys.
  factory InputBindings.defaults() => InputBindings._(
    {
      for (final a in keyActions)
        a.id: [
          a.game,
          a.id == 'run' ? _k(LogicalKeyboardKey.shiftRight) : null,
        ],
    },
    Int8List.fromList([for (var i = 0; i < 16; i++) i]),
    {
      for (final a in developerActions) a.id: [a.game, null],
    },
    {},
  );

  /// The bindings that [json] keeps, the defaults for any action it lacks
  /// or holds badly.
  factory InputBindings.fromJson(Object? json) {
    final b = InputBindings.defaults();
    if (json is! Map) return b;
    for (final (field, actions, into) in [
      ('keys', keyActions, b.keys),
      ('developer', developerActions, b.developer),
      ('fight', fightActions, b.fight.keys),
    ]) {
      if (json[field] case final Map keys) {
        for (final a in actions) {
          if (keys[a.id] case [final Object? s0, final Object? s1]) {
            into[a.id] = [_input(s0), _input(s1)];
          }
        }
      }
    }
    if (json['mods'] case final Map mods) {
      for (final MapEntry(:key, :value) in mods.entries) {
        if (value case [final Object? s0, final Object? s1, final Object? p]) {
          b.mods['$key'] = [_input(s0), _input(s1), _input(p)];
        }
      }
    }
    if (json['pad'] case final Map pad) {
      final used = <int>{};
      final source = Int8List(16);
      for (final a in padActions) {
        final v = _input(pad[a.id]);
        if (v == null || v.kind != UiInputKind.pad || !used.add(v.code)) {
          return InputBindings._(b.keys, b.pad, b.developer, b.mods, b.fight);
        }
        source[a.game.code] = v.code;
      }
      return InputBindings._(b.keys, source, b.developer, b.mods, b.fight);
    }
    return InputBindings._(b.keys, b.pad, b.developer, b.mods, b.fight);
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
    'developer': {
      for (final MapEntry(:key, :value) in developer.entries)
        key: [for (final i in value) i?.toString()],
    },
    if (mods.isNotEmpty)
      'mods': {
        for (final MapEntry(:key, :value) in mods.entries)
          key: [for (final i in value) i?.toString()],
      },
    if (!fight.isDefault)
      'fight': {
        for (final MapEntry(:key, :value) in fight.keys.entries)
          key: [for (final i in value) i?.toString()],
      },
  };

  /// Each action's two inputs by action id.
  final Map<String, List<UiInput?>> keys;

  /// The physical button that drives each of the game's pad buttons, by
  /// its code.
  final Int8List pad;

  /// Each developer action's two keys by action id.
  final Map<String, List<UiInput?>> developer;

  /// The two keys and the pad button of each mod's action that the player
  /// bound, by [ModAction.name]. It keeps those of a mod that is off.
  final Map<String, List<UiInput?>> mods;

  /// The inputs of a free fight.
  final FightBindings fight;

  /// The developer action of each bound key, by key id.
  final _developerKeys = <int, String>{};

  /// The inputs that the prompts in play show for the game's inputs.
  UiBoundInputs get shown =>
      UiBoundInputs({for (final a in keyActions) a.game: keys[a.id]!}, pad);

  /// The same for the inputs of a free fight.
  UiBoundInputs get shownInFight => UiBoundInputs({
    for (final a in fightActions) a.game: fight.keys[a.id]!,
  }, pad);

  /// The developer action that the key [keyId] is bound to, or null.
  String? developerAction(int keyId) => _developerKeys[keyId];

  /// The game's input for each bound input of the keyboard and mouse.
  final _bound = <UiInput, UiInput>{};

  /// The pad bindings move no button.
  bool padIdentity = true;

  /// The mod's action of each input that one has, and the count of changes
  /// of the actions that it was made for.
  final _modInputs = <UiInput, ModAction>{};
  int _modsAt = -1;

  // alloc-cold: once per change of the bindings or of the mods' actions.
  /// Gives the inputs to the mods' actions. An action of the game or of the
  /// developer tools keeps its input, then an input that the player bound
  /// comes before one that a mod asks for.
  void _indexMods() {
    _modsAt = ModActions.version;
    _modInputs.clear();
    void claim(ModAction a, List<UiInput?> inputs) {
      for (final i in inputs) {
        if (i == null || _bound.containsKey(i)) continue;
        if (i.kind == UiInputKind.key && _developerKeys.containsKey(i.code)) {
          continue;
        }
        _modInputs.putIfAbsent(i, () => a);
      }
    }

    for (final a in ModActions.all) {
      if (mods[a.name] case final own?) claim(a, own);
    }
    for (final a in ModActions.all) {
      if (mods[a.name] == null) claim(a, [a.key, a.button]);
    }
  }

  /// The mod's action that [input] is bound to, or null.
  ModAction? modAction(UiInput input) {
    if (_modsAt != ModActions.version) _indexMods();
    return _modInputs[input];
  }

  // alloc-cold: once per build of the rows.
  /// The two keys and the pad button of [a], null for one that it asks for
  /// and another action has.
  List<UiInput?> modInputs(ModAction a) => [
    for (final i in mods[a.name] ?? [a.key, null, a.button])
      i != null && identical(modAction(i), a) ? i : null,
  ];

  // alloc-cold: once per press in the Controls tab.
  /// Binds [input] to [slot] of [a], its two keys and its pad button as 2,
  /// or clears the slot for null. The action that had a key loses it. The
  /// game does not get a pad button that a mod's action has.
  UiBindResult bindMod(ModAction a, int slot, UiInput? input) {
    final slots = modInputs(a);
    final old = slots[slot];
    if (input == null) {
      if (old == null) return const UiBindResult('This box is already empty.');
      mods[a.name] = slots..[slot] = null;
      _index();
      return UiBindResult('${uiInputLabel(old)} no longer does ${a.label}.');
    }
    if (input.kind != (slot == 2 ? UiInputKind.pad : UiInputKind.key)) {
      return UiBindResult(
        slot == 2
            ? 'This box takes only controller buttons.'
            : 'The actions of mods take only keyboard keys.',
        refused: true,
      );
    }
    if (opensMenu(input)) {
      return UiBindResult(
        '${uiInputLabel(input)} opens the pause menu.',
        refused: true,
      );
    }
    if (old == input) {
      return UiBindResult('${uiInputLabel(input)} already does ${a.label}.');
    }
    String? moved, loser;
    for (final (group, actions) in [
      (keys, keyActions),
      (developer, developerActions),
    ]) {
      for (final b in actions) {
        final at = group[b.id]!.indexOf(input);
        if (at < 0) continue;
        group[b.id]![at] = null;
        moved = b.id;
        loser = b.label;
      }
    }
    if (modAction(input) case final b? when !identical(a, b)) {
      final theirs = modInputs(b);
      mods[b.name] = theirs..[theirs.indexOf(input)] = null;
      moved = b.name;
      loser = b.label;
    }
    final other = slots.indexOf(input);
    if (other >= 0) slots[other] = null;
    mods[a.name] = slots..[slot] = input;
    _index();
    return UiBindResult(
      loser == null
          ? '${uiInputLabel(input)} now does ${a.label}.'
          : '${uiInputLabel(input)} no longer does $loser. It now does '
                '${a.label}.',
      moved: moved,
    );
  }

  /// Gives [a] the inputs again that its mod asks for.
  void resetMod(ModAction a) {
    if (mods.remove(a.name) != null) _index();
  }

  /// Whether the player's key or pad button [input] opens the pause menu,
  /// which no mod can take.
  bool opensMenu(UiInput input) => input.kind == UiInputKind.pad
      ? input.code == pad[padStart]
      : gameInput(input) == _k(LogicalKeyboardKey.escape);

  void _index() {
    _modsAt = -1;
    _developerKeys.clear();
    for (final MapEntry(:key, :value) in developer.entries) {
      for (final i in value) {
        if (i != null) _developerKeys[i.code] = key;
      }
    }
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
  UiInput? gameInput(UiInput input) => fight.running
      ? fight.gameInput(input, _usualInput(input))
      : _usualInput(input);

  UiInput? _usualInput(UiInput input) {
    if (_bound[input] case final g?) return g;
    for (final a in keyActions) {
      if (a.game == input) return null;
    }
    // The right Shift is Run's by default too.
    if (input == _k(LogicalKeyboardKey.shiftRight)) return null;
    return input;
  }

  /// Binds [input] to [action]'s [slot], or clears the slot for null. The
  /// action is a game action or a developer action. An input of another
  /// slot moves there the slot's old input. A developer action that is not
  /// [developerShown] gives its input up and keeps an empty slot. Returns
  /// the note for the panel.
  UiBindResult bindKey(
    String action,
    int slot,
    UiInput? input, {
    bool developerShown = true,
  }) {
    final slots = keys[action] ?? developer[action]!;
    final label = _action(action).label;
    if (input == null) {
      final old = slots[slot];
      if (old == null) return const UiBindResult('This box is already empty.');
      slots[slot] = null;
      _index();
      return UiBindResult('${uiInputLabel(old)} no longer does $label.');
    }
    if (input.kind == UiInputKind.pad) {
      return const UiBindResult(
        'Set controller buttons in the Controller rows.',
        refused: true,
      );
    }
    if (input.kind != UiInputKind.key && developer.containsKey(action)) {
      return const UiBindResult(
        'The developer tools take only keyboard keys.',
        refused: true,
      );
    }
    final old = slots[slot];
    if (old == input) {
      return UiBindResult('${uiInputLabel(input)} already does $label.');
    }
    String? moved;
    var note = '${uiInputLabel(input)} now does $label.';
    for (final (group, actions, shown) in [
      (keys, keyActions, true),
      (developer, developerActions, developerShown),
    ]) {
      for (final a in actions) {
        final other = group[a.id]!;
        final at = other.indexOf(input);
        if (at < 0 || (a.id == action && at == slot)) continue;
        // A mouse button goes to no developer action.
        final swap = shown && (old?.kind == UiInputKind.key || group == keys);
        other[at] = swap ? old : null;
        if (a.id == action) continue;
        moved = shown ? a.id : null;
        note = swap && old != null
            ? '${uiInputLabel(input)} no longer does ${a.label}. '
                  '${a.label} now uses ${uiInputLabel(old)}.'
            : '${uiInputLabel(input)} no longer does ${a.label}.';
      }
    }
    if (modAction(input) case final a?) {
      moved = a.name;
      note = '${uiInputLabel(input)} no longer does ${a.label}. $note';
    }
    slots[slot] = input;
    _index();
    return UiBindResult(note, moved: moved);
  }

  // alloc-cold: once per press in the Controls tab.
  /// Binds [input] to the [slot] of the [action] of a free fight, or clears the
  /// slot for null. The game's keys for the steps and for its menu stay.
  UiBindResult bindFight(String action, int slot, UiInput? input) {
    if (input?.kind == UiInputKind.pad) {
      return const UiBindResult(
        'Set controller buttons in the Controller rows.',
        refused: true,
      );
    }
    String? taken;
    for (final a in keyActions) {
      if (_fightKeeps.contains(a.id) && keys[a.id]!.contains(input)) {
        taken = a.label;
      }
    }
    return fight.bind(action, slot, input, taken: input == null ? null : taken);
  }

  /// The game's actions that a free fight has as well.
  static const _fightKeeps = {
    'forward', 'backward', 'left', 'right', //
    'up', 'down', 'arrowLeft', 'arrowRight', 'menu',
  };

  /// Gives the developer action [action] its default keys again.
  UiBindResult? resetDeveloper(String action) {
    final a = developerActions.firstWhere((a) => a.id == action);
    UiBindResult? last;
    final to = [a.game, null];
    for (var i = 0; i < to.length; i++) {
      if (developer[action]![i] != to[i]) last = bindKey(action, i, to[i]);
    }
    return last;
  }

  /// Binds the physical pad [button] to the game's pad button of [action].
  /// The game's button that [button] drove takes the action's old one.
  UiBindResult bindPad(String action, UiInput? button) {
    final a = padActions.firstWhere((a) => a.id == action);
    if (button == null || button.kind != UiInputKind.pad) {
      return const UiBindResult(
        'A controller button cannot be empty. Press another button to swap '
        'the two.',
        refused: true,
      );
    }
    final g = a.game.code;
    final old = pad[g];
    if (old == button.code) {
      return UiBindResult('${uiInputLabel(button)} is already the ${a.label}.');
    }
    final from = pad.indexOf(button.code);
    pad[from] = old;
    pad[g] = button.code;
    _index();
    final other = padActions.firstWhere((p) => p.game.code == from);
    return UiBindResult(
      '${uiInputLabel(button)} was the ${other.label}. Now '
      '${uiInputLabel(UiInput.pad(old))} is the ${other.label}.',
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
