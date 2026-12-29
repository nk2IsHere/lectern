// The dodge of the player, a quick leap in the direction that is held.
import 'dart:math' as math;

import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'dodge_values.dart';
import 'fight.dart';
import 'foe.dart';
import 'gait.dart' show wrapAngle;
import 'values_fight.dart' show Manner;

/// The dodge of a fight's player.
final class Dodge {
  Dodge(this.fight) : rolls = fight.values.dodge.style == 'roll';
  final Fight fight;
  DodgeValues get values => fight.values.dodge;

  /// Whether a dodge to a side is a roll over the ground.
  bool rolls;

  /// The seconds since the last one began, and those since a press that waits,
  /// or -1.
  double since = 9, _press = -1;

  /// Whether the press that waits is one of [dash].
  bool _dashes = false;

  /// The dodges so far.
  int count = 0;

  /// The clip of the last one, and whether that was a roll.
  int _move = 0;
  bool _rolled = false;
  DodgeMove get _clip => values.moves[_move];

  /// The seconds in which the last one goes its way.
  double get time => _rolled ? values.rollTime : values.time;

  /// The direction of the last one, and the way in which the body stands in it.
  double _dx = 0, _dz = 1, _yaw = 0;

  /// How far the last one went to a side, from 0 to 1, and to the camera or away
  /// from it, from -1 to 1.
  double aside = 0, ahead = 1;

  /// The step of this frame, and the height of the body over the ground.
  double stepX = 0, stepZ = 0, height = 0;

  /// The place where the foot came down, and the seconds since then.
  double landX = 0, landZ = 0, sinceLand = 9;

  /// The enemies whose blow was about to land as it began.
  final _missed = <Foe>[];

  /// Whether the player moves, and whether nothing harms the player.
  bool get moves => since < time;
  bool get isSafe => since < values.safe;

  /// Whether the player lies on the ground in a roll.
  bool get lies => _rolled && (moves || _share > 0.3);

  /// The share of the pose of a roll.
  double get rolling => _rolled ? share : 0;

  /// Set in the first frame after the way.
  bool ends = false;

  /// The share of the pose of the clip in the body, from 0 to 1 and back.
  double _share = 0;
  double get share => _share * _share * (3 - 2 * _share);

  /// The turn of a body that stands along [hips].
  double turned(double hips) => hips + wrapAngle(_yaw - hips) * share;

  /// The button of the dodge alone went down.
  void press() {
    _press = 0;
    _dashes = false;
  }

  /// The button that also sprints went down. It dodges while an enemy or its
  /// arrow is near, and after the step of a swing.
  void dash() {
    if (!_isNear) return;
    _press = 0;
    _dashes = true;
  }

  bool get _isNear {
    final f = fight, all = f.hands.arrows.all;
    for (var i = 0; i < f.foes.length; i++) {
      if (f.foes[i].alive && f.foes[i].away < values.within) return true;
    }
    for (var i = 0; i < all.length; i++) {
      if (all[i].flies && all[i].from != null) return true;
    }
    return false;
  }

  /// Goes on by [dt] seconds.
  void update(double dt) {
    final k = values, f = fight, had = moves;
    since = math.min(9, since + dt);
    sinceLand = math.min(9, sinceLand + dt);
    ends = had && !moves;
    if (_press >= 0) {
      final steps = _dashes && f.attack.steps;
      final can = since >= k.again && !f.feet.inAir && !f.stamina.tired;
      if (can && !steps) {
        _begin();
      } else {
        _press += dt;
        if (_press > (_dashes ? 2 * k.early : k.early)) _press = -1;
      }
    }
    _open();
    stepX = stepZ = 0;
    if (since - dt < time) {
      final way = k.way * (_done(since) - _done(since - dt));
      stepX = _dx * way;
      stepZ = _dz * way;
    }
    _pose(dt);
  }

  /// The share of the way after [t] seconds. It is the fastest at the beginning.
  double _done(double t) {
    final left = 1 - math.min(1, math.max(0, t / time));
    return 1 - left * math.sqrt(left);
  }

