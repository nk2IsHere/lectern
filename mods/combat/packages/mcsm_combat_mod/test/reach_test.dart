import 'dart:math' as math;

import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:test/test.dart';

void main() {
  /// Swings a blade from the right side to the left one in 0.2 seconds, in
  /// [frames] frames a second. The body goes along +z with [speed]. Returns the
  /// bodies in the order in which the blade gets to them.
  List<int> swing(
    List<(double, double)> bodies,
    int frames, {
    double from = 0,
    double to = 0.2,
    double speed = 0,
  }) {
    final e = MovingEdge(), hits = <int>[];
    for (var i = 0; i / frames <= 0.2 + 1 / frames; i++) {
      final t = math.min(i / frames, 0.2 + 1 / frames), z = speed * t;
      final a = -math.pi / 2 + math.pi * t / 0.2;
      final s = math.sin(a), c = math.cos(a);
      e.move(t, 0, z, s * 0.6, 1.1, z + c * 0.6, s * 1.7, 1.3, z + c * 1.7);
      if (!e.begin(from, to)) continue;
      while (e.next()) {
        for (final (n, (bx, bz)) in bodies.indexed) {
          if (hits.contains(n)) continue;
          if (e.touches(bx, 0, bz, 0.6, 1.9)) hits.add(n);
        }
      }
    }
    return hits;
  }

  test('the blade gets to the bodies one after the other', () {
    expect(swing([(1.2, 1), (0, 1.6), (-1.2, 1)], 60), [2, 1, 0]);
  });

  test('what it touches does not depend on the frames', () {
    final bodies = [
      for (var i = 0; i < 40; i++)
        (3 * math.sin(i * 1.7), 1.0 + 1.4 * math.cos(i * 2.3)),
    ];
    final want = swing(bodies, 240, speed: 4)..sort();
    expect(want.length, inInclusiveRange(8, 34));
    for (final frames in [20, 30, 60, 144]) {
      final got = swing(bodies, frames, speed: 4)..sort();
      final other = {...got}.difference({...want})
        ..addAll({...want}.difference({...got}));
      // One at the very edge of the reach may differ.
      expect(other.length, lessThan(2), reason: '$frames frames: $other');
    }
  });

  test('only the time of the blow counts, also inside a frame', () {
    // The left body is behind the end of the blow.
    expect(swing([(1.2, 1), (-1.2, 1)], 20, to: 0.08), [1]);
    expect(swing([(1.2, 1), (-1.2, 1)], 20, from: 0.12), [0]);
  });

  test('a body is a capsule of its height', () {
    final e = MovingEdge()
      ..move(0, 0, 0, 0, 2.4, 0.5, 0, 2.4, 1.5)
      ..move(1, 0, 0, 0, 2.4, 0.5, 0, 2.4, 1.5);
    expect(e.begin(0, 2), isTrue);
    expect(e.next(), isTrue);
    expect(e.touches(0, 0, 1, 0.4, 1.9), isFalse);
    expect(e.touches(0, 0.2, 1, 0.4, 1.9), isFalse);
    expect(e.touches(0, 0.6, 1, 0.4, 1.9), isTrue);
    expect(e.touches(0.25, 0.6, 1, 0.4, 1.9), isTrue);
    expect(e.touches(0.6, 0.6, 1, 0.4, 1.9), isFalse);
  });
}
