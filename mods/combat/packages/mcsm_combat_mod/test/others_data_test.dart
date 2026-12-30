@Tags(['slicedata'])
library;

import 'dart:math' as math;

import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'game_side.dart';
import 'places.dart';
import 'street.dart';

/// The figures of the scene without a part in the fight.
void main() {
  setUpAll(registerStreet);

  /// Plays [fights] fights in [place] from the dialog [node] on.
  void check(Place place, String node, {required int fights}) {
    final g = sessionIn(place, node);
    final kHearts = symbolOfLua('Health - Current');
    final seen = <GameAgent, double>{}, taken = <GameAgent>{};
    var fought = 0, ended = 0, time = 0.0;
    Fight? was;
    while (ended < fights && g.clock < 200 && time < 75) {
      play(g);
      final f = fightOf(g);
      if (f == null) {
        if (was == null) continue;
        // The game has all of them back.
        ended++;
        was = null;
        for (final a in taken) {
          final own = g.runtime.agentTransientSet(a.name, entry: a.data);
          expect(own.ownKeys, isNot(contains(symbolOfLua('D3D Mesh List'))));
        }
        taken.clear();
        continue;
      }
      if (was == null) fought++;
      was = f;
      time += 1 / 60;
      g.propsOf(f.player.live).set(kHearts, 10.0);
      final part = {
        f.player,
        for (final o in f.foes) o.agent,
        for (final b in f.beside) b.agent,
        for (final p in f.friends.all) p.agent,
      };
      for (final a in f.player.scene.agents) {
        if (f.others.took(g.handle(a))) {
          taken.add(a);
          // Nobody goes around one who is not there.
          final p = a.world.$1;
          expect(f.eyes.crowd.clear(p.x, p.z, 0.2), isFalse, reason: a.name);
        }
        final rig = (a.data.skeleton ?? '').toLowerCase();
        final counts =
            rig.startsWith('skm1_') ||
            rig.contains('creeper') ||
            rig.contains('spider');
        // The armour is a thing on an enemy, with a skeleton of its own.
        if (!counts || a.name.contains('_suit')) continue;
        final p = a.world.$1;
        final dx = p.x - f.x, dy = p.y - f.y, dz = p.z - f.z;
        final near = math.sqrt(dx * dx + dy * dy + dz * dz) < 10;
        final stays =
            near && !part.contains(g.handle(a)) && isShown(g, g.handle(a));
        final t = seen[a] = stays ? (seen[a] ?? 0) + 1 / 60 : 0;
        expect(t, lessThan(0.3), reason: '${a.name} at ${g.clock}');
      }
    }
    expect(fought, greaterThanOrEqualTo(fights));
  }

  test('nobody without a part is near in the town of the spiders', () {
    check(cave, 'cs_radarRuns', fights: 1);
  }, skip: noPlace(cave));

  test('nobody without a part is near in the horde', () {
    check(horde, 'cs_fightSetup', fights: 1);
  }, skip: noPlace(horde));

  test('nobody without a part is near in the first night', () {
    check(wilderness, 'cs_combatBegins', fights: 3);
  }, skip: noPlace(wilderness));

  test('nobody without a part is near in the street', () {
    check(town, 'cs_fightClub', fights: 1);
    check(town, 'cs_fightZombies', fights: 2);
  }, skip: noPlace(town));
}
