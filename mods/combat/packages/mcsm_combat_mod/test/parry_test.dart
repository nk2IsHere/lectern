import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:test/test.dart';

import 'values.dart';

/// The values of the dodge and the parry, and the second press of a way.
void main() {
  test('the window of a parry is wider on Easy', () {
    final d = rules().difficulties;
    expect(d['easy']!.parry, greaterThan(d['normal']!.parry));
    expect(d['normal']!.parry, greaterThan(d['hard']!.parry));
  });

  test('both seasons have clips for a dodge', () {
    for (final n in ['ep202.yml', 'ep101.yml', 'ep105.yml']) {
      final v = FightValues.read(rulesOf(n), fightsFile(n), []);
      for (final p in v) {
        expect(p.dodge.hasClips, isTrue, reason: n);
        expect(p.dodge.left.from, lessThan(p.dodge.left.to));
        expect(p.dodge.left.to, lessThan(p.dodge.left.ends));
      }
    }
  });
}
