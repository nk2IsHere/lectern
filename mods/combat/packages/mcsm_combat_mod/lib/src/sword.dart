// The time of the sword by Minecraft's rules, its cooldown and its harm.
import 'package:prismarine_snap/prismarine_snap.dart';

import 'values_fight.dart';

/// The kinds of a swing.
enum SwingKind {
  /// After the whole cooldown.
  whole,

  /// Before its end.
  weak,

  /// Without stamina.
  tired,
}

/// The sword's clock. A press that comes a little before the end of the cooldown
/// waits for it.
final class Sword {
  Sword(this.values);
  final SwordValues values;

  /// The seconds since the last swing began.
  double since = 9;

  /// The swing that plays, an index into the values, or -1 for none and for that
  /// of a tired player.
  int swing = -1;
  int _last = -1;

  /// The kind of the last swing and the charge with which it began.
  SwingKind kind = SwingKind.whole;
  double charge = 1;
  double _press = -1;

  /// The cooldown of the last swing.
  double get cooldown =>
      kind == SwingKind.tired ? values.tired.cooldown : values.cooldown;

  /// The share of the cooldown that has passed, 0 to 1.
  double get ready => since >= cooldown ? 1 : since / cooldown;

  /// The harm of a swing at the share [t] of the cooldown.
  double harmAt(double t) => values.least + (1 - values.least) * t * t;

  /// The harm of the last swing to the enemy that is meant.
  double get harm =>
      kind == SwingKind.tired ? values.tired.harm : harmAt(charge);

  void press() => _press = 0;

  /// Goes on by [dt] seconds. True in the frame in which a swing begins, which
  /// is a slow one for a [tired] player. Without [may] a press waits.
  bool update(double dt, {bool tired = false, bool may = true}) {
    since += dt;
    if (!may) return false;
    // A pause begins with the first swing again.
    if (since > cooldown + 0.6) _last = -1;
    if (_press < 0) return false;
    _press += dt;
    final left = cooldown - since;
    if (left > 1e-9) {
      if (left <= values.early) return false;
      if (kind == SwingKind.tired || tired || since < values.again) {
        // Too early for another swing at all.
        _press = -1;
        return false;
      }
    }
    charge = ready;
    kind = tired
        ? SwingKind.tired
        : charge < 1
        ? SwingKind.weak
        : SwingKind.whole;
    swing = tired ? -1 : _last = (_last + 1) % values.swings.length;
    since = 0;
    _press = -1;
    return true;
  }

  void snapWrite(SnapWriter w) => w
    ..doubles([since, charge, _press])
    ..int_(swing)
    ..int_(_last)
    ..uint(kind.index);

  void snapRead(SnapReader r) {
    final d = r.doubles();
    since = d[0];
    charge = d[1];
    _press = d[2];
    swing = r.int_();
    _last = r.int_();
    kind = SwingKind.values[r.uint()];
  }
}
