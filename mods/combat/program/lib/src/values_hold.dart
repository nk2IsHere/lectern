// The values of what the player holds beside the sword.
import 'impact.dart' show SoundPick;
import 'values.dart';

/// A pose of an arm by directions that are seen from the look, to the left, up
/// and ahead.
final class ArmValues {
  ArmValues(ValueMap v, List<double> u, List<double> l, List<double> f)
    : upper = v.numbers('upper', u),
      lower = v.numbers('lower', l),
      face = v.numbers('face', f) {
    v.check();
  }

  /// The ways of the upper and of the lower arm, and the way that the thing in
  /// the hand faces.
  final List<double> upper, lower, face;
}

/// The values of the shield.
final class ShieldValues {
  ShieldValues(ValueMap v)
    : mesh = v.text('mesh'),
      raise = v.number('raise', 0.15),
      lower = v.number('lower', 0.12),
      angle = v.angle('angle', 90),
      steps = v.number('steps', 0.45),
      push = v.number('push', 0.9),
      stop = v.number('stop', 0.6),
      back = v.number('back', 0.25),
      down = v.number('down', 2),
      open = v.angle('open', 45),
      grip = v.number('grip', -0.05),
      room = v.number('room', 1.7),
      hold = v.number('hold', 0.04),
      gives = v.number('gives', 0.07),
      sounds = SoundPick.list(v, 'sounds'),
      low = ArmValues(
        v.part('low'),
        const [0.35, -0.93, 0.1],
        const [0.15, -0.55, 0.82],
        const [0.85, 0.05, 0.5],
      ),
      up = ArmValues(
        v.part('up'),
        const [0.3, -0.8, 0.52],
        const [-0.6, 0.05, 0.8],
        const [0.1, 0.05, 1],
      ) {
    v.check();
  }

  /// The mesh, or empty for a player without a shield.
  final String mesh;

  /// The seconds until it is up and until it is down.
  final double raise, lower;

  /// It stops everything from up to this angle to each side of the look.
  final double angle;

  /// The share of the speed with the shield up.
  final double steps;

  /// The way and the time by which it stops an enemy that hits it, and the way
  /// of the player.
  final double push, stop, back;

  /// The turn of the chest to the left that brings the shield beside the head.
  final double open;

  /// The seconds without a shield after a hit on that of a tired player.
  final double down;

  /// The way of the mesh ahead from the hand.
  final double grip;

  /// The least distance to which it pushes an enemy, the seconds for which a hit
  /// on it holds the enemy still and the way by which it gives.
  final double room, hold, gives;

  /// The sounds of a hit on it, all at once.
  final List<SoundPick> sounds;
  final ArmValues low, up;
}

/// The values of the player's bow.
final class BowValues {
  BowValues(ValueMap v)
    : meshes = v.texts('meshes'),
      icon = v.text('icon'),
      low = v.text('low'),
      aim = v.text('aim'),
      rest = v.numbers('rest', const [0.3, -0.6, 0.75]),
      turn = v.angle('turn', -30),
      tilt = v.angle('tilt', 25),
      closer = v.number('closer', 0.1),
      full = v.number('full', 1),
      least = v.number('least', 0.15),
      again = v.number('again', 0.3),
      steps = v.number('steps', 0.4),
      slow = v.number('slow', 14),
      fast = v.number('fast', 38),
      harm = v.number('harm', 1),
      part = v.number('part', 0.25),
      push = v.number('push', 0.8),
      draws = v.text('draws'),
      shoots = v.text('shoots') {
    v.check();
  }

  /// The meshes of the bow at rest and drawn, in the order of the draw. Without
  /// any the player has no bow.
  final List<String> meshes;

  /// Its picture in an inventory.
  final String icon;

  /// The clips in which the player stands with it, at rest and drawn.
  final String low, aim;

  /// The way that the bow points at rest, seen from the look.
  final List<double> rest;

  /// The turn of the chest with the drawn bow beside that of its clip, and the
  /// tilt of the bow, whose upper end goes to the right.
  final double turn, tilt;

  /// The share by which the field of view gets smaller with the whole draw.
  final double closer;

  /// The seconds of a full draw, the least draw that shoots and the seconds
  /// from a shot to the next draw.
  final double full, least, again;

  /// The share of the speed while the player draws.
  final double steps;

  /// The speed of an arrow after the least and after the full draw.
  final double slow, fast;

  /// The harm of a full draw, and the part of it that the least one has.
  final double harm, part;

  /// The way of an enemy that is hit.
  final double push;

  /// The sound events of the draw and of the shot.
  final String draws, shoots;

  /// The power of a draw of [seconds] as Minecraft has it, 0 to 1.
  double powerAt(double seconds) {
    final t = seconds / full;
    return t >= 1 ? 1 : (t * t + 2 * t) / 3;
  }
}

/// The values of the arrows.
final class ArrowValues {
  ArrowValues(ValueMap v)
    : mesh = v.text('mesh'),
      falls = v.number('falls', 9),
      speed = v.number('speed', 25),
      spread = v.angle('spread', 1.2),
      lies = v.number('lies', 5),
      wide = v.number('wide', 0.1),
      clear = v.number('clear', 1.2),
      hits = v.text('hits'),
      lands = v.text('lands') {
    v.check();
  }

  /// The mesh, or empty for the arrows of the game.
  final String mesh;

  /// The fall in units per second in a second.
  final double falls;

  /// The speed of the enemies' arrows and how far to a side they go.
  final double speed, spread;

  /// The seconds for which one stays where it landed.
  final double lies;

  /// The length by which the bodies are wider for an arrow than they look.
  final double wide;

  /// The distance from the camera within which none is in the frame.
  final double clear;

  /// The sound events of a hit and of a landing.
  final String hits, lands;
}
