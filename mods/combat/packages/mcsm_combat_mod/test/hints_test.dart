import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:test/test.dart';

import 'values.dart';

void main() {
  final v = rules('''
- scene: a
  hints: {names: [attack, guard, jump, bow], fights: [first], from: 1, seconds: 2, gap: 3}
''').hints;

  /// The hints with the times of their beginnings, for a player who does the
  /// things of [does] at their times.
  List<(double, String?)> seen(Hints h, [Map<double, String> does = const {}]) {
    final out = <(double, String?)>[], did = <String>{};
    for (var i = 0; i < 200; i++) {
      for (final MapEntry(:key, :value) in does.entries) {
        if (key <= i / 10) did.add(value);
      }
      h.update(0.1, did);
      if (out.isEmpty || out.last.$2 != h.now) out.add((i / 10, h.now));
    }
    return out;
  }

  test('the hints come one after another in the first fight', () {
    final all = seen(Hints(v, 'first', (n) => n != 'guard' && n != 'bow'));
    expect(all.map((s) => s.$2), [null, 'attack', null, 'jump', null]);
    expect(all[1].$1, closeTo(1, 0.11));
    expect(all[2].$1, closeTo(3, 0.11));
    expect(all[3].$1, closeTo(6, 0.11), reason: 'not right after the last');
  });

  test(
    'one goes as the player does it, and one of a known thing stays out',
    () {
      final all = seen(Hints(v, 'first', (_) => true), {
        1.2: 'attack',
        2: 'jump',
      });
      expect(all.map((s) => s.$2), [
        null,
        'attack',
        null,
        'guard',
        null,
        'bow',
        null,
      ]);
      expect(all[2].$1, closeTo(1.7, 0.21), reason: 'it fades');
    },
  );

  test('one about a thing waits until the thing is in the hands', () {
    var holds = false;
    final h = Hints(
      v,
      'first',
      (_) => true,
      suits: (n) => n != 'guard' || holds,
    );
    final did = <String>{}, all = <String?>[];
    for (var i = 0; i < 220; i++) {
      // Between 4 and 7 the shield is there, and from 12 on for good.
      holds = i > 40 && i < 70 || i > 120;
      h.update(0.1, did);
      if (all.isEmpty || all.last != h.now) all.add(h.now);
    }
    expect(all, [
      ...[null, 'attack', null, 'guard', null, 'jump', null, 'guard'],
      ...[null, 'bow', null],
    ]);
  });

  test('another fight has none', () {
    expect(Hints(v, 'second', (_) => true).names, isEmpty);
  });
}
