// The mod's part of the game. Lectern runs its step in each frame.
import 'package:lectern_mod/game.dart';

import 'combat_state.dart';

/// The part of the mod in one game.
final class CombatPart extends Game {
  CombatPart(this._state);
  final CombatState _state;

  @override
  void frame() => _state.steps();

  @override
  void shown() => _state.shows();
}
