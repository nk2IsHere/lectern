// The hints of the keys at the beginning of a fight.
import 'dart:math' as math;

import 'package:prismarine_snap/prismarine_snap.dart';

import 'values.dart';

/// The values of the hints.
final class HintValues {
  HintValues(ValueMap v)
    : names = v.texts('names'),
      fights = v.texts('fights'),
      from = v.number('from', 1.5),
      seconds = v.number('seconds', 4),
      gap = v.number('gap', 6) {
    v.check();
  }

  /// The hints in their order, each by the name that the screen knows, and the
  /// fights that show them, by the dialogs that the game runs as the player loses
  /// one.
  final List<String> names, fights;

  /// The seconds until the first one, the most for which one shows and those
  /// from the end of one to the next.
  final double from, seconds, gap;
}

/// The hints of one fight, one after another. One goes as soon as the player has
/// done what it is about, and one of a thing that the player did before does not
/// come at all.
final class Hints {
  Hints(
    this.values,
    String fight,
    bool Function(String name) fits, {
    this.suits = _always,
  }) : names = [
         if (values.fights.contains(fight))
           for (final n in values.names)
             if (fits(n)) n,
       ],
       _wait = values.from;
  final HintValues values;
  final List<String> names;

  /// Whether a hint is about what the player does now. One about a thing waits
  /// until the thing is in the hands.
  final bool Function(String name) suits;
  static bool _always(String name) => true;

  /// The hint that shows or comes next, the seconds until it comes, and those
  /// for which it has been there and still is.
  int _next = 0;
  double _wait, age = 0, left = 0;

  /// The time in which it goes.
  static const _goes = 0.5;

  /// The hints that something in the fight asked for.
  final _asked = <String>{};

  // alloc-cold: some times in a fight
  /// Something happens for the first time that the hint [name] is about, which
  /// shows at once. An empty name has none.
  void asks(String name, Set<String> did) {
    if (name.isEmpty || did.contains(name) || !_asked.add(name)) return;
    if (left > 0) _next++;
    names.insert(math.min(_next, names.length), name);
    age = _wait = 0;
    left = values.seconds;
  }

  /// The hint that shows now, or null.
  String? get now => left > 0 ? names[_next] : null;

  /// Goes on by [dt] seconds. The player [did] these things at least once.
  void update(double dt, Set<String> did) {
    if (left > 0) {
      age += dt;
      left -= dt;
      final done = did.contains(names[_next]), waits = !suits(names[_next]);
      if (left > _goes && (done || waits)) left = _goes;
      if (left > 0) return;
      left = 0;
      if (waits && !done) return;
      _next++;
      _wait = values.gap;
      return;
    }
    while (_next < names.length && did.contains(names[_next])) {
      _next++;
    }
    if (_next >= names.length) return;
    _wait = math.max(0.0, _wait - dt);
    if (_wait > 0) return;
    // One that suits comes before those that have to wait.
    var at = _next;
    while (at < names.length &&
        (did.contains(names[at]) || !suits(names[at]))) {
      at++;
    }
    if (at >= names.length) return;
    if (at > _next) names.insert(_next, names.removeAt(at));
    age = 0;
    left = values.seconds;
  }

  void snapWrite(SnapWriter w) => w
    ..strs([..._asked])
    ..strs(names)
    ..int_(_next)
    ..doubles([_wait, age, left]);

  void snapRead(SnapReader r) {
    _asked
      ..clear()
      ..addAll(r.strs());
    names
      ..clear()
      ..addAll(r.strs());
    _next = r.int_();
    final d = r.doubles();
    _wait = d[0];
    age = d[1];
    left = d[2];
  }
}
