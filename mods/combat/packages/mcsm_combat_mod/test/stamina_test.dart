import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:test/test.dart';

import 'values.dart';

void main() {
  final values = rules().stamina;

  /// Lets [s] rest for [seconds] in frames of [dt].
  void rest(Stamina s, double seconds, [double dt = 1 / 60]) {
    for (var i = 0; i < (seconds / dt).round(); i++) {
      s.update(dt);
    }
  }

  test('it comes back after some time, by the seconds', () {
    for (final dt in [1 / 30, 1 / 60, 1 / 120]) {
      final s = Stamina(values)..use(60);
      rest(s, values.wait, dt);
      expect(s.left, closeTo(values.most - 60, 0.5));
      rest(s, 1, dt);
      expect(s.left, closeTo(values.most - 60 + values.back, 1));
      rest(s, 5, dt);
      expect(s.left, values.most);
    }
  });

  test('without any the player is tired until some is back', () {
    final s = Stamina(values)..use(values.most - 1);
    expect(s.tired, isFalse);
    s.use(5);
    expect((s.left, s.tired), (0, true));
    rest(s, values.wait + (values.again - 3) / values.back);
    expect(s.tired, isTrue);
    rest(s, 0.2);
    expect(s.tired, isFalse);
  });

  test('a whole swing in each cooldown lasts some seconds', () {
    final k = rules().sword, s = Stamina(values);
    var swings = 0;
    while (!s.tired) {
      s.use(values.swing);
      swings++;
      rest(s, k.cooldown);
    }
    expect(swings * k.cooldown, inInclusiveRange(6, 12));
  });
}
