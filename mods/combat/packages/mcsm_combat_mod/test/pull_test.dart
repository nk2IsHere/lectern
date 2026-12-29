import 'dart:math' as math;

import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:test/test.dart';

import 'values.dart';

/// The soft pull of the camera.
void main() {
  final values = rules().camera.pull;
  const dt = 1 / 60;
  double degrees(double v) => v * math.pi / 180;

  /// The way of [p] in [seconds] and its highest speed.
  (double, double) goes(Pull p, double seconds) {
    var way = 0.0, most = 0.0;
    for (var i = 0; i < seconds * 60; i++) {
      final step = p.update(dt);
      way += step;
      most = math.max(most, step.abs() / dt);
    }
    return (way, most);
  }

  test('it turns by a part of the angle alone, and no farther', () {
    for (final (pad, part) in [(false, values.mouse), (true, values.stick)]) {
      final p = Pull(values, 'Light')..to(degrees(40), pad: pad);
      final (way, most) = goes(p, 3);
      expect(way, closeTo(degrees(40) * part, 1e-6));
      expect(most, lessThanOrEqualTo(values.speed + 1e-9));
      expect(p.turns, isFalse);
    }
    final p = Pull(values, 'Strong')..to(-degrees(70), pad: true);
    expect(goes(p, 3).$1, closeTo(-values.most, 1e-6));
  });

  test('it leaves out the middle of the frame and what is far beside it', () {
    for (final at in [5, -9, 80, -170]) {
      final p = Pull(values, 'Light')..to(degrees(at + 0.0), pad: false);
      expect(goes(p, 1).$1, 0, reason: '$at degrees');
    }
    final off = Pull(values, 'Off')..to(degrees(40), pad: true);
    expect(goes(off, 1).$1, 0);
  });

  test('the hand of the player ends it, and it waits until the hand rests', () {
    final p = Pull(values, 'Light')..to(degrees(40), pad: false);
    goes(p, 0.1);
    p.yields();
    expect(p.turns, isFalse);
    expect(goes(p, 0.1).$1, 0);
    p.to(degrees(40), pad: false);
    expect(goes(p, 0.1).$1, 0, reason: 'the hand has just moved');
    expect(p.wakes, isFalse);
    goes(p, values.rest);
    expect(p.wakes, isTrue, reason: 'and the goal of now counts');
    expect(p.wakes, isFalse, reason: 'once');
    p.to(degrees(40), pad: false);
    expect(goes(p, 2).$1, greaterThan(0));
  });

  test('its speed grows and goes back softly', () {
    final p = Pull(values, 'Light')..to(degrees(50), pad: true);
    var last = 0.0, sharpest = 0.0;
    for (var i = 0; i < 180; i++) {
      final speed = p.update(dt) / dt;
      sharpest = math.max(sharpest, (speed - last).abs());
      last = speed;
    }
    expect(sharpest, lessThan(degrees(12)), reason: 'in one frame');
  });
}
