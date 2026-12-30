import 'dart:math' as math;

import 'package:lectern_mod/game.dart' show Agent;
import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:mcsm_game/mcsm_game.dart';

/// What the enemies of a fight do in each frame.
final class EnemyWatch {
  final _off = <Agent, double>{};

  /// The longest time in seconds for which one within 8 m looked more than 45
  /// degrees past the player.
  double longestOff = 0;

  /// The longest time for which one stood before the player without a turn of
  /// any of those there, and for which one within 5 m stood without a movement.
  double longestIgnored = 0, longestStill = 0;

  /// The most who had a turn at once, and the most of those outside the frame.
  int turns = 0, hidden = 0;
  double _ignored = 0;
  final _still = <Agent, double>{};
  final _hands = <Agent, (double, double)>{};

  void see(Fight f, double dt) {
    final d = f.enemies.director;
    var given = 0, outside = 0, before = 0, served = false;
    for (final o in f.foes) {
      if (!o.alive) continue;
      // The shots of an archer are beside the turns of the crowd.
      if (o.turn && !o.values.alone) given++;
      if (o.turn && !o.values.alone && !d.sees(o)) outside++;
      if (d.isBefore(o)) {
        if (o.turn) served = true;
        if (o.stagger <= 0 && !o.push.on) before++;
      }
      // A body that goes, turns, strikes or pretends something is no still one.
      final (x, z) = _hands[o.agent] ?? (o.x, o.z);
      final went = math.sqrt((o.x - x) * (o.x - x) + (o.z - z) * (o.z - z));
      _hands[o.agent] = (o.x, o.z);
      final still =
          o.away < 5 &&
          went / dt < 0.12 &&
          o.striking < 0 &&
          o.stagger <= 0 &&
          (o.pretence.act == Act.none || o.pretence.act == Act.groan);
      final t = _still[o.agent] = still ? (_still[o.agent] ?? 0) + dt : 0;
      longestStill = math.max(longestStill, t);
    }
    turns = math.max(turns, given);
    hidden = math.max(hidden, outside);
    // Nobody strikes at a player who lies there.
    final waits = before > 0 && !served && !f.thrown.isSafe;
    _ignored = waits ? _ignored + dt : 0;
    longestIgnored = math.max(longestIgnored, _ignored);
    for (final o in f.foes) {
      if (!o.alive) continue;
      // The one whom it fights.
      final v = f.enemies.viewOf(o);
      final to = math.atan2(v.x - o.x, v.z - o.z);
      final off = wrapAngle(to - o.faces).abs() > math.pi / 4;
      // The blow itself keeps its way, so that a step aside is enough.
      final k = o.values;
      final blow = o.striking >= k.follow && o.striking <= k.strikeEnd;
      final t = off && o.away < 8 && !o.push.on && !blow
          ? (_off[o.agent] ?? 0) + dt
          : 0.0;
      _off[o.agent] = t;
      longestOff = math.max(longestOff, t);
    }
  }
}

/// The most layers of clips on one agent of [g].
Map<String, int> layersOf(GameSession g) {
  final all = <String, int>{};
  for (final l in g.runtime.engine.clipLayers) {
    if (l is JointTurn) all[l.agent] = (all[l.agent] ?? 0) + 1;
  }
  return all;
}
