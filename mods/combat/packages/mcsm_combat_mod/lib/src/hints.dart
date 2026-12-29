// The hints of the keys at the beginning of a fight.
import 'package:prismarine_snap/prismarine_snap.dart';

import 'values.dart';

/// The values of the hints.
final class HintValues {
  HintValues(ValueMap v)
    : names = v.texts('names'),
      fights = v.texts('fights'),
      from = v.number('from', 1.5),
      seconds = v.number('seconds', 6),
      gap = v.number('gap', 1.5) {
    v.check();
  }

  /// The hints in their order, each by the name that the screen knows, and the
  /// fights that show them, by the dialogs that the game runs as the player loses
  /// one.
  final List<String> names, fights;

  /// The seconds until the first one, those for which one shows and those between
  /// two.
  final double from, seconds, gap;
}

/// The hints of one fight, one after another.
final class Hints {
  Hints(this.values, String fight, bool Function(String name) fits)
    : names = [
        if (values.fights.contains(fight))
          for (final n in values.names)
            if (fits(n)) n,
      ];
  final HintValues values;
  final List<String> names;
  double _time = 0;

  void update(double dt) => _time += dt;

  double get _since => _time - values.from;
  double get _each => values.seconds + values.gap;

  /// The hint that shows now, or null.
  String? get now {
    final t = _since, i = t ~/ _each;
    if (t < 0 || i >= names.length || age > values.seconds) return null;
    return names[i];
  }

  /// The seconds for which it shows.
  double get age => _since % _each;

  void snapWrite(SnapWriter w) => w.f64(_time);
  void snapRead(SnapReader r) => _time = r.f64();
}
