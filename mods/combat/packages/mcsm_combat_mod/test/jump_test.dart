import 'dart:math' as math;

import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:test/test.dart';

import 'values.dart';

void main() {
  final values = rules().jump, on = OpenGround();
  const dt = 1 / 60;

  test('a press shortly before the landing jumps from the ground', () {
    final feet = Feet()..place(0, 0, 0), jump = Jump(values);
    var jumps = 0, time = 0.0;
    void go() {
      feet.move(on, 0, 0, dt);
      jump.update(dt, feet, may: true);
      if (jump.jumped) jumps++;
      time += dt;
    }

    jump.press();
    go();
    expect((jumps, feet.inAir), (1, true));
    // One in the middle of the jump is lost.
    while (time < 0.3) {
      go();
    }
    jump.press();
    while (time < 0.55) {
      go();
    }
    expect(jump.tuck, greaterThan(0.9));
    jump.press();
    while (time < 0.75) {
      go();
    }
    expect((jumps, feet.inAir), (2, true));
    var bend = 0.0;
    while (time < 1.4) {
      go();
      bend = math.max(bend, jump.bend);
    }
    expect(bend, greaterThan(0.7));
    while (time < 2.5) {
      go();
    }
    expect((jumps, jump.tuck, jump.bend), (2, 0, 0));
  });

  test('a tired body does not jump', () {
    final feet = Feet()..place(0, 0, 0), jump = Jump(values)..press();
    for (var i = 0; i < 30; i++) {
      feet.move(on, 0, 0, dt);
      jump.update(dt, feet, may: false);
    }
    expect(feet.inAir, isFalse);
  });
}
