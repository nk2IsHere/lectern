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
      every = v.number('every', 12),
      most = v.number('most', 1).round(),
      health = v.number('health', 3) {
    v.check();
  }

  /// The function of the game that starts the kind.
  final String kind;

  /// The seconds until the first one, and those between two.
  final double from, every;

  /// The most of them at the same time.
  final int most;

  /// The health of one.
  final double health;
}

/// The guests of a fight.
final class Guests {
  /// The kinds [all], which come more often by the [factor] of the setting.
  Guests(this.all, this.factor)
    : _wait = Float64List.fromList([for (final g in all) g.from]);
  final List<GuestValues> all;
  final double factor;

  /// The seconds until the next one of each kind.
  final Float64List _wait;

  /// Goes on by [dt] seconds among [foes], whose values are in [kinds]. Returns
  /// the kind of which one may come now, or null.
  GuestValues? update(double dt, List<Foe> foes, Map<String, FoeValues> kinds) {
    if (factor <= 0) return null;
    GuestValues? next;
    for (var i = 0; i < all.length; i++) {
      final g = all[i], v = kinds[g.kind];
      var there = 0;
      for (var n = 0; n < foes.length; n++) {
        if (foes[n].alive && identical(foes[n].values, v)) there++;
      }
      if (there >= g.most) continue;
      _wait[i] -= dt * factor;
      if (_wait[i] <= 0) next ??= g;
    }
    return next;
  }

  void came(GuestValues g) => _wait[all.indexOf(g)] = g.every;

  void snapWrite(SnapWriter w) => w.doubles(_wait);
  void snapRead(SnapReader r) => _wait.setAll(0, r.doubles());
}
