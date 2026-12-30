@Tags(['slicedata'])
library;

import 'dart:math' as math;

import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'calls.dart';
import 'game_side.dart';
import 'places.dart';
import 'street.dart';

/// The enemies of the mod's own kinds in the street of Ep202.
void main() {
  setUpAll(registerStreet);
  setUp(errors.clear);
  final kHearts = symbolOfLua('Health - Current');

  /// The third fight in the street as it begins.
  GameSession third() {
    final g = sessionIn(town, 'cs_moreStrays');
    while (fightOf(g) == null && g.clock < 60) {
      g.tick(1 / 60);
    }
    return g;
  }

  /// One frame without an attack of anybody but [one].
  void frame(GameSession g, [Foe? one]) {
    for (final o in fightOf(g)!.foes) {
      if (!identical(o, one)) o.pause = 3;
    }
    g.tick(1 / 60);
  }

  test('a small one with a pumpkin comes, leaps and dies of one blow', () {
    final g = third(), f = fightOf(g)!, v = f.values.foes['SmallZombie']!;
    expect(f.name, 'cs_failStrayFight2');
    expect(f.enemies.guests.all.map((k) => k.kind), contains('SmallZombie'));
    Foe? small() => f.foes.where((o) => identical(o.values, v)).firstOrNull;
    for (var i = 0; i < 60 * 25 && small() == null; i++) {
      g.propsOf(f.player.live).set(kHearts, 10.0);
      frame(g);
    }
    final o = small()!, l = o.leap!;
    for (var i = 0; i < 10; i++) {
      frame(g, o);
    }
    expect(o.health, 1);
    final hat = g.scenes.findAgent('${o.agent.name}_hat')!;
    expect(isShown(g, g.handle(hat)), isTrue);
    expect(hat.world.$1.y - o.y, inInclusiveRange(0.7, 1.0));
    // It leaps within some seconds and hits one who only stands there.
    var had = 0.0, high = 0.0;
    for (var i = 0; i < 60 * 20 && !l.flies; i++) {
      had = f.hearts;
      frame(g, o);
    }
    expect(l.flies, isTrue);
    expect(f.enemies.director.sees(o), isTrue);
    for (var i = 0; i < 60; i++) {
      frame(g, o);
      high = math.max(high, o.feet.height);
    }
    expect(high, inInclusiveRange(1, 1.3));
    expect(f.hearts, lessThan(had));
    within(g, () => f.tells.blasted(o, 1));
    for (var i = 0; i < 180; i++) {
      frame(g);
    }
    expect(o.alive, isFalse);
    expect(isShown(g, g.handle(hat)), isFalse);
    expect(errors, isEmpty);
  }, skip: noPlace(town));
}
