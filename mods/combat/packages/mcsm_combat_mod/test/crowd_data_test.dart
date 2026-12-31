@Tags(['slicedata'])
library;

import 'dart:math' as math;

import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'game_side.dart';
import 'horde.dart';

/// The horde around a player who only stands there.
void main() {
  setUpAll(registerHorde);
  setUp(errors.clear);

  test('the crowd spreads around the player over forty seconds', () {
    final g = inHorde(), kHearts = symbolOfLua('Health - Current');
    final from = g.clock;
    final close = <(Foe, Foe), double>{};
    var uneven = 0.0, most = 0;
    while (g.clock < from + 45) {
      g.tick(1 / 60);
      final f = fightOf(g)!;
      g.propsOf(f.player.live).set(kHearts, 10.0);
      if (g.clock < from + 5) continue;
      final all = [
        for (final o in f.foes)
          if (o.alive) o,
      ];
      for (final (i, p) in all.indexed) {
        for (final q in all.skip(i + 1)) {
          final dx = p.x - q.x, dz = p.z - q.z;
          final near = dx * dx + dz * dz < 0.55 * 0.55;
          final free = !near || p.push.on || q.push.on;
          final t = free ? 0.0 : (close[(p, q)] ?? 0) + 1 / 60;
          close[(p, q)] = t;
          expect(t, lessThan(0.5), reason: '${p.agent.name} ${q.agent.name}');
        }
      }
      // Those who wait in the first row, by the quarters of the circle.
      final quarters = [0, 0, 0, 0];
      for (final o in all) {
        final waits = !o.turn && o.striking < 0 && o.target == null;
        if (!waits || !o.values.rows || o.away > 3.6) continue;
        final to = math.atan2(o.x - f.x, o.z - f.z) - f.follow.yaw;
        quarters[((to + 2.25 * math.pi) / (math.pi / 2)).floor() % 4]++;
      }
      final many = quarters.reduce(math.max);
      most = math.max(most, all.where((o) => o.away < 5).length);
      uneven = many > 4 && quarters.contains(0) ? uneven + 1 / 60 : 0;
      expect(uneven, lessThan(1), reason: '$quarters');
    }
    expect(most, greaterThan(10));
    expect(errors, isEmpty);
  }, skip: noHorde);

  test('a row has places only where one can stand', () {
    final v = FoeView(OpenGround(), Dice(1));
    // The ground ends two metres to the right of the player.
    final arc = Arc()..free = (x, z) => x > -2;
    final g = inHorde(), f = fightOf(g)!;
    final row = [
      for (final o in f.foes)
        if (o.alive && o.values.rows && o.target == null) o,
    ];
    expect(row.length, greaterThan(5));
    for (final (i, o) in row.indexed) {
      o
        ..turn = false
        ..feet.place(-1 + i * 0.1, 0, 3 + i * 0.2)
        ..away = 3 + i * 0.2;
    }
    arc.update(0.1, row, 0, 0);
    final first = [
      for (final o in row)
        if (o.row == 0) o,
    ];
    expect(first.length, greaterThan(3));
    for (final o in row) {
      final r = 2.9 + o.row * o.values.apart, to = arc.middle + o.aside;
      expect(math.sin(to) * r, greaterThan(-2.4));
    }
    expect(v.arc.way(0, 1), closeTo(1, 1e-9));
    // The way from one side of the gap to the other one goes around.
    final way = arc.way(-0.6, -2.6 + 2 * math.pi);
    expect(way, greaterThan(0));
  }, skip: noHorde);
}
