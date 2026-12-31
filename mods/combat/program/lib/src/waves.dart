// The enemies that come into a fight in waves, beside those of the story or some of
// those.
import 'dart:math' as math;

import 'package:prismarine_snap/prismarine_snap.dart';

import 'values_fight.dart';

/// The waves of a fight.
final class Waves {
  // alloc-cold: once per fight
  /// The [all] waves of the fight's file, each with [factor] times its enemies.
  /// Those of the story come in any case. At [most] so many live at the same
  /// time.
  Waves(List<WaveValues> all, this.factor, {this.most = 8})
    : waves = [
        for (final w in all)
          if (factor > 0 || w.own.isNotEmpty) w,
      ];
  final List<WaveValues> waves;
  final double factor;
  final int most;

  /// Before the name of one of the story in the place of a kind.
  static const own = '@';

  /// The kinds of those that have still to come of the waves that began.
  final _queue = <String>[];
  int _next = 0;
  double _time = 0, _wait = 0;

  /// Whether somebody has still to come.
  bool get open => _next < waves.length || _queue.isNotEmpty;

  /// Whether the fight goes on for a moment already.
  bool get hasBegun => _time > 0.5;

  /// The seconds for which the next one has waited for a place.
  double get waited => _queue.isEmpty ? 0 : _wait;

  // alloc-cold: once per enemy of the story
  /// Whether the enemy [name] of the story comes with a wave that has not brought
  /// it yet.
  bool waitsFor(String name) {
    final n = name.toLowerCase();
    return _queue.contains('$own$n') ||
        waves.skip(_next).any((w) => w.own.contains(n));
  }

  /// Goes on by [dt] seconds while [alive] enemies live. Returns the kind of the
  /// one that looks for a place now, or null.
  String? update(double dt, int alive) {
    _time += dt;
    _wait += dt;
    if (_queue.isEmpty && _next < waves.length) {
      final w = waves[_next];
      final late = w.after >= 0 && _time >= w.after;
      if (alive == 0 || alive <= w.left || late) _begin(w);
    }
    final room = _rush > 0 ? most + _more : most;
    return _queue.isEmpty || _wait < 0 || alive >= room ? null : _queue.first;
  }

  // alloc-cold: once per wave
  void _begin(WaveValues w) {
    _next++;
    _wait = 0;
    _queue.addAll(w.own.map((n) => '$own$n'));
    // The kinds take turns.
    final left = {for (final (k, n) in w.add) k: (n * factor).round()};
    while (left.values.any((n) => n > 0)) {
      for (final k in left.keys) {
        if (left[k]! <= 0) continue;
        left[k] = left[k]! - 1;
        _queue.add(k);
      }
    }
  }

  /// The enemies of a last push, who come close after each other, [_more] more of
  /// them at the same time than usual.
  int _rush = 0;
  static const _more = 6;

  // alloc-cold: once per fight
  /// Lets the enemies [add] come at once, before all others.
  void rushes(Map<String, int> add) {
    if (factor <= 0) return;
    _queue.insertAll(0, [
      for (final (k, n) in add.entries.map((e) => (e.key, e.value)))
        for (var i = 0; i < math.max(1, (n * factor).round()); i++) k,
    ]);
    _rush = _queue.length;
    _wait = 0;
  }

  /// The first one of the queue has its place. The next one follows [after]
  /// some seconds.
  void came(double after) {
    _queue.removeAt(0);
    if (_rush > 0) _rush--;
    _wait = _rush > 0 ? -after * 0.3 : -after;
  }

  void snapWrite(SnapWriter w) => w
    ..strs(_queue)
    ..uint(_next)
    ..uint(_rush)
    ..f64(_time)
    ..f64(_wait);

  void snapRead(SnapReader r) {
    _queue
      ..clear()
      ..addAll(r.strs());
    _next = r.uint();
    _rush = r.uint();
    _time = r.f64();
    _wait = r.f64();
  }
}
