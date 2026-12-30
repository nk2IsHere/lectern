// The mod's part of the game. Lectern runs its step in each frame.
import 'package:lectern_mod/game.dart';

import 'bridge.dart';
import 'combat_state.dart';
import 'script_table.dart';

/// The part of the mod in one game.
final class CombatPart extends Game {
  CombatPart(this._state) {
    state = _state;
  }
  final CombatState _state;

  @override
  String get functionTable => combatTable;

  @override
  late final Map<String, ScriptFunction> functions = scriptFunctions(_state);

  @override
  void scriptsStarted() => _state.scriptsStarted();

  @override
  void frame() => _state.steps();

  @override
  void shown() => _state.shows();
}
