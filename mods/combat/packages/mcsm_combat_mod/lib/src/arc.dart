// The places of a crowd that waits for its turns. It stands in rows on an arc
// around the player.
import 'dart:math' as math;

import 'package:prismarine_math/clamp.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'foe.dart';
import 'gait.dart';
import 'target.dart';
import 'values_fight.dart';

/// The arc of a crowd. Its middle is where most of them are.
final class Arc {
  /// The way from the player to the middle of the arc.
  double middle = 0;
  bool _on = false;

  /// The seconds until the places are given again, and the number of those who
  /// had one.
  double _next = 0;
  int _had = 0;

  /// Those who wait, the nearest one first, and then row by row.
  final _all = <Foe>[];

  /// The distance from the middle of the ground within which the crowd stays
  /// where it is, and the fastest turn around the player in radians per second.
  static const _free = 6.0, _drives = 1.6;

  /// The seconds between two orders of the crowd.
  static const _every = 0.5;

  /// Whom those of this arc fight, null for the player.
  Target? _of;

  bool _waits(Foe f) =>
      f.alive &&
      identical(f.target, _of) &&
      f.values.manner == Manner.press &&
      f.values.rows &&
      !f.turn &&
      f.striking < 0;

  /// Goes on by [dt] seconds around the player, or around [of], at [x], [z]. The
  /// middle of the ground of the fight is [far] metres away, and [out] is the way
  /// from it to the player. The crowd goes around to that side, thus a player who
  /// steps back from it comes back to the middle.
  @pragma('vm:prefer-inline')
  void update(
    double dt,
    List<Foe> foes,
    double x,
    double z, {
    double out = 0,
    double far = 0,
    Target? of,
  }) => _update(dt, foes, x, z, out, far, of);

  void _update(
    double dt,
    List<Foe> foes,
    double x,
    double z,
    double out,
    double far,
    Target? of,
  ) {
    _of = of;
    var sx = 0.0, sz = 0.0, n = 0;
    for (var i = 0; i < foes.length; i++) {
      final f = foes[i];
      if (!_waits(f)) continue;
      final d = math.max(2.0, f.away);
      sx += (f.x - x) / (d * d);
      sz += (f.z - z) / (d * d);
      n++;
    }
    if (n == 0) return;
    final to = libm.atan2(sx, sz);
    middle = _on
        ? wrapAngle(middle + wrapAngle(to - middle) * easeShare(dt, 1.2))
        : to;
    _on = true;
    final most = clampDouble((far - _free) / 8, 0, 1) * _drives * dt;
    middle = wrapAngle(
      middle + clampDouble(wrapAngle(out - middle), -most, most),
    );
    _next -= dt;
    if (_next > 0 && n == _had) return;
    _next = _every;
    _had = n;
    _order(foes, x, z);
  }

  // alloc-cold: twice a second
  void _order(List<Foe> foes, double x, double z) {
    _all.clear();
    for (var i = 0; i < foes.length; i++) {
      if (_waits(foes[i])) _all.add(foes[i]);
    }
    // One keeps its row unless another one is clearly nearer.
    _sort(0, _all.length, (f) => f.away + 0.9 * f.row);
    var from = 0, row = 0;
    while (from < _all.length) {
      final k = _all[from].values, r = _radius(k, row);
      final room = (k.arc * r / k.between).floor() + 1;
      final n = math.min(room, _all.length - from);
      _sort(
        from,
        from + n,
        (f) => wrapAngle(libm.atan2(f.x - x, f.z - z) - middle),
      );
      // Few of them stand as far apart as the arc lets them.
      final step = n < 2 ? 0.0 : math.min(k.arc / (n - 1), _widest);
      for (var i = 0; i < n; i++) {
        _all[from + i]
          ..row = row
          ..aside = (i - (n - 1) / 2) * step;
      }
      from += n;
      row++;
    }
    _all.clear();
  }

  static double _radius(FoeValues k, int row) =>
      (k.from + k.to) / 2 + (row + 0.0) * k.apart;

  /// The widest angle between two in a row.
  static const _widest = 1.05;

  /// Sorts a part of [_all] by a key. There are few, and most of them are in
  /// order already.
  void _sort(int from, int to, double Function(Foe f) key) {
    for (var i = from + 1; i < to; i++) {
      final f = _all[i], k = key(f);
      var j = i - 1;
      while (j >= from && key(_all[j]) > k) {
        _all[j + 1] = _all[j];
        j--;
      }
      _all[j + 1] = f;
    }
  }

  void snapWrite(SnapWriter w) => w
    ..f64(middle)
    ..boolean(_on)
    ..f64(_next)
    ..uint(_had);

  void snapRead(SnapReader r) {
    middle = r.f64();
    _on = r.boolean();
    _next = r.f64();
    _had = r.uint();
  }
}
