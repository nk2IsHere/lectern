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

  /// Whether one can stand at a place, by its x and its z. The edge of the ground
  /// and a trunk take places away, and all those of them would go to the last
  /// one before it.
  bool Function(double x, double z)? free;

  /// The angles from the middle at which a row has places, in the order around
  /// the player.
  final _spots = <double>[];

  /// The angles around the player at which nobody can stand in the first row, a
  /// bit for each part of the circle from [_from] on.
  int _shut = 0;
  double _from = 0;
  static const _parts = 36, _part = 2 * math.pi / _parts;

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
      _look(x, z, r, k.arc, row: row);
      final last = _spots.length - 1;
      final room = (last * _part * r / k.between).floor() + 1;
      final n = math.min(room, _all.length - from);
      _sort(
        from,
        from + n,
        (f) => wrapAngle(libm.atan2(f.x - x, f.z - z) - middle),
      );
      // Few of them stand as far apart as the arc lets them.
      final step = n < 2 ? 0.0 : math.min(last / (n - 1), _widest / _part);
      // Around the middle, as far as there are places.
      final first = clampDouble(
        _middleSpot() - (n - 1) / 2 * step,
        0,
        last - (n - 1) * step,
      );
      for (var i = 0; i < n; i++) {
        final at = first + i * step, low = at.floor();
        final high = math.min(low + 1, last);
        _all[from + i]
          ..row = row
          ..aside = _spots[low] + (_spots[high] - _spots[low]) * (at - low);
      }
      from += n;
      row++;
    }
    _all.clear();
  }

  /// Finds the places of a row at the distance [r] from [x], [z], those that are
  /// nearest to the middle and as many as fill the angle [arc].
  void _look(double x, double z, double r, double arc, {required int row}) {
    var shut = 0;
    if (free case final f?) {
      for (var i = 0; i < _parts; i++) {
        final a = middle + i * _part;
        if (!f(x + libm.sin(a) * r, z + libm.cos(a) * r)) shut |= 1 << i;
      }
    }
    if (row == 0) {
      _shut = shut;
      _from = middle;
    }
    // Without a place at all it stands as on open ground.
    if (shut == (1 << _parts) - 1) shut = 0;
    bool open(int i) => shut >> (i % _parts) & 1 == 0;
    var left = (arc / _part).round() + 1, far = 0;
    if (open(0)) left--;
    while (left > 0 && far < _parts ~/ 2 - 1) {
      far++;
      if (open(far)) left--;
      if (open(-far)) left--;
    }
    _spots.clear();
    for (var i = -far; i <= far; i++) {
      if (open(i)) _spots.add(i * _part);
    }
  }

  /// The number of the place that is the nearest one to the middle.
  double _middleSpot() {
    var best = 0;
    for (var i = 1; i < _spots.length; i++) {
      if (_spots[i].abs() < _spots[best].abs()) best = i;
    }
    return best.toDouble();
  }

  /// The way around the player from the angle [from] to the angle [to], not over
  /// a part without ground where there is another way.
  double way(double from, double to) {
    final short = wrapAngle(to - from);
    if (_shut == 0 || !_isShut(from, short)) return short;
    final long = short - short.sign * 2 * math.pi;
    return _isShut(from, long) ? short : long;
  }

  bool _isShut(double from, double way) {
    final n = (way.abs() / _part).floor();
    for (var i = 1; i < n; i++) {
      final a = from + way.sign * i * _part - _from;
      final at = (a / _part).round() % _parts;
      if (_shut >> at & 1 == 1) return true;
    }
    return false;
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
    ..uint(_had)
    ..uint(_shut)
    ..f64(_from);

  void snapRead(SnapReader r) {
    middle = r.f64();
    _on = r.boolean();
    _next = r.f64();
    _had = r.uint();
    _shut = r.uint();
    _from = r.f64();
  }
}
