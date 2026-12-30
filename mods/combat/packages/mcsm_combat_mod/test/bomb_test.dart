import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:test/test.dart';

import 'values.dart';

void main() {
  final v = rules('''
- scene: a
  enemies: {Some: {manner: blast, bomb: {time: 1, lights: 2, stops: 4}}}
''').foes['Some']!;

  /// Lets [f] burn for [seconds] at the distance [away].
  void wait(Fuse f, double seconds, double away, {bool quiet = false}) {
    for (var i = 0; i < seconds * 60; i++) {
      f.update(1 / 60, away, quiet: quiet);
      if (f.bursts) return;
    }
  }

  test('nearness lights a fuse, and who goes away in time stops it', () {
    final f = Fuse(v.bomb);
    wait(f, 1, 3);
    expect(f.burns, isFalse);
    wait(f, 0.5, 1.9);
    expect((f.burns, f.lit), (true, true));
    expect(f.size, greaterThan(1));
    // A little farther away is not enough.
    wait(f, 0.2, 3.5);
    expect(f.burns, isTrue);
    wait(f, 0.1, 4.1);
    expect((f.burns, f.bursts, f.size), (false, false, 1));
    // The next one begins anew.
    wait(f, 0.9, 1.9);
    expect(f.bursts, isFalse);
    wait(f, 0.2, 1.9);
    expect((f.bursts, f.isOver), (true, true));
    f.update(1 / 60, 1, quiet: false);
    expect((f.bursts, f.burns), (false, false));
  });

  test('nearness does not light it while a friend has a show on', () {
    final f = Fuse(v.bomb);
    wait(f, 1, 1.5, quiet: true);
    expect(f.burns, isFalse);
    wait(f, 0.1, 1.5);
    expect(f.burns, isTrue);
    // One that burns goes on, and a hit still lights it.
    wait(f, 1, 1.5, quiet: true);
    expect(f.isOver, isTrue);
    final g = Fuse(v.bomb)..light(byHit: true);
    wait(g, 0.5, 1.5, quiet: true);
    expect(g.burns, isTrue);
  });

  test('a fuse that a hit lit burns on', () {
    final f = Fuse(v.bomb)..light(byHit: true);
    wait(f, 0.9, 20);
    expect(f.bursts, isFalse);
    wait(f, 0.2, 20);
    expect(f.bursts, isTrue);
  });

  test('one blast lights the next bomb, which follows a moment later', () {
    final f = Fuse(v.bomb)..chain();
    wait(f, 0.2, 20);
    expect(f.bursts, isFalse);
    wait(f, 0.3, 20);
    expect(f.bursts, isTrue);
  });

  test('guests come by their own clock and no more than the most', () {
    final g = Guests([
      GuestValues(
        'Some',
        ValueMap(
          [
            {'from': 2, 'every': 3, 'most': 1},
          ],
          '',
          [],
        ),
      ),
    ], 1);
    final kinds = {'Some': v};
    final came = <double>[];
    for (var i = 0; i < 600; i++) {
      final next = g.update(1 / 60, const [], kinds);
      if (next == null) continue;
      came.add(i / 60);
      g.came(next);
    }
    expect(came, [closeTo(2, 0.05), closeTo(5, 0.05), closeTo(8, 0.05)]);
    expect(Guests(g.all, 0).update(9, const [], kinds), isNull);
  });
}
