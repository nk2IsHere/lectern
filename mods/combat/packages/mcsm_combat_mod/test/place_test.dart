import 'dart:typed_data';

import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:mcsm_game/mcsm_game.dart' show symbolOfLua;
import 'package:test/test.dart';

import 'values.dart';

void main() {
  test('a place holds what is between its corners', () {
    // A shape with a corner that goes in.
    final k = rules('''
- scene: a
  limits: {corners: [[0, 0], [10, 0], [10, 10], [5, 4], [0, 10]], margin: 3}
''').place.limits;
    expect(k.isEmpty, isFalse);
    expect(k.holds(1, 1), isTrue);
    expect(k.holds(1, 7), isTrue);
    expect(k.holds(5, 7), isFalse);
    expect(k.holds(-1, 1), isFalse);
    expect(k.box(2), [-3, -1, -3, 13, 5, 13]);
    expect(rules().place.limits.isEmpty, isTrue);
  });

  test('the way out gets slower near a side, and the way back does not', () {
    final k = rules('''
- scene: a
  limits: {corners: [[0, 0], [20, 0], [20, 20], [0, 20]], soft: 4}
''').place.limits;
    List<double> go(double x, double z, double vx, double vz) {
      final v = Float64List.fromList([vx, vz]);
      k.slow(x, z, v);
      return v;
    }

    expect(go(10, 10, -4, 0), [-4, 0]);
    expect(go(2, 10, -4, 3), [closeTo(-2, 1e-9), 3]);
    expect(go(2, 10, 4, 0), [4, 0]);
    expect(go(0, 10, -4, 3), [closeTo(0, 1e-9), 3]);
    expect(go(20, 10, 4, 3), [closeTo(0, 1e-9), 3]);
    expect(go(10, 20, 4, 3), [4, closeTo(0, 1e-9)]);
  });

  test('the goal, the first places and the names of a season', () {
    final v = rules('''
- scene: a
  names: {on: Fights, speed: ""}
  start: [1, 2, 3, 90]
  at: {Zombie01: [4, 5]}
  goal: {dead: {easy: 5, normal: 7}, holds: A_Clock}
''');
    expect(v.place.hasStart, isTrue);
    expect(v.place.start, [1, 2, 3, 90]);
    expect(v.place.at['zombie01'], [4, 5]);
    expect(v.place.goal.dead, {'easy': 5, 'normal': 7, 'hard': 0});
    expect(v.place.goal.holds, 'a_clock');
    expect(v.names.on, symbolOfLua('Fights'));
    expect(v.names.speed, 0);
    expect(v.names.kind, symbolOfLua('Combat Character - Enabled Function'));
    expect(rules().place.hasStart, isFalse);
  });

  test('the part of the goal that is left', () {
    final s = Stage(rules().place, 4);
    expect(s.left, 1);
    s.dead = 3;
    expect(s.left, 0.25);
    s.dead = 5;
    expect(s.left, 0);
    expect(Stage(rules().place, 0).left, 0);
  });

  test('without enemies the goal is reached, and no dead one is forgotten', () {
    for (final (dead, after) in [(1, 4), (9, 9)]) {
      final s = Stage(rules().place, 4)..dead = dead;
      for (var i = 0; i < 300; i++) {
        s.counts(1 / 60, some: false);
      }
      expect(s.dead, after);
    }
  });
}
