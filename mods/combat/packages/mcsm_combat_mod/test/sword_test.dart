import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:test/test.dart';

import 'values.dart';

void main() {
  final values = rules().sword;

  /// The times at which swings of [presses] begin.
  List<double> play(
    Sword s,
    List<double> presses,
    double to, {
    bool tired = false,
  }) {
    final begins = <double>[];
    var next = 0;
    for (var i = 0; i < (to * 100).round(); i++) {
      final t = i / 100;
      if (next < presses.length && t >= presses[next] - 1e-9) {
        s.press();
        next++;
      }
      if (s.update(0.01, tired: tired)) begins.add(t);
    }
    return begins;
  }

  test('the harm rises with the cooldown as in Minecraft', () {
    final s = Sword(values);
    expect(s.harmAt(0), closeTo(0.2, 1e-9));
    expect(s.harmAt(0.5), closeTo(0.4, 1e-9));
    expect(s.harmAt(1), closeTo(1, 1e-9));
  });

  test('a press before the end of the cooldown swings weakly', () {
    final s = Sword(values);
    expect(play(s, [0, 0.5], 1), [0, 0.5]);
    expect(s.kind, SwingKind.weak);
    expect(s.charge, closeTo(0.5 / values.cooldown, 0.03));
    expect(s.harm, lessThan(0.5));
  });

  test('a press shortly before the end of the cooldown waits for it', () {
    final s = Sword(values);
    final begins = play(s, [0, values.cooldown - 0.1], 1);
    expect(begins.last, closeTo(values.cooldown, 0.011));
    expect((s.charge, s.kind), (1, SwingKind.whole));
  });

  test('a press right after a swing is lost', () {
    expect(play(Sword(values), [0, 0.1], 1), [0]);
  });

  test('a tired player swings slowly', () {
    final s = Sword(values);
    final begins = play(s, [0, 0.5, 1, 1.95], 3, tired: true);
    expect(begins, hasLength(2));
    expect(begins.last, closeTo(values.tired.cooldown, 0.011));
    expect((s.swing, s.harm), (-1, values.tired.harm));
  });

  test('the swings take turns and begin anew after a pause', () {
    final s = Sword(values);
    play(s, [0], 0.9);
    expect(s.swing, 0);
    play(s, [0], 0.9);
    expect(s.swing, 1);
    play(s, [0], 0.9);
    expect(s.swing, 0);
    play(s, [], 2);
    play(s, [0], 0.9);
    expect(s.swing, 0);
  });
}
