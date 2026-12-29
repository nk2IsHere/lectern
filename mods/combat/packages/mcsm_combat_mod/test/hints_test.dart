import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:test/test.dart';

import 'values.dart';

void main() {
  final v = rules('''
- scene: a
  hints: {names: [attack, guard, jump], fights: [first], from: 1, seconds: 2, gap: 1}
''').hints;

  test('the hints come one after another in the first fight', () {
    final h = Hints(v, 'first', (n) => n != 'guard');
    final seen = <(double, String?)>[];
    for (var i = 0; i < 80; i++) {
      final now = h.now;
      if (seen.isEmpty || seen.last.$2 != now) seen.add((i / 10, now));
      h.update(0.1);
    }
    expect(seen.map((s) => s.$2), [null, 'attack', null, 'jump', null]);
    expect(seen[1].$1, closeTo(1, 0.11));
    expect(seen[3].$1, closeTo(4, 0.11));
  });

  test('another fight has none', () {
    expect(Hints(v, 'second', (_) => true).names, isEmpty);
  });
}
