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

  test('the goal, the first places and the names of a season', () {
    final v = rules('''
- scene: a
  names: {on: Fights, speed: ""}
  start: [1, 2, 3, 90]
  at: {Zombie01: [4, 5]}
  goal: {dead: 7, holds: A_Clock}
''');
    expect(v.place.hasStart, isTrue);
    expect(v.place.start, [1, 2, 3, 90]);
    expect(v.place.at['zombie01'], [4, 5]);
    expect((v.place.goal.dead, v.place.goal.holds), (7, 'a_clock'));
    expect(v.names.on, symbolOfLua('Fights'));
    expect(v.names.speed, 0);
    expect(v.names.kind, symbolOfLua('Combat Character - Enabled Function'));
    expect(rules().place.hasStart, isFalse);
  });

  test('the part of the goal that is left', () {
    final v = rules('[{scene: a, goal: {dead: 4}}]');
    final s = Stage(v.place, 0);
    expect(s.left, 1);
    s.dead = 3;
    expect(s.left, 0.25);
    s.dead = 5;
    expect(s.left, 0);
    expect(Stage(rules().place, 0).left, 0);
  });
}
