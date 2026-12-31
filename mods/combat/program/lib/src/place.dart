// The values of the place of a fight, which the story gives to it. They say
// where the fight begins, how far it goes and when it is over.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:prismarine_math/clamp.dart';

import 'gait.dart' show rootOf;
import 'values.dart';

/// The values of the place of a fight.
final class PlaceValues {
  PlaceValues(ValueMap v)
    : start = v.numbers('start', const [0, 0, 0, 0]),
      hasStart = v.has('start'),
      goesOn = v.flag('goes_on'),
      limits = LimitValues(v.part('limits')),
      come = v.points('come'),
      most = v.number('most', 8).round(),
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

  /// Whether a scene in the middle of the fight ends it and lets it begin again
  /// at the place where it left everybody.
  final bool goesOn;

  /// How far the fight goes. Without a corner it goes as far as the walk boxes
  /// of the game.
  final LimitValues limits;

  /// The x and the z of the places from which more enemies come. Without one
  /// they come from anywhere out of the view.
  final List<List<double>> come;

  /// The most enemies that live at the same time while more of them come.
  final int most;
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

/// The end of a fight by the number of the dead, where the game has a clock or
/// a scene for each death.
final class GoalValues {
  GoalValues(ValueMap v)
    : dead = {
        for (final d in const ['easy', 'normal', 'hard'])
          d: v.part('dead').number(d, 0).round(),
      },
      after = v.number('after', 8),
      push = {
        for (final k in v.part('push').keys)
          k: v.part('push').number(k, 0).round(),
      },
      holds = v.text('holds').toLowerCase(),
      runs = v.text('runs'),
      passes = v.number('passes', 0).round() {
    v.check();
  }

  /// The enemies that have to die, by the setting. It is 0 where the game counts
  /// them.
  final Map<String, int> dead;

  /// With friends in need the end comes so many seconds after all of them are free,
  /// in place of the number of the dead.
  final double after;

  /// The enemies who come at once for a last push then, by their kinds.
  final Map<String, int> push;

  /// The chore that is the clock of the game. It waits at its end.
  final String holds;

  /// The dialog that runs as the goal is reached, and how many of its runs pass
  /// unseen before. The game counts by them where each death has one.
  final String runs;
  final int passes;
}

/// The limits of a fight, a shape with corners on the ground.
final class LimitValues {
  LimitValues(ValueMap v)
    : corners = [for (final p in v.points('corners')) (p[0], p[1])],
      soft = v.number('soft', 3),
      margin = v.number('margin', 16) {
    v.check();
  }

  /// The x and the z of the corners, one after the other.
  final List<(double, double)> corners;

  /// The distance to the limits from which on the way out gets harder, thus the
  /// player does not meet a wall there.
  final double soft;

  /// The way past the limits that the blocks of the scene are known for, as the
  /// camera goes there.
  final double margin;

  bool get isEmpty => corners.length < 3;

  /// The mean of the corners.
  late final (double, double) middle = () {
    var x = 0.0, z = 0.0;
    for (final (cx, cz) in corners) {
      x += cx;
      z += cz;
    }
    final n = math.max(1, corners.length);
    return (x / n, z / n);
  }();

  /// 1 or -1, by the way in which the corners go around the place.
  late final double _turn = () {
    var all = 0.0;
    for (var i = 0, j = corners.length - 1; i < corners.length; j = i++) {
      all += corners[j].$1 * corners[i].$2 - corners[i].$1 * corners[j].$2;
    }
    return all < 0 ? -1.0 : 1.0;
  }();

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

  /// The way out from [x], [z] to the nearest side, for [slow].
  double _outX = 0, _outZ = 0;

  /// The distance from [x], [z] to the nearest side.
  double toSide(double x, double z) {
    var least = double.infinity;
    for (var i = 0, j = corners.length - 1; i < corners.length; j = i++) {
      final (ax, az) = corners[i];
      final (bx, bz) = corners[j];
      final ex = bx - ax, ez = bz - az, all = ex * ex + ez * ez;
      final t = all < 1e-9
          ? 0.0
          : clampDouble(((x - ax) * ex + (z - az) * ez) / all, 0, 1);
      final dx = ax + ex * t - x, dz = az + ez * t - z;
      final d = rootOf(dx * dx + dz * dz);
      if (d >= least) continue;
      least = d;
      // On the side itself the way out is across it.
      final long = rootOf(all) * _turn;
      _outX = d < 1e-6 ? -ez / long : dx / d;
      _outZ = d < 1e-6 ? ex / long : dz / d;
    }
    return least;
  }

  /// Makes the speed in [v], an x and a z, slower toward a side that is near to
  /// the place [x], [z].
  void slow(double x, double z, Float64List v) {
    if (isEmpty || soft <= 0) return;
    final d = toSide(x, z);
    if (d >= soft) return;
    final out = v[0] * _outX + v[1] * _outZ;
    if (out <= 0) return;
    final less = out * (1 - d / soft);
    v
      ..[0] -= _outX * less
      ..[1] -= _outZ * less;
  }

  // alloc-cold: once per fighter and fight
  /// The place within the limits for one who begins at [x], [z]. Null for a
  /// place that is far from them.
  (double, double)? near(double x, double z) {
    if (isEmpty || holds(x, z)) return (x, z);
    final d = toSide(x, z);
    return d > 4 ? null : (x + _outX * d, z + _outZ * d);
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
