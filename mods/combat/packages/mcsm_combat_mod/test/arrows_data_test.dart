@Tags(['slicedata'])
library;

import 'dart:math' as math;

import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'street.dart';

/// The arrows of a fight in the street of Ep202.
void main() {
  final skip = noStreet;
  setUpAll(registerStreet);
  setUp(errors.clear);

  test('an arrow close to the camera is not in the frame', () {
    final g = inFight(), f = fightOf(g)!, c = f.follow;
    waits(g, 1);
    expect(f.hands.arrows.all, isNotEmpty);
    // It flies from in front of the camera past its left side.
    final sn = math.sin(c.yaw), cs = math.cos(c.yaw);
    final a = f.hands.arrows.shoot(
      c.x + sn * 4 + cs * 0.6,
      c.y,
      c.z + cs * 4 - sn * 0.6,
      -sn * 12,
      0,
      -cs * 12,
    )!;
    var near = 0, seen = 0;
    for (var i = 0; i < 30 && a.flies; i++) {
      g.tick(1 / 60);
      final away = math.sqrt(
        math.pow(a.x - c.x, 2) +
            math.pow(a.y - c.y, 2) +
            math.pow(a.z - c.z, 2),
      );
      final shows = a.agent.world.$1.y > -100;
      if (away < 1) {
        near++;
        expect(shows, isFalse, reason: '$away');
      } else if (away > 1.5) {
        seen++;
        expect(shows, isTrue, reason: '$away');
      }
    }
    expect((near > 0, seen > 5), (true, true));
  }, skip: skip);
}
