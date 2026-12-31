// The places from which an enemy with a bow shoots. It goes from one to the next,
// and away from a player who comes near.
import 'dart:math' as math;

import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'foe.dart';
import 'gait.dart' show rootOf, wrapAngle;
import 'target.dart' show FoeView;

/// The way of one enemy that shoots.
final class Shooter {
  Shooter(this._foe);
  final Foe _foe;

  /// Whether it goes to another place, and that place.
  bool moves = false;
  double _x = 0, _z = 0;

  /// The seconds on that way, and those in which it does not go away from the
  /// player again.
  double _goes = 0, _stays = 0;

  /// Whether it stands or may stop for a shot.
  bool get stands => !moves || _goes > 0.9;

  static double _way(double x, double z) => rootOf(x * x + z * z);

  /// Goes on by [dt] seconds while no attack plays.
  void update(double dt, FoeView v) {
    final o = _foe, k = o.values;
    _goes += dt;
    _stays -= dt;
    if (o.turn) {
      moves = false;
      if (o.turnTime > 0.1) o.asks(v);
      return;
    }
    if (moves) {
      final gx = _x - o.x, gz = _z - o.z, d = rootOf(gx * gx + gz * gz);
      if (d < 0.4 || _goes > 2.5 || o.away < k.flee * 0.6 && _goes > 0.7) {
        moves = false;
        o.think = v.dice.between(0.2, 0.8);
      } else {
        final fast = o.away < k.flee + 1.5 ? 1.25 : 1.0;
        o.toward(gx / d, gz / d, k.steps.walk * fast);
        return;
      }
    }
    o.think -= dt;
    final far = o.away > k.to + 1;
    if (o.away < k.flee && _stays <= 0) {
      // It goes away once, and then it stands for some time.
      _stays = 2.5 + 2;
      _choose(v);
      return;
    }
    if (o.think <= 0 && o.away >= k.flee || far) {
      _choose(v);
      return;
    }
    // Small steps to the side while it waits.
    o.pretence.update(dt, v.dice);
    final d = math.max(o.away, 0.1);
    final step = o.side * k.steps.walk * 0.5;
    o.toward(-(v.z - o.z) / d, (v.x - o.x) / d, step);
  }

  /// Chooses the next place, the best of a few around the player.
  void _choose(FoeView v) {
    final e = _foe, k = e.values;
    final from = libm.atan2(e.x - v.x, e.z - v.z);
    var best = double.infinity;
    for (var i = 0; i < 9; i++) {
      final a = from + v.dice.between(-1.2, 1.2);
      final r = v.dice.between(k.from, k.to);
      final off = v.ground.nearest(
        v.x + libm.sin(a) * r,
        e.y,
        v.z + libm.cos(a) * r,
        v.at,
      );
      if (!off.isFinite) continue;
      final px = v.at[0], pz = v.at[2];
      final ux = px - v.x, uz = pz - v.z, far = _way(px - e.x, pz - e.z);
      // A place off the edge, too near to the player or beside another enemy.
      var bad = off + math.max(0.0, k.from - _way(ux, uz)) * 2;
      bad += (far - 3.5).abs() * 0.3;
      if (v.crowd.clear(px, pz, 1.4)) bad += 2;
      // It sees the player from there.
      if (v.built &&
          v.ground.flight(px, e.y + 1.3, pz, v.x, v.y + 1.1, v.z) < 1) {
        bad += 5;
      }
      final bearing = libm.atan2(ux, uz);
      for (var n = 0; n < v.foes.length; n++) {
        final o = v.foes[n];
        if (identical(o, e) || !o.alive) continue;
        // One on its way is where it goes to.
        final g = o.shooter, goes = g != null && g.moves;
        final ox = goes ? g._x : o.x, oz = goes ? g._z : o.z;
        bad += math.max(0.0, 3 - _way(px - ox, pz - oz)) * 1.5;
        if (g == null) continue;
        // Two of them shoot from two sides.
        final apart = wrapAngle(libm.atan2(ox - v.x, oz - v.z) - bearing).abs();
        bad += math.max(0.0, 1.1 - apart) * 2.5;
      }
      if (bad >= best) continue;
      best = bad;
      _x = px;
      _z = pz;
    }
    moves = best.isFinite;
    _goes = 0;
    e.think = v.dice.between(0.6, 1.4);
    if (v.dice.roll() < 0.5) e.side = -e.side;
  }

  void snapWrite(SnapWriter w) => w
    ..boolean(moves)
    ..doubles([_x, _z, _goes, _stays]);

  void snapRead(SnapReader r) {
    moves = r.boolean();
    final d = r.doubles();
    _x = d[0];
    _z = d[1];
    _goes = d[2];
    _stays = d[3];
  }
}
