// The leap of an enemy at the player. It runs to a free place in the view and
// crouches there for a moment. Then it flies in a high bow to where the player
// was, and one that missed stands dazed there.
import 'dart:math' as math;

import 'package:prismarine_math/clamp.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'body.dart' show Stance;
import 'feet.dart';
import 'foe.dart';
import 'gait.dart';
import 'target.dart' show FoeView;
import 'values.dart';

/// The values of a leap.
final class LeapValues {
  LeapValues(ValueMap v)
    : height = v.number('height', 0),
      from = v.number('from', 3.5),
      to = v.number('to', 4.5),
      crouch = v.number('crouch', 0.45),
      lane = v.number('lane', 1),
      waits = v.number('waits', 4),
      ahead = v.number('ahead', 0.5),
      dazed = v.number('dazed', 0.6),
      back = v.number('back', 1.3),
      clip = v.text('clip') {
    v.check();
  }

  /// The height of its bow, or 0 for an enemy without a leap.
  final double height;

  /// The distances to the player between which it begins.
  final double from, to;

  /// The seconds for which it crouches, and its clip then.
  final double crouch;
  final String clip;

  /// The room to each side of its way that the others leave free, and the
  /// seconds after which it gives up without a free way.
  final double lane, waits;

  /// The share of the player's way during the leap by which it aims ahead. A
  /// quick step aside still gets out of it.
  final double ahead;

  /// The seconds for which it is dazed after a miss, and the way by which it
  /// comes back from a hit.
  final double dazed, back;

  bool get isEmpty => height <= 0;
}

/// How far a leap is.
enum LeapPhase { off, runs, crouches, flies, stands }

/// The leaps of one enemy.
final class Leap {
  Leap(this.values);
  final LeapValues values;
  late final low = Stance(values.clip);

  LeapPhase phase = LeapPhase.off;

  /// The seconds of the phase.
  double time = 0;

  /// The speed to its place or through the air.
  double vx = 0, vz = 0;

  /// The speed of the player, and the place in the last frame.
  double _speedX = 0, _speedZ = 0, _wasX = 0, _wasZ = 0;

  /// Set in the frame in which it lands without a hit.
  bool missed = false;

  bool get flies => phase == LeapPhase.flies;

  /// Whether the frame is its own, so that no other one begins a blow.
  bool get isOn => flies || phase == LeapPhase.crouches;

  /// The height of the bow and the seconds in the air.
  late double _high = values.height, _flight = _seconds(values.height, 0);

  /// The seconds until a leap of the height [high] is down at the height [to].
  static double _seconds(double high, double to) =>
      (rootOf(2 * Feet.gravity * high) +
          rootOf(2 * Feet.gravity * math.max<double>(0.0, high - to))) /
      Feet.gravity;

  /// How much higher a bow gets for one that climbs, over walls and up to a player
  /// on a pillar.
  static const _higher = 3.0;

  /// Finds a bow that ends at the height of the player and is over what the player
  /// built. False without one.
  bool _finds(Foe o, FoeView v) {
    if (o.climb == null || !v.built) return true;
    final up = v.y - o.y, most = values.height + _higher;
    for (var h = math.max(values.height, up + 0.7); h <= most; h += 0.6) {
      if (!_isFree(o, v, h, _seconds(h, up))) continue;
      _high = h;
      _flight = _seconds(h, up);
      return true;
    }
    return false;
  }

  /// Whether nothing is in a bow of the height [high] that takes [all] seconds.
  bool _isFree(Foe o, FoeView v, double high, double all) {
    final rises = rootOf(2 * Feet.gravity * high);
    var x = o.x, y = o.y + 0.4, z = o.z;
    for (var i = 1; i <= _parts; i++) {
      final s = i / _parts, t = all * s;
      final tx = o.x + (v.x - o.x) * s, tz = o.z + (v.z - o.z) * s;
      final ty = o.y + 0.4 + rises * t - Feet.gravity * t * t / 2;
      if (v.ground.flight(x, y, z, tx, ty, tz) < 1) return false;
      x = tx;
      y = ty;
      z = tz;
    }
    return true;
  }

  static const _parts = 6;

  /// The distance to the player at which it lands, and the one in which it hits.
  static const _lands = 0.55, _hits = 1.0;

  /// How far over and under the feet of the player its own ones are as it hits. On
  /// its way up beside a pillar it does not.
  static const _tall = 1.6, _under = 0.6;

  void _goes(LeapPhase next) {
    phase = next;
    time = 0;
  }

  /// Goes on by [dt] seconds. Without a turn or an attack it is over, as after a
  /// parry.
  void update(double dt, FoeView v, {required bool busy}) {
    missed = false;
    time += dt;
    if (!busy) phase = LeapPhase.off;
    final share = easeShare(dt, 0.1);
    _speedX += ((v.x - _wasX) / dt - _speedX) * share;
    _speedZ += ((v.z - _wasZ) / dt - _speedZ) * share;
    _wasX = v.x;
    _wasZ = v.z;
    final wants = phase == LeapPhase.crouches ? 1.0 : 0.0;
    low
      ..share += (wants - low.share) * easeShare(dt, 0.06)
      ..time += dt;
    if (low.share < 0.001) low.share = 0;
  }

