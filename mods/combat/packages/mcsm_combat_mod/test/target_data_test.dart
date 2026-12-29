@Tags(['slicedata'])
library;

import 'dart:math' as math;

import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'horde.dart';

/// Somebody who stands there.
final class _Stands extends Target {
  _Stands(super.of, {this.mayBeHit = true});
  @override
  bool mayBeHit;
  @override
  double get every => 1;
  int hits = 0;
  @override
  void reached(Foe o) => hits++;
}

/// Enemies who fight somebody else than the player.
void main() {
  setUpAll(registerHorde);
  setUp(errors.clear);

  test('enemies go to the one whom they fight, and the player has no harm', () {
    final g = inHorde(), f = fightOf(g)!, e = f.enemies;
    final a = _Stands(e.view), b = _Stands(e.view, mayBeHit: false);
    for (final (t, x, z) in [(a, 4.0, 20.0), (b, 6.0, 8.0)]) {
      t.view
        ..x = x
        ..y = f.y
        ..z = z;
      e.targets.add(t);
    }
    // The ground of the blocks comes later, and each target takes it.
    while (f.ground is! SpaceGround) {
      g.tick(1 / 60);
    }
    expect(a.view.ground, isA<SpaceGround>());
    expect(identical(a.view.ground, f.ground), isFalse);
    final all = [...f.foes];
    for (final (i, o) in all.indexed) {
      e.turnTo(o, i.isEven ? a : b);
    }
    final hearts = f.hearts;
    var most = 0;
    for (var i = 0; i < 60 * 12; i++) {
      // Those who come later too.
      for (final o in f.foes) {
        if (o.target == null) e.turnTo(o, b);
      }
      g.tick(1 / 60);
      most = math.max(most, all.where((o) => o.turn).length);
    }
    double way(Foe o) => math.sqrt(
      math.pow(o.x - o.target!.view.x, 2) + math.pow(o.z - o.target!.view.z, 2),
    );
    for (final o in all) {
      expect(way(o), lessThan(6), reason: o.agent.name);
      expect(o.away, closeTo(way(o), 0.2));
      final dx = o.x - f.x, dz = o.z - f.z;
      expect(o.fromPlayer, closeTo(math.sqrt(dx * dx + dz * dz), 1e-6));
      // It looks at the one whom it fights.
      final to = math.atan2(o.target!.view.x - o.x, o.target!.view.z - o.z);
      if (o.striking < 0) {
        expect(wrapAngle(to - o.gait.trunk).abs(), lessThan(1));
      }
    }
    expect(a.hits, inInclusiveRange(3, 14));
    expect((b.hits, most), (0, 1));
    expect(f.hearts, hearts);
    // One comes back to the player.
    e.turnTo(all.first, null);
    var near = 99.0;
    for (var i = 0; i < 60 * 12; i++) {
      g.tick(1 / 60);
      near = math.min(near, all.first.fromPlayer);
      expect(all.first.away, all.first.fromPlayer);
    }
    expect(near, lessThan(4));
    expect(errors, isEmpty);
  }, skip: noHorde);
}
