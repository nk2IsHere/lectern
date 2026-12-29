// The values of the place of a fight, which the story gives to it. They say
// where the fight begins, how far it goes and when it is over.
import 'dart:math' as math;

import 'values.dart';

/// The values of the place of a fight.
final class PlaceValues {
  PlaceValues(ValueMap v)
    : start = v.numbers('start', const [0, 0, 0, 0]),
      hasStart = v.has('start'),
      limits = LimitValues(v.part('limits')),
      stage = StageValues(v.part('stage')),
      goal = GoalValues(v.part('goal')),
      lost = v.text('lost'),
      node = v.text('node'),
      at = {
        for (final k in v.part('at').keys)
          k.toLowerCase(): v.part('at').numbers(k, const [0, 0]),
      },
      hides = [for (final n in v.texts('hides')) n.toLowerCase()];

  /// The place of the player as the fight begins and the way of the look in
  /// degrees, where the game gives none.
  final List<double> start;
  final bool hasStart;

  /// How far the fight goes. Without a corner it goes as far as the walk boxes
  /// of the game.
  final LimitValues limits;
  final StageValues stage;
  final GoalValues goal;

  /// The dialog that runs as the player loses the fight, where the game's own
  /// values have none.
  final String lost;

  /// The dialog that begins the fight, for a place that gets a checkpoint of its
  /// own as the way to the fight begins.
  final String node;

  /// The x and the z at which the enemies of the lower-case names begin, where
  /// the scene before the fight brings them there.
  final Map<String, List<double>> at;

  /// The beginnings of the names of agents that the scene does not show during
  /// the fight.
  final List<String> hides;
}

/// The chore that the game plays for the place of a fight, such as the one that
/// carries the player along a line. The fight takes the light and the choice of
/// the camera from it and nothing for the player and the camera.
final class StageValues {
  StageValues(ValueMap v) : chore = v.text('chore'), at = v.number('at', 0) {
    v.check();
  }
  final String chore;

  /// The time of the chore that shows.
  final double at;
}

/// The end of a fight that the game ends by a clock.
final class GoalValues {
  GoalValues(ValueMap v)
    : dead = v.number('dead', 0).round(),
      holds = v.text('holds').toLowerCase(),
      then = v.text('then') {
    v.check();
  }

  /// The enemies that have to die, or 0 where the game counts them.
  final int dead;

  /// The chore that is the clock of the game. It waits at its end.
  final String holds;

  /// The dialog with which the story goes on.
  final String then;
}

/// The limits of a fight, a shape with corners on the ground.
final class LimitValues {
  LimitValues(ValueMap v)
    : corners = [for (final p in v.points('corners')) (p[0], p[1])],
      margin = v.number('margin', 16) {
    v.check();
  }

  /// The x and the z of the corners, one after the other.
  final List<(double, double)> corners;

  /// The way past the limits that the blocks of the scene are known for, as the
  /// camera goes there.
  final double margin;

  bool get isEmpty => corners.length < 3;

  /// Whether the place [x], [z] is within the limits.
  bool holds(double x, double z) {
    var inside = false;
    for (var i = 0, j = corners.length - 1; i < corners.length; j = i++) {
      final (ax, az) = corners[i];
      final (bx, bz) = corners[j];
      if ((az > z) == (bz > z)) continue;
      if (x < (bx - ax) * (z - az) / (bz - az) + ax) inside = !inside;
    }
    return inside;
  }

  // alloc-cold: once per fight
  /// The box of the limits around the height [y] with the margin.
  List<double> box(double y) {
    var x0 = double.infinity, z0 = double.infinity;
    var x1 = -double.infinity, z1 = -double.infinity;
    for (final (x, z) in corners) {
      x0 = math.min(x0, x);
      z0 = math.min(z0, z);
      x1 = math.max(x1, x);
      z1 = math.max(z1, z);
    }
    final m = margin;
    return [x0 - m, y - m, z0 - m, x1 + m, y + m, z1 + m];
  }
}
