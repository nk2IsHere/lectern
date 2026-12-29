import 'dart:math' as math;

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

  test(
    'each way of a dodge has a clip that runs at twice its speed at most',
    () {
      for (final n in ['ep202.yml', 'ep101.yml', 'ep105.yml']) {
        for (final p in FightValues.read(rulesOf(n), fightsFile(n), [])) {
          final d = p.dodge;
          expect((d.moves.length, d.hasRolls), (6, true));
          for (final m in d.moves) {
            expect(m.clip, isNotEmpty, reason: n);
            expect(m.rate, inInclusiveRange(0.3, 2), reason: '$n ${m.clip}');
            expect(m.at(9), greaterThan(m.at(0)));
          }
        }
      }
    },
  );

  test('a way between two clips turns the hips by 45 degrees or less', () {
    final d = rules().dodge;
    for (var a = -180; a <= 180; a += 15) {
      final way = a * math.pi / 180;
      final m = d.moves[d.moveFor(way, rolls: false)];
      final off = wrapAngle(way - m.goes).abs() * 180 / math.pi;
      expect(off, lessThanOrEqualTo(45.1), reason: '$a');
    }
    // A diagonal goes with the clip ahead or back.
    expect(d.moveFor(math.pi / 4, rolls: true), d.moveFor(0, rolls: false));
  });
}
