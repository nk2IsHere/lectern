@Tags(['slicedata'])
library;

import 'dart:math' as math;

import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'enemies.dart';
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
      if (f.friends.all.every((p) => p.ring.length == p.size)) kept++;
      for (final p in f.friends.all) {
        expect(way(p, p.values.at[0], p.values.at[1]), lessThan(4));
      }
    });
    // It keeps the ring busy without a dead one, and calls.
    expect(kept, greaterThan(500));
    expect(lines, isNotEmpty);
    expect((p.state, f.friends.kills), (FriendState.needs, 0));
    for (final p in f.friends.all) {
      expect(isShown(g, p.agent!), isTrue);
      for (final o in p.ring) {
        expect(way(p, o.x, o.z), lessThan(6));
      }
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
    expect(near, greaterThan(60 * 15));
    expect(blows, greaterThan(150));
    expect(most, greaterThan(0));
    // A fifth of the dead are its, and a creeper has others.
    expect(f.friends.kills, lessThanOrEqualTo(0.2 * f.stage.dead + 1));
    expect(f.stage.dead, greaterThan(before));
    expect(f.friends.kills, greaterThan(0));
    expect(errors, isEmpty);
  }, skip: noHorde);

  test('the player gets the goal and the way to each of them', () {
    final g = inHorde(), f = fightOf(g)!;
    final screen = FightHud();
    Object? hud(String item, String key) {
      screen.show(f, g.clock);
      return screen.model.get(fightScreenName, item, key);
    }

    waits(g, 0.5);
    expect(f.hints.now, 'friends');
    for (final n in ['friend1', 'friend2', 'friend3']) {
      expect(hud(n, 'shown'), isNotNull, reason: n);
      expect((hud(n, 'way') == null) != (hud(n, 'right') == null), isTrue);
    }
    // One whom the player has found has none, and one who is free.
    final p = f.friends.all[1];
    f.follow.yaw = math.atan2(p.x - f.x, p.z - f.z);
    waits(g, 0.2);
    expect(hud('friend2', 'right'), isNotNull);
    f.feet.place(p.x, f.y, p.z + 5);
    waits(g, 0.2);
    f.follow.yaw = math.pi;
    waits(g, 0.5);
    expect(hud('friend2', 'shown'), isNull);
    expect(f.did, contains('friends'));
    final q = f.friends.all[0];
    for (final o in [...q.ring]) {
      stateOf(g).blasted(o, 9);
    }
    waits(g, 0.5);
    expect(hud('friend1', 'shown'), isNull);
    expect(errors, isEmpty);
  }, skip: noHorde);

  test('the end of the fight waits until all of them are free', () {
    final g = inHorde(), f = fightOf(g)!, after = f.values.place.goal.after;
    waits(g, 1);
    expect(f.stage.inNeed, 3);
    f.stage.dead = 200;
    waits(g, 4);
    expect(f.stage.isOver, isFalse);
    for (final p in f.friends.all) {
      for (final o in [...p.ring]) {
        stateOf(g).blasted(o, 9);
      }
    }
    final had = f.foes.length;
    var most = 0;
    waits(g, after - 1, (f) => most = math.max(most, f.foes.length));
    // A last push of the crowd comes.
    expect(f.enemies.waves.factor, 1);
    expect(most, greaterThan(had - 13 + 8));
    expect(f.foes.any((o) => o.fuse != null) || most > had, isTrue);
    expect((f.stage.inNeed, f.stage.isOver), (0, false));
    waits(g, 1.5);
    expect(f.stage.isOver, isTrue);
    // The next scene has the three again.
    for (var i = 0; i < 60 * 4 && fightOf(g) != null; i++) {
      g.tick(1 / 60);
    }
    expect(fightOf(g), isNull);
    for (var i = 0; i < 60; i++) {
      g.tick(1 / 60);
    }
    expect(plays(g, 'amb_killskeletonpetra'), isTrue);
    expect(g.scenes.findAgent('Petra')!.hidden, isFalse);
    expect(layersOf(g), isEmpty);
    expect(errors, isEmpty);
  }, skip: noHorde);

  test('one with a bow shoots from afar, one without a weapon pushes', () {
    final g = inHorde(), f = fightOf(g)!;
    final [_, bow, hands] = f.friends.all;
    waits(g, 1);
    for (final o in [...bow.ring, ...hands.ring]) {
      stateOf(g).blasted(o, 9);
    }
    var arrows = 0, far = 0.0, pushed = 0.0;
    waits(g, 30, (f) {
      for (final a in f.hands.arrows.all) {
        if (!identical(a.by, bow) || a.age > 1e-9) continue;
        arrows++;
        if (bow.goal case final o?) far = math.max(far, way(bow, o.x, o.z));
      }
      if (hands.goal case final o? when o.push.on) {
        pushed = math.max(pushed, way(hands, o.x, o.z));
      }
    });
    expect(arrows, greaterThan(5));
    expect(far, greaterThan(4));
    expect(pushed, greaterThan(2.5));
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
