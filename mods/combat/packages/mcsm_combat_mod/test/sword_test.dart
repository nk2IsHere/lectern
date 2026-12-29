import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:test/test.dart';

import 'values.dart';

void main() {
  final values = rules().sword;

  /// The times at which swings of [presses] begin and strike.
  (List<double>, List<double>) play(Sword s, List<double> presses, double to) {
    final begins = <double>[], strikes = <double>[];
    var next = 0;
    for (var i = 0; i < (to * 100).round(); i++) {
      final t = i / 100;
      if (next < presses.length && t >= presses[next] - 1e-9) {
        s.press();
        next++;
      }
      final what = s.update(0.01);
      if (what & Sword.begins != 0) begins.add(t);
      if (what & Sword.strikes != 0) strikes.add(t);
    }
    return (begins, strikes);
  }

  test('the harm rises with the cooldown as in Minecraft', () {
    final s = Sword(values);
    expect(s.harmAt(0), closeTo(0.2, 1e-9));
    expect(s.harmAt(0.5), closeTo(0.4, 1e-9));
    expect(s.harmAt(1), closeTo(1, 1e-9));
  });

  test('a swing strikes once and the next one has its cooldown', () {
    final s = Sword(values);
    final (begins, strikes) = play(s, [0, 0.3], 1);
    expect(begins, [0, 0.3]);
    expect(strikes, hasLength(2));
    expect(strikes.first, closeTo(values.swings[0].strike, 0.011));
    expect(s.charge, closeTo(0.3 / values.cooldown, 0.03));
    expect(s.harm, lessThan(0.45));
  });

  test('a press shortly before the end of the cooldown waits for it', () {
    final s = Sword(values);
    final (begins, _) = play(s, [0, values.cooldown - 0.1], 1);
    expect(begins.last, closeTo(values.cooldown, 0.011));
    expect(s.charge, 1);
  });

  test('a press right after a swing is lost', () {
    final (begins, _) = play(Sword(values), [0, 0.1], 1);
    expect(begins, [0]);
  });

  test('the swings take turns and begin anew after a pause', () {
    final s = Sword(values);
    play(s, [0], 0.7);
    expect(s.swing, 0);
    play(s, [0], 0.7);
    expect(s.swing, 1);
    play(s, [0], 0.7);
    expect(s.swing, 0);
    play(s, [], 2);
    play(s, [0], 0.7);
    expect(s.swing, 0);
  });
}
