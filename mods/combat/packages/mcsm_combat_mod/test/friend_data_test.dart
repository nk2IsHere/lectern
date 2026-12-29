@Tags(['slicedata'])
library;

import 'dart:math' as math;

import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'horde.dart';

/// The friends in the horde of Ep105.
void main() {
  setUpAll(() {
    registerHorde();
    FriendsValues.tried = true;
  });
  tearDownAll(() => FriendsValues.tried = false);
  setUp(errors.clear);

  CombatState stateOf(GameSession g) =>
      g.extensions.stateOf(combatMod)! as CombatState;

  double way(Friend f, double x, double z) =>
      math.sqrt(math.pow(f.x - x, 2) + math.pow(f.z - z, 2));

  /// Lets [seconds] go by, and the player cannot die.
  void waits(GameSession g, double seconds, [void Function(Fight f)? each]) {
    for (var i = 0; i < seconds * 60; i++) {
      g.tick(1 / 60);
      final f = fightOf(g)!..hearts = 10;
      g.propsOf(f.player).set(symbolOfLua('Health - Current'), 10.0);
      each?.call(f);
    }
  }

  test('a friend holds off a ring, is freed and fights along', () {
    final g = inHorde(), f = fightOf(g)!, p = f.friends.all.first;
    expect(isShown(g, p.agent!), isTrue);
    final lines = <String>{};
    void hears(Fight f) {
      for (final s in g.subtitles.byId.values) {
        if (s.active && s.line != null) lines.add(s.line!.speaker);
      }
    }

    var kept = 0;
    waits(g, 10, (f) {
      hears(f);
      if (p.ring.length == p.values.ring) kept++;
      expect(way(p, p.values.at[0], p.values.at[1]), lessThan(2.5));
    });
    // It keeps the ring busy without a dead one, and calls.
    expect(kept, greaterThan(500));
    expect(lines, contains(p.agent!.name.toUpperCase()));
    expect((p.state, f.friends.kills), (FriendState.needs, 0));
    for (final o in p.ring) {
      expect(way(p, o.x, o.z), lessThan(5));
    }
    for (final o in [...p.ring]) {
      stateOf(g).blasted(o, 9);
    }
    waits(g, 3);
    expect(p.state, FriendState.fights);
    // It comes to the player and fights there, never too near.
    final before = f.stage.dead;
    var near = 0, blows = 0, most = 0;
    final from = g.clock;
    waits(g, 40, (f) {
      final d = way(p, f.x, f.z);
      if (g.clock > from + 14 && d < 12) near++;
      if (p.isBusy && !FriendAct.values.any(p.does)) blows++;
      final theirs = f.foes.where((o) => o.target != null).length;
      most = math.max(most, theirs);
      expect(theirs, lessThan(12));
    });
    expect(near, greaterThan(60 * 20));
    expect(blows, greaterThan(150));
    expect(most, greaterThan(0));
    // A fifth of the dead are its, and a creeper has others.
    expect(f.friends.kills, lessThanOrEqualTo(0.2 * f.stage.dead + 1));
    expect(f.stage.dead, greaterThan(before));
    expect(f.friends.kills, greaterThan(0));
    expect(errors, isEmpty);
  }, skip: noHorde);

  test('one who fell gets up again, and its enemies turn to the player', () {
    final g = inHorde(), f = fightOf(g)!, p = f.friends.all.first;
    waits(g, 1);
    for (final o in [...p.ring]) {
      stateOf(g).blasted(o, 9);
    }
    waits(g, 3);
    p.health = 1;
    waits(g, 3);
    p.reached(f.foes.firstWhere((o) => o.alive));
    expect(p.state, FriendState.down);
    waits(g, 1);
    expect(f.foes.where((o) => identical(o.target, p)), isEmpty);
    waits(g, 8);
    expect(p.state, FriendState.fights);
    expect(p.health, greaterThan(3));
    expect(errors, isEmpty);
  }, skip: noHorde);

  test('a snapshot goes on in the same way', () {
    final a = inHorde();
    waits(a, 6);
    final reg = gameSnapRegistry();
    final b = night()..readSnapshot(reg, a.writeSnapshot(reg));
    List<Object> state(GameSession g) {
      final p = fightOf(g)!.friends.all.first;
      return [p.x, p.z, p.state, p.ring.length, p.does(FriendAct.guard)];
    }

    for (var i = 0; i < 300; i++) {
      a.tick(1 / 60);
      b.tick(1 / 60);
      expect(state(b), state(a), reason: '$i');
    }
  }, skip: noHorde);
}
