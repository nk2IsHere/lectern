// The game's names for the properties of its fights. Its seasons name them
// differently, thus a file of values has them.
import 'package:lectern_mod/game.dart' show Property;

import 'values.dart';

/// The properties of the game that a fight reads and writes. One is null
/// where the game has no such property.
final class GameNames {
  GameNames(ValueMap v)
    : on = _of(v, 'on', 'Combat Character - Enabled'),
      kind = _of(v, 'kind', 'Combat Character - Enabled Function'),
      lost = _of(v, 'lost', 'Combat Character - Death Dialog'),
      weapons = _of(v, 'weapons', 'Combat Character - Weapon Agents'),
      moves = _of(v, 'moves', 'Combat Character - Movement Enabled'),
      speed = _of(v, 'speed', 'Combat Character - Speed Multiplier'),
      most = _of(v, 'stamina_most', 'Combat Player - Stamina Max'),
      stamina = _of(v, 'stamina', 'Combat Player - Current Stamina'),
      tired = _of(v, 'tired', 'Combat Player - Is Exhausted'),
      icon = v.text('icon', 'ui_combat_weaponIcon') {
    v.check();
  }

  static Property? _of(ValueMap v, String key, String otherwise) {
    final name = v.text(key, otherwise);
    return name.isEmpty ? null : Property(name);
  }

  /// Whether an enemy fights, and the function that starts its kind.
  final Property? on, kind;

  /// The dialog that the game runs as the player loses the fight.
  final Property? lost;

  /// The agents of the player's weapons, or the one of the only weapon.
  final Property? weapons;

  /// Whether the player may move, and the game's factor of the speed.
  final Property? moves, speed;

  /// The most stamina, the stamina that is left and whether it is used up.
  final Property? most, stamina, tired;

  /// The agent with the picture of the weapon. Its texture has this name too.
  final String icon;
}
