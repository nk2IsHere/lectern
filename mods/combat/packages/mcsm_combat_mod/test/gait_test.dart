import 'dart:math' as math;

import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:prismarine_snap/prismarine_snap.dart';
import 'package:test/test.dart';

import 'values.dart';

void main() {
  const quarter = math.pi / 2;
  final values = rules().steps;

  Gait go(Gait g, double vx, double vz, double seconds, {double look = 0}) {
    for (var t = 0.0; t < seconds; t += 1 / 60) {
      g.update(1 / 60, vx, vz, look, look);
    }
    return g;
  }

  Gait gait() => Gait(values)..stand(0);

  test('the steps go on with the ground', () {
    final g = go(gait(), 0, 4.3, 1);
    final from = g.phase;
    go(g, 0, 4.3, 0.5);
    var stride = 0.0;
    for (final (i, c) in values.clips.indexed) {
      stride += g.weights[i] * c.stride;
    }
    expect((g.phase - from) % 12 * stride, closeTo(4.3 * 0.5, 0.08));
    expect(g.moving, 1);
    expect(g.weights.reduce((a, b) => a + b), closeTo(1, 1e-9));
  });

  test('the hips turn to the way and the trunk stays with the look', () {
    // +x is on the left of a look along +z.
    final left = go(gait(), 4.3, 0, 1);
    expect(left.hips, closeTo(quarter, 0.01));
    expect(left.trunk, closeTo(0, 1e-6));
    expect(left.twist, closeTo(-values.twist, 1e-9));
    expect(left.neck, closeTo(values.twist - quarter, 0.01));
    expect(left.back, 0);
    final right = go(gait(), -4.3, 0, 1);
    expect(right.hips, closeTo(-quarter, 0.01));
  });

  test('a way behind has steps backwards', () {
    final g = go(gait(), 0, -3.4, 1);
    expect(g.back, 1);
    expect(g.hips, closeTo(0, 0.01));
    final aside = go(gait(), 2.5, -2.5, 1);
    expect(aside.back, 1);
    expect(aside.hips, closeTo(-quarter / 2, 0.01));
    // The way back to the side leaves them.
    go(aside, 4.3, 0, 1);
    expect(aside.back, 0);
  });

  test('no weight and no angle jumps as the way changes', () {
    final g = gait();
    final ways = [
      (0.0, 4.3), (4.3, 0.0), (0.0, -3.6), (-4.3, 0.0), (0.0, 0.0), //
      (0.0, 5.6), (3.0, 3.0),
    ];
    var hips = g.hips, vx = 0.0, vz = 0.0;
    var weights = [...g.weights];
    for (final (tx, tz) in ways) {
      for (var i = 0; i < 40; i++) {
        vx += (tx - vx) * 0.2;
        vz += (tz - vz) * 0.2;
        g.update(1 / 60, vx, vz, 0, 0);
        expect(wrapAngle(g.hips - hips).abs(), lessThan(0.75));
        for (var k = 0; k < weights.length; k++) {
          // The clips go in step, thus one can come soon after another.
          expect((g.weights[k] - weights[k]).abs(), lessThan(0.75));
        }
        hips = g.hips;
        weights = [...g.weights];
      }
    }
  });

  test('standing feet come after a large turn of the trunk alone', () {
    final g = go(gait(), 0, 0, 1, look: 0.7);
    expect(g.hips, 0);
    expect(g.trunk, closeTo(0.7, 1e-6));
    go(g, 0, 0, 1, look: 1.6);
    expect(g.hips, closeTo(1.6, 0.12));
    expect(g.moving, 0);
  });

  test('a snapshot goes on in the same way', () {
    final g = go(gait(), 3, 3, 0.3), reg = SnapRegistry();
    final w = SnapWriter(reg);
    g.snapWrite(w);
    w.finish();
    final h = gait()..snapRead(SnapReader(reg, w.takeBytes()));
    go(g, -3, 2, 0.2);
    go(h, -3, 2, 0.2);
    expect(
      [h.hips, h.phase, h.moving, ...h.times, ...h.weights],
      [
        g.hips, g.phase, g.moving, ...g.times, ...g.weights, //
      ],
    );
  });

  test('the whole number of a phase is the left foot under the body', () {
    final g = gait();
    for (final (i, c) in values.clips.indexed) {
      expect(c.middle, inInclusiveRange(0, 1), reason: '$i');
    }
    g.update(1 / 60, 0, 0, 0, 0);
    final c = values.clips.first;
    expect(g.times[0], closeTo(c.middle * c.cycle, 1e-5));
  });

  test('a turned clip runs from its end to its start', () {
    final k = rules('''
- scene: a
  steps:
    clips:
      - {clip: a, at: 4, stride: 2, cycle: 0.8, middle: 0.25}
      - {clip: a, back: true, turned: true, at: 4, stride: 2, cycle: 0.8, middle: 0.25}
''').steps;
    final g = Gait(k)..stand(0);
    g.update(1 / 60, 0, 0, 0, 0);
    expect(g.times[1], closeTo(0.25 * 0.8, 1e-9));
    go(g, 0, -4, 1);
    final phase = g.phase, from = g.times[1];
    g.update(1 / 60, 0, -4, 0, 0);
    final way = (g.phase - phase) * 0.8;
    expect((from - g.times[1]) % 0.8, closeTo(way, 1e-9));
  });
}
