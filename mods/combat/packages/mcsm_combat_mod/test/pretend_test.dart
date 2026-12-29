import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:test/test.dart';

import 'values.dart';

void main() {
  final v = rules('''
- scene: a
  enemies: {Some: {pretend: {from: 1, to: 2, chore: a.chore}}}
''').foes['Some']!.pretend;

  test('one who waits is never in the same place for long', () {
    final p = Pretence(v), dice = Dice(3)..roll();
    p.begin(dice);
    var x = p.side, y = p.near, still = 0, most = 0;
    for (var i = 0; i < 1200; i++) {
      p.update(1 / 60, dice);
      final moved = (p.side - x).abs() + (p.near - y).abs();
      still = moved < 0.001 ? still + 1 : 0;
      if (still > most) most = still;
      x = p.side;
      y = p.near;
      expect(p.side.abs(), lessThan(1.7));
      expect(p.near.abs(), lessThan(1));
    }
    expect(most, lessThan(30));
  });

  test('a feint keeps out of reach and ends by itself', () {
    final p = Pretence(v), dice = Dice(3);
    p
      ..begin(dice)
      ..starts(Act.feint, dice);
    expect((p.begins, p.keeps), (true, v.away));
    for (var i = 0; i < 90; i++) {
      p.update(1 / 60, dice);
    }
    expect((p.act, p.keeps), (Act.none, 0));
    // Not the same thing twice.
    expect((p.may(Act.feint), p.may(Act.lean)), (false, true));
  });
}