  /// Gives the body the clip, which goes on while the body leaves it for the
  /// next step or swing.
  void _pose(double dt) {
    if (_share == 0 && !moves) return;
    final k = values, c = _clip, f = fight;
    final fades = f.attack.plays ? 0.06 : k.fades;
    _share = moves
        ? math.min(1, _share + dt / k.begins)
        : math.max(0, _share - dt / fades);
    final u = since / c.lands;
    if (u >= 1 && (since - dt) / c.lands < 1) _land();
    height = u >= 1 ? 0 : c.hop * 4 * u * (1 - u);
    f.body.cover(_move, c.at(since), share, c.lean);
  }

  void _land() {
    final f = fight;
    sinceLand = 0;
    landX = f.x + _dx * 0.25;
    landZ = f.z + _dz * 0.25;
    f.tells.sound(f.values.jump.land, 0.35);
  }

  // alloc-cold: once per dodge
  void _begin() {
    final f = fight, c = f.controls, k = values;
    _press = -1;
    since = 0;
    count++;
    f.did.add('dodge');
    final still = c.right * c.right + c.forward * c.forward < 0.1;
    final off = still ? math.pi : libm.atan2(-c.right, c.forward);
    final way = f.follow.yaw + off;
    _dx = libm.sin(way);
    _dz = libm.cos(way);
    aside = libm.sin(off).abs();
    ahead = libm.cos(off);
    _move = k.moveFor(off, rolls: rolls);
    _rolled = _clip.rolls;
    _yaw = wrapAngle(way - _clip.goes);
    f
      ..stamina.use(f.values.stamina.dodge)
      ..sprinting = false
      ..attack.cancel()
      ..hands.cancel()
      ..impact.plays(k.sounds);
    _missed.clear();
    for (final o in f.foes) {
      final press = o.values.manner == Manner.press;
      if (!o.alive || o.striking < 0 || !press) continue;
      final left = leftOf(o);
      if (left > 0 && left <= k.late && o.away < o.values.begin + 0.5) {
        _missed.add(o);
      }
    }
  }

  /// The seconds until the blow of [o] lands, or 0 without one. The arm needs
  /// some time from the start of the blow to the body.
  static double leftOf(Foe o) {
    final v = o.values, to = o.landsIn;
    if (to < 0) return 0;
    final half = (v.strikeEnd - v.strike) / 2;
    return to > 0
        ? to + half / v.rate
        : (v.strike + half - o.striking) / v.rate;
  }

  /// Opens the enemies whose blow has gone past the player.
  void _open() {
    for (var i = _missed.length - 1; i >= 0; i--) {
      final o = _missed[i];
      if (o.alive && o.striking >= 0 && leftOf(o) > 0) continue;
      _missed.removeAt(i);
      if (!o.alive) continue;
      // It stumbles on in the way of its blow.
      final to = o.gait.trunk;
      fight.openings.open(o, values.opens, libm.sin(to), libm.cos(to), 0.5);
    }
  }

  void snapWrite(SnapWriter w) => w
    ..doubles([since, _press, _dx, _dz, _yaw, _share])
    ..doubles([height, landX, landZ, sinceLand, aside, ahead])
    ..int_(count)
    ..int_(_move)
    ..boolean(_rolled)
    ..boolean(rolls)
    ..boolean(_dashes)
    ..list(_missed, (o) => w.int_(fight.foes.indexOf(o)));

  /// Reads after the enemies of the fight.
  void snapRead(SnapReader r) {
    final d = r.doubles();
    since = d[0];
    _press = d[1];
    _dx = d[2];
    _dz = d[3];
    _yaw = d[4];
    _share = d[5];
    final l = r.doubles();
    height = l[0];
    landX = l[1];
    landZ = l[2];
    sinceLand = l[3];
    aside = l[4];
    ahead = l[5];
    count = r.int_();
    _move = r.int_();
    _rolled = r.boolean();
    rolls = r.boolean();
    _dashes = r.boolean();
    final at = <int>[];
    r.listInto(at, r.int_);
    _missed
      ..clear()
      ..addAll([
        for (final i in at)
          if (i >= 0) fight.foes[i],
      ]);
  }
}
