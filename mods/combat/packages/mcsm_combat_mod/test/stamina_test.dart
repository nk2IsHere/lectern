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
      expect(s.left, closeTo(values.most - 60, 0.7));
      rest(s, 1, dt);
      expect(s.left, closeTo(values.most - 60 + values.back, 1));
      rest(s, 5, dt);
      expect(s.left, values.most);
    }
  });

  test('after a light use it comes back slowly at once', () {
    for (final dt in [1 / 30, 1 / 60, 1 / 120]) {
      final s = Stamina(values)..use(60, light: true);
      rest(s, values.wait, dt);
      final slowly = values.back * values.slow * values.wait;
      expect(s.left, closeTo(values.most - 60 + slowly, 1));
      // A use of another kind stops it.
      s.hold();
      final left = s.left;
      rest(s, values.wait, dt);
      expect(s.left, closeTo(left, 0.7));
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

  /// Plays [seconds] in rounds of [round] seconds: a sprint for the first
  /// [sprint] of them, then a jump at [jump] and swings at [swings]. Returns the
  /// share of the time below a quarter and the time after which the player was
  /// tired.
  (double, double) play(
    double seconds,
    double round, {
    double sprint = 0,
    double jump = -1,
    List<double> swings = const [],
    double? cost,
  }) {
    const dt = 1 / 60;
    int frame(double x) => (x / dt).round();
    final s = Stamina(values), last = frame(round);
    var low = 0.0, tired = double.infinity;
    for (var i = 0; i < seconds / dt; i++) {
      final t = i * dt, at = i % last;
      bool now(double x) => x >= 0 && at == frame(x);
      if (at < frame(sprint)) s.use(values.sprint * dt, light: true);
      if (now(jump)) s.use(values.jump);
      if (swings.any(now)) s.use(cost ?? values.swing, light: cost == null);
      s.update(dt);
      if (s.share < 0.25) low += dt;
      if (s.tired && tired.isInfinite) tired = t;
    }
    return (low / seconds, tired);
  }

  final cooldown = rules().sword.cooldown, again = rules().sword.again;

  test('swings in the rhythm of the bar do not tire', () {
    // Three hits on an enemy, a sprint to the next one and a jump there.
    final (low, tired) = play(
      60,
      4.5,
      sprint: 1,
      jump: 1.1,
      swings: [1.5, 1.6 + cooldown, 1.7 + 2 * cooldown],
    );
    expect((low, tired), (0, double.infinity));
    // A jump for each swing.
    final (often, _) = play(30, cooldown + 0.1, jump: 0, swings: [0.45]);
    expect(often, lessThan(0.4));
  });

  test('swings before the end of the bar tire in some seconds', () {
    final (_, tired) = play(20, again, swings: [0], cost: values.weak);
    expect(tired, inInclusiveRange(5.5, 8.5));
  });

  test('a sprint, a jump and a swing without a pause tire later', () {
    final (_, tired) = play(40, 1.6, sprint: 0.9, jump: 0.9, swings: [1.35]);
    expect(tired, inInclusiveRange(20, 45));
  });
}
