// The swing of the sword by Minecraft's rules, its cooldown and its harm.
import 'package:prismarine_snap/prismarine_snap.dart';

import 'values.dart';

/// The sword's clock. A press that comes a little before the end of the cooldown
/// waits for it.
final class Sword {
  Sword(this.values);
  final SwordValues values;

  /// The seconds since the last swing.
  double since = 9;

  /// The swing that plays, an index into the values, or -1.
  int swing = -1;
  int _last = -1;

  /// The charge with which the swing began.
  double charge = 1;
  double _press = -1;
  bool _struck = true;

  /// The share of the cooldown that has passed, 0 to 1.
  double get ready => since >= values.cooldown ? 1 : since / values.cooldown;

  /// The harm of a swing at the share [t] of the cooldown.
  double harmAt(double t) => values.least + (1 - values.least) * t * t;
  double get harm => harmAt(charge);

  void press() => _press = 0;

  /// Goes on by [dt] seconds. Returns [begins] in the frame in which a swing
  /// begins and [strikes] in the frame in which it hits.
  int update(double dt) {
    since += dt;
    if (_press >= 0) _press += dt;
    var out = 0;
    if (!_struck && since >= values.swings[swing].strike) {
      _struck = true;
      out |= strikes;
    }
    if (_press >= 0) {
      final left = values.cooldown - since;
      if (left <= 1e-9 || left > values.early && since > values.again) {
        charge = ready;
        _last = swing = (_last + 1) % values.swings.length;
        since = 0;
        _press = -1;
        _struck = false;
        out |= begins;
      } else if (left > values.early) {
        // Too early for another swing at all.
        _press = -1;
      }
    }
    // A pause begins with the first swing again.
    if (since > 1.2) _last = -1;
    return out;
  }

  static const begins = 1, strikes = 2;

  void snapWrite(SnapWriter w) => w
    ..doubles([since, charge, _press])
    ..int_(swing)
    ..int_(_last)
    ..boolean(_struck);

  void snapRead(SnapReader r) {
    final d = r.doubles();
    since = d[0];
    charge = d[1];
    _press = d[2];
    swing = r.int_();
    _last = r.int_();
    _struck = r.boolean();
  }
}
