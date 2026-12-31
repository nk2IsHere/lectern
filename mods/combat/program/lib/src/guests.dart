// The enemies of other kinds that come into a fight now and then, beside its
// waves.
import 'dart:typed_data';

import 'package:prismarine_snap/prismarine_snap.dart';

import 'foe.dart';
import 'values.dart';
import 'values_fight.dart';

/// The values of one kind of guests.
final class GuestValues {
  GuestValues(this.kind, ValueMap v)
    : from = v.number('from', 10),
      to = v.number('to', 9999),
      every = v.number('every', 12),
      most = v.number('most', 1).round(),
      health = v.number('health', 3),
      fights = v.texts('fights') {
    v.check();
  }

  /// The function of the game that starts the kind.
  final String kind;

  /// The seconds until the first one, those after which no other one comes, and
  /// those between two.
  final double from, to, every;

  /// The most of them at the same time.
  final int most;

  /// The health of one.
  final double health;

  /// The fights of the place in which they come, by the dialogs of a lost one, or
  /// empty for all.
  final List<String> fights;
}

/// The guests of a fight.
final class Guests {
  /// The kinds [all], which come more often by the [factor] of the setting.
  Guests(this.all, this.factor)
    : _wait = Float64List.fromList([for (final g in all) g.from]);
  final List<GuestValues> all;
  final double factor;

  /// The seconds until the next one of each kind, and those of the fight.
  final Float64List _wait;
  double _time = 0;

  /// Goes on by [dt] seconds among [foes], whose values are in [kinds]. Returns
  /// the kind of which one may come now, or null.
  GuestValues? update(double dt, List<Foe> foes, Map<String, FoeValues> kinds) {
    if (factor <= 0) return null;
    GuestValues? next;
    _time += dt;
    var here = 0;
    for (var i = 0; i < all.length; i++) {
      if (_countOf(kinds[all[i].kind], foes) > 0) here++;
    }
    for (var i = 0; i < all.length; i++) {
      final g = all[i], there = _countOf(kinds[g.kind], foes);
      if (there >= g.most || _time > g.to) continue;
      // It waits on while two other kinds are there, and the one that waited the
      // longest comes first.
      _wait[i] -= dt * factor;
      if (_wait[i] > 0 || there == 0 && here >= _mostKinds) continue;
      if (next == null || _wait[i] < _wait[all.indexOf(next)]) next = g;
    }
    return next;
  }

  /// The kinds that can be there at the same time. The player has another answer
  /// to each of them.
  static const _mostKinds = 2;

  static int _countOf(FoeValues? v, List<Foe> foes) {
    var n = 0;
    for (var i = 0; i < foes.length; i++) {
      if (foes[i].alive && identical(foes[i].values, v)) n++;
    }
    return n;
  }

  void came(GuestValues g) => _wait[all.indexOf(g)] = g.every;

  void snapWrite(SnapWriter w) => w
    ..doubles(_wait)
    ..f64(_time);

  void snapRead(SnapReader r) {
    _wait.setAll(0, r.doubles());
    _time = r.f64();
  }
}
