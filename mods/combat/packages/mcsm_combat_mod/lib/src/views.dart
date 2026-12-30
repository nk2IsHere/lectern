// Which view the camera of a fight has, and over which shoulder it looks.
import 'dart:math' as math;

import 'package:prismarine_math/clamp.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'fight.dart';
import 'foe.dart';
import 'gait.dart' show easeShare, wrapAngle;
import 'reach.dart';
import 'values.dart';

/// The view of one fight.
final class Views {
  Views(this.fight) : values = fight.values.camera;
  final Fight fight;
  final CameraValues values;
  late final _all = [
    values.usual, values.close, values.group, values.crowd, values.bow, //
  ];
  static const _bow = 4;

  /// The view as an index into [_all], the one that the fight asks for and the
  /// seconds for which it does.
  int _now = 0, _next = 0;
  double _asks = 0;

  /// The room for the enemies around the player, 0 to 1.
  double _room = 0;

  /// The changes of the view so far.
  int changes = 0;

  /// The share of the view of a low enemy, 0 to 1.
  double _low = 0;

  ViewValues get now => _all[_now];
  double get distance =>
      now.distance + values.crowdBack * _room + values.low.back * _low;
  double get height =>
      now.height + values.crowdUp * _room + values.low.up * _low;

  double get aside => now.aside + values.low.aside * _low;

  /// How much farther down the camera looks for a low enemy.
  double get dips => values.low.dips * _low;

  /// The share of the view of a low enemy that the fight asks for. One counts by
  /// how low it is, how near it is and how far in the frame, so that nothing jumps
  /// as another one comes to the front. A view from high up shows it in any case.
  double _lowest() {
    final k = values.low, f = fight, c = f.follow, side = f.lens.side;
    if (k.dips == 0 || f.hands.aims > 0) return 0;
    var most = 0.0;
    for (var i = 0; i < f.foes.length; i++) {
      final o = f.foes[i], v = o.values;
      if (!o.alive || v.height >= k.grown || o.fromPlayer >= k.far) continue;
      final off = wrapAngle(libm.atan2(o.x - c.x, o.z - c.z) - c.yaw).abs();
      final part =
          clampDouble((k.grown - v.height) / (k.grown - k.body), 0, 1) *
          clampDouble((k.far - o.fromPlayer) / (k.far - k.near), 0, 1) *
          clampDouble((1.3 * side - off) / (0.4 * side), 0, 1);
      most = math.max<double>(most, part);
    }
    final high = (now.height - values.close.height) / 5;
    return most * (1 - clampDouble(high, 0, 1));
  }

  void update(double dt) {
    final k = values, foes = fight.foes, aims = fight.hands.aims > 0.4;
    var near = double.infinity, around = 0, within = 0.0;
    for (var i = 0; i < foes.length; i++) {
      final f = foes[i];
      if (!f.alive) continue;
      near = math.min(near, f.fromPlayer);
      if (f.fromPlayer < k.groupIn) around++;
      // One at the edge counts in part, so that the camera does not breathe.
      within += clampDouble(k.crowdIn + 0.5 - f.fromPlayer, 0, 1);
    }
    final close = near < (_next == 1 ? k.closeAt + 0.8 : k.closeAt);
    final want = aims
        ? _bow
        : around >= 5
        ? 3
        : around >= 3
        ? 2
        : close
        ? 1
        : 0;
    _asks = want == _next ? _asks + dt : 0;
    _next = want;
    // The bow has its view at once, also as it goes. Another one has to be
    // wanted for a moment.
    final now = want == _bow || _now == _bow || _asks >= k.asks;
    if (want != _now && now) {
      _now = want;
      changes++;
    }
    final to = aims ? 0.0 : clampDouble((within - 1) / 4, 0, 1);
    _room += (to - _room) * easeShare(dt, 0.6);
    _low += (_lowest() - _low) * easeShare(dt, k.low.time);
    if (_low < 1e-4) _low = 0;
  }

  void snapWrite(SnapWriter w) => w
    ..int_(_now)
    ..int_(_next)
    ..int_(changes)
    ..doubles([_asks, _room, _low]);

  void snapRead(SnapReader r) {
    _now = r.int_();
    _next = r.int_();
    changes = r.int_();
    final d = r.doubles();
    _asks = d[0];
    _room = d[1];
    _low = d[2];
  }
}

/// The shoulder over which the camera of one fight looks.
final class Shoulder {
  Shoulder(this.fight) : values = fight.values.camera;
  final Fight fight;
  final CameraValues values;

  /// 1 for the right one and -1 for the left one, and the seconds since the last
  /// change.
  double side = 1, _since = 9;

  /// The seconds for which somebody is before the view from this side and not
  /// from the other one.
  double _covered = 0;

  /// The changes so far.
  int changes = 0;
  final _line = Line();

  /// Goes on by [dt] seconds for the view [v] and the enemy [goal] that the
  /// player fights, or null.
  void update(double dt, ViewValues v, Foe? goal) {
    final k = values;
    _since = math.min(9, _since + dt);
    // The bow is at the right side.
    if (fight.hands.aims > 0) {
      if (side < 0) _change();
      return;
    }
    if (_since < k.shoulderStays) return;
    final worse = _bad(v, goal, side) - _bad(v, goal, -side);
    _covered = worse > 0.25 ? _covered + dt : math.max(0.0, _covered - 2 * dt);
    if (_covered >= k.shoulderAfter) _change();
  }

  void _change() {
    side = -side;
    _since = _covered = 0;
    changes++;
  }

  /// How bad the view from the shoulder at [side] is, 0 for a free one. The camera
  /// itself goes around walls and plants.
  double _bad(ViewValues v, Foe? goal, double side) {
    if (goal == null) return 0;
    final f = fight, c = f.follow;
    final sn = libm.sin(c.yaw), cs = libm.cos(c.yaw), a = v.aside * side;
    final x = f.x - sn * v.distance - cs * a;
    final z = f.z - cs * v.distance + sn * a;
    // The player or another enemy stands before the one that is meant.
    _line.set(x, f.y + v.height, z, goal.x, goal.y + 1.2, goal.z);
    var bad = 0.0;
    if (_line.touches(f.x, f.y, f.z, _body, 1.8)) bad += 0.5;
    for (var i = 0; i < f.foes.length; i++) {
      final o = f.foes[i];
      if (!o.alive || identical(o, goal)) continue;
      if (_line.touches(o.x, o.y, o.z, _body, 1.8)) return bad + 0.5;
    }
    return bad;
  }

  /// The half width of a body that covers another one.
  static const _body = 0.25;

  void snapWrite(SnapWriter w) => w
    ..doubles([side, _since, _covered])
    ..int_(changes);

  void snapRead(SnapReader r) {
    final d = r.doubles();
    side = d[0];
    _since = d[1];
    _covered = d[2];
    changes = r.int_();
  }
}