  /// Runs with the speed [walk] to a place in the view of the player from which
  /// the way is free. True in the frame in which [o] is there.
  bool runs(Foe o, FoeView v, double walk) {
    if (phase != LeapPhase.runs) _goes(LeapPhase.runs);
    final k = values, from = libm.atan2(o.x - v.x, o.z - v.z);
    final off = wrapAngle(from - v.view);
    // Beside the middle, where the body of the player does not hide it.
    final to = clampDouble(off.abs(), 0.2, 0.6) * (off < 0 ? -1.0 : 1.0);
    final r = (k.from + k.to) / 2;
    final dx = v.x + libm.sin(v.view + to) * r - o.x;
    final dz = v.z + libm.cos(v.view + to) * r - o.z;
    final d = rootOf(dx * dx + dz * dz);
    final speed = walk * math.min<double>(1.0, d / 0.4);
    vx = d < 0.1 ? 0 : dx / d * speed;
    vz = d < 0.1 ? 0 : dz / d * speed;
    final there = o.away > k.from && o.away < k.to && off.abs() < 0.7;
    return there && !o.feet.inAir && v.lane.isFree(v) && _finds(o, v);
  }

  /// Whether it waited too long for a free way.
  bool get givesUp => phase == LeapPhase.runs && time > values.waits;

  /// It crouches. Returns the seconds until the blow can land.
  double begins() {
    _goes(LeapPhase.crouches);
    vx = vz = 0;
    return values.crouch + _flight * 0.75;
  }

  /// Goes on with the leap of [o]. True while its body is at the player. It
  /// [landed] once that did harm.
  bool strikes(Foe o, FoeView v, {required bool landed}) {
    switch (phase) {
      case LeapPhase.crouches:
        if (time < values.crouch) return false;
        final on = values.ahead * _flight;
        final dx = v.x + _speedX * on - o.x, dz = v.z + _speedZ * on - o.z;
        final d = math.max(0.1, rootOf(dx * dx + dz * dz));
        final way = math.max(0.0, d - _lands) / _flight / d;
        vx = dx * way;
        vz = dz * way;
        o.feet.jump(_high);
        _goes(LeapPhase.flies);
      case LeapPhase.flies:
        if (time < 0.1 || o.feet.inAir) {
          final up = o.y - v.y;
          return o.away < _hits && up > -_under && up < _tall;
        }
        missed = !landed;
        vx = vz = 0;
        _goes(LeapPhase.stands);
      case LeapPhase.off || LeapPhase.runs || LeapPhase.stands:
    }
    return false;
  }

  void snapWrite(SnapWriter w) => w
    ..uint(phase.index)
    ..doubles([time, vx, vz, low.share, low.time])
    ..doubles([_speedX, _speedZ, _wasX, _wasZ, _high, _flight])
    ..boolean(missed);

  void snapRead(SnapReader r) {
    phase = LeapPhase.values[r.uint()];
    final d = r.doubles();
    time = d[0];
    vx = d[1];
    vz = d[2];
    low
      ..share = d[3]
      ..time = d[4];
    final p = r.doubles();
    _speedX = p[0];
    _speedZ = p[1];
    _wasX = p[2];
    _wasZ = p[3];
    _high = p[4];
    _flight = p[5];
    missed = r.boolean();
  }
}

/// The free way of one who leaps, from it to the player. The others go out of it.
final class Lane {
  /// The one who leaps, or null.
  Foe? of;

  /// The way of one who goes out of it.
  double x = 0, z = 0;

  /// Finds the one who leaps among [foes].
  void look(List<Foe> foes) {
    of = null;
    for (var i = 0; i < foes.length; i++) {
      final l = foes[i].leap;
      if (l == null || !foes[i].alive) continue;
      if (l.phase == LeapPhase.runs || l.isOn) of = foes[i];
    }
  }

  /// Whether nobody else begins a blow now.
  bool get isTaken => of?.leap?.isOn ?? false;

  /// How far [o] is beside the way, to the left of the player's side, or
  /// infinity behind its ends. The last [short] metres do not count.
  double _beside(Foe o, FoeView v, double short) {
    final l = of!, dx = v.x - l.x, dz = v.z - l.z;
    final d = math.max(0.1, rootOf(dx * dx + dz * dz));
    x = dz / d;
    z = -dx / d;
    final ox = o.x - l.x, oz = o.z - l.z;
    final along = (ox * dx + oz * dz) / d;
    if (along < -0.3 || along > d - short) return double.infinity;
    return ox * x + oz * z;
  }

  /// Whether [o] has to go out of it, along [x] and [z].
  bool clears(Foe o, FoeView v) {
    final l = of;
    if (l == null || identical(l, o) || l.leap!.flies) return false;
    final beside = _beside(o, v, 0.2);
    if (beside.abs() > l.leap!.values.lane + 0.3) return false;
    if (beside < 0) {
      x = -x;
      z = -z;
    }
    return true;
  }

  /// Whether nobody stands in it.
  bool isFree(FoeView v) {
    final l = of;
    if (l == null) return false;
    for (var i = 0; i < v.foes.length; i++) {
      final o = v.foes[i];
      if (!o.alive || identical(o, l)) continue;
      if (_beside(o, v, 0.7).abs() < l.leap!.values.lane) return false;
    }
    return true;
  }
}
