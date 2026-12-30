@Tags(['slicedata'])
library;

import 'dart:math' as math;

import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'calls.dart';
import 'enemies.dart';
import 'game_side.dart';
import 'horde.dart';
import 'street.dart' show play;

/// The friends in the horde of Ep105.
void main() {
  setUpAll(() {
    registerHorde();
    FriendsValues.tried = true;
  });
  tearDownAll(() => FriendsValues.tried = null);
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
      g.propsOf(f.player.live).set(symbolOfLua('Health - Current'), 10.0);
      each?.call(f);
    }
  }

  test('no line of a friend is read in the step in which somebody says it', () {
    final g = inHorde(), f = fightOf(g)!;
    final reads = <(String, double)>[];
    final ids = {
      for (final p in f.friends.all)
        for (final l in p.values.lines.values) ...l,
    };
    g.slice.onLoad = (kind, name, ms) {
      if (ids.any((id) => name.contains('$id'))) reads.add((name, ms));
    };
    var i = 0;
    while (!f.friends.isRead) {
      waits(g, 1 / 60);
      i++;
    }
    // One in a step, before the first of them can call for help.
    expect((i, i < 60), (ids.length, true));
    expect(reads, isNotEmpty);
    // A folder's listing for a file that is not there takes 0.3 s.
    for (final (name, ms) in reads) {
      expect(ms, lessThan(150), reason: name);
    }
    reads.clear();
    for (final p in f.friends.all) {
      for (final id in p.values.lines.values.expand((l) => l)) {
        final name = 'say_$id.chore', to = {'speaker': p.agent!.name};
        final c = g.playChore(name, priority: 9000, remap: to);
        expect(c?.length, greaterThan(0.2), reason: name);
        waits(g, 3 / 60);
        c!.fadeOut(0);
      }
    }
    expect(reads, isEmpty);
    expect(errors, isEmpty);
  }, skip: noHorde);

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
      within(g, () => stateOf(g).blasted(o, 9));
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
    // A part of the dead are its, and a creeper has others.
    final share = f.values.friends.share;
    expect(f.friends.kills, lessThanOrEqualTo(share * f.stage.dead + 1));
    expect(f.stage.dead, greaterThan(before));
    expect(f.friends.kills, greaterThan(0));
    expect(errors, isEmpty);
  }, skip: noHorde);

  test('the player gets the goal and the way to each of them', () {
    final g = inHorde(), f = fightOf(g)!;
    final screen = FightHud();
    Object? hud(String item, String key) {
      within(g, () => screen.show(f, g.clock));
      return screen.model.get(fightScreenName, item, key);
    }

    waits(g, 0.5);
    expect(f.hints.now, 'friends');
    for (final n in ['friend1', 'friend2', 'friend3']) {
      expect(hud(n, 'shown'), isNotNull, reason: n);
      expect((hud(n, 'way') == null) != (hud(n, 'right') == null), isTrue);
    }
    // The first one is the one before the middle, and one who is free has none.
    final p = f.friends.all[1];
    f.follow.yaw = math.atan2(p.x - f.x, p.z - f.z);
    waits(g, 0.2);
    expect(hud('friend2', 'right'), isNotNull);
    for (var i = 0; i < 60; i++) {
      hud('friend2', 'shown');
      g.tick(1 / 60);
    }
    final strong = [
      for (final n in ['friend1', 'friend2', 'friend3'])
        if (hud(n, 'way') == null) hud(n, 'shown'),
    ];
    expect(strong.where((s) => s == 1), hasLength(1));
    expect(strong.where((s) => s != 1), everyElement(closeTo(0.47, 1e-9)));
    f.feet.place(p.x, f.y, p.z + 4);
    waits(g, 0.7);
    expect(f.did, contains('friends'));
    final q = f.friends.all[0];
    for (final o in [...q.ring]) {
      within(g, () => stateOf(g).blasted(o, 9));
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
        within(g, () => stateOf(g).blasted(o, 9));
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
      within(g, () => stateOf(g).blasted(o, 9));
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

  for (final level in ['Easy', 'Normal', 'Hard']) {
    test('no friend only stands there on $level', () {
      mods(on: true, difficulty: level);
      final g = night();
      boot(g);
      while (fightOf(g) == null && g.clock < 30) {
        play(g);
      }
      final idle = <Friend, double>{}, was = <Friend, (double, double)>{};
      final health = symbolOfLua('Health - Current');
      var longest = 0.0, who = '';
      while (fightOf(g) != null && g.clock < 130) {
        play(g);
        final f = fightOf(g);
        if (f == null) break;
        if (f.hearts < 5) g.propsOf(f.player.live).set(health, 10.0);
        for (final p in f.friends.all) {
          final (x, z) = was[p] ?? (p.x, p.z);
          was[p] = (p.x, p.z);
          final way = math.sqrt((p.x - x) * (p.x - x) + (p.z - z) * (p.z - z));
          final acts =
              way > 0.3 * g.dt || p.isBusy || (p.stunt?.holds ?? false);
          final now = idle[p] = acts ? 0 : (idle[p] ?? 0) + g.dt;
          if (now <= longest) continue;
          longest = now;
          who =
              '${p.agent?.name} ${p.state.name} with ${p.ring.length} around, '
              'goal ${p.goal?.agent.name}, at ${g.clock}';
        }
      }
      expect(longest, inInclusiveRange(0.5, 2.5), reason: who);
    }, skip: noHorde);
  }

  test('those in need help themselves when the fight takes long', () {
    final g = inHorde(), f = fightOf(g)!, all = f.friends.all;
    final from = f.values.friends.helpsFrom;
    final health = symbolOfLua('Health - Current');
    int held() => [for (final p in all) p.ring.length].reduce((a, b) => a + b);
    // Nobody strikes the ring, and Jesse is safe.
    void rests(double seconds) {
      for (var i = 0; i < seconds * 60; i++) {
        if (f.hearts < 5) g.propsOf(f.player.live).set(health, 10.0);
        g.tick(1 / 60);
      }
    }

    rests(2);
    expect(held(), 13);
    rests(from - 3);
    // A creeper can take some of them along.
    final had = held();
    expect(had, inInclusiveRange(10, 13));
    // One after another falls, not all of them at once.
    rests(8);
    expect(held(), inInclusiveRange(had - 7, had - 2));
    expect(f.stage.inNeed, inInclusiveRange(2, 3));
    rests(25);
    expect((held(), f.stage.inNeed), (0, 0));
    expect(errors, isEmpty);
  }, skip: noHorde);

  test('one who fell gets up again, and its enemies turn to the player', () {
    final g = inHorde(), f = fightOf(g)!, p = f.friends.all.first;
    waits(g, 1);
    for (final o in [...p.ring]) {
      within(g, () => stateOf(g).blasted(o, 9));
    }
    waits(g, 3);
    p.health = 1;
    waits(g, 3);
    within(g, () => p.reached(f.foes.firstWhere((o) => o.alive)));
    expect(p.state, FriendState.down);
    waits(g, 1);
    expect(f.foes.where((o) => identical(o.target, p)), isEmpty);
    waits(g, 8);
    expect(p.state, FriendState.fights);
    expect(p.health, greaterThan(3));
    expect(errors, isEmpty);
  }, skip: noHorde);

  test('a snapshot goes on in the same way in each part of the rescue', () {
    final a = inHorde(), f = fightOf(a)!, reg = gameSnapRegistry();
    List<Object?> state(GameSession g) {
      final f = fightOf(g)!;
      return [
        for (final p in f.friends.all) ...[p.x, p.z, p.state, p.ring.length],
        for (final p in f.friends.all) ...[p.isBusy, p.health, p.goal?.x],
        f.friends.kills,
        f.stage.inNeed,
        f.stage.freedFor,
        f.enemies.rush,
        f.enemies.waves.open,
        f.hearts,
        for (final o in f.foes) ...[o.x, o.z, o.alive, o.target == null],
      ];
    }

    /// Restores [a] into a new session, in which the same happens.
    void goesOn(String part) {
      final b = night()..readSnapshot(reg, a.writeSnapshot(reg));
      for (var i = 0; i < 150; i++) {
        a.tick(1 / 60);
        b.tick(1 / 60);
        expect(state(b), state(a), reason: '$part $i');
      }
      for (final p in fightOf(b)!.friends.all) {
        expect(isShown(b, p.agent!), isTrue, reason: part);
      }
    }

    waits(a, 5);
    goesOn('all in need');
    final [p, q, r] = f.friends.all;
    for (final o in [...p.ring]) {
      within(a, () => stateOf(a).blasted(o, 9));
    }
    waits(a, 2.5);
    expect(p.state, FriendState.fights);
    // One who lies there, beside those in need.
    p.health = 1;
    waits(a, 2.5);
    within(a, () => p.reached(f.foes.firstWhere((o) => o.alive)));
    waits(a, 0.5);
    expect(p.state, FriendState.down);
    goesOn('one is free and fell');
    for (final o in [...q.ring, ...r.ring]) {
      within(a, () => stateOf(a).blasted(o, 9));
    }
    waits(a, 5);
    expect(f.enemies.rush, greaterThan(5));
    goesOn('the push');
    expect(errors, isEmpty);
  }, skip: noHorde);

  test('a lost fight begins anew with all of them in need', () {
    mods(on: true);
    final g = night();
    boot(g, atFight: false);
    var was = false;
    void hold(int key, bool on) {
      if (on != was) g.post(InputEvent(key, on ? 0 : 1));
      was = on;
      g.tick(1 / 60);
    }

    // The prompts behind the tree and the way around it.
    while (fightOf(g) == null && g.clock < 60) {
      final prompt = g.clock > 28 && g.clock < 33;
      hold(0x44, g.clock > 36 || prompt && (g.clock * 5).floor().isEven);
    }
    hold(0x44, false);
    final f = fightOf(g)!;
    waits(g, 1);
    for (final o in [...f.friends.all.first.ring]) {
      within(g, () => stateOf(g).blasted(o, 9));
    }
    waits(g, 3);
    expect(f.stage.inNeed, 2);
    final health = symbolOfLua('Health - Current');
    g.propsOf(f.player.live).set(health, 0.1);
    while (fightOf(g) != null && g.clock < 120) {
      final had = g.propsOf(f.player.live).get(health)?.value;
      if (had is num && had > 0.1) g.propsOf(f.player.live).set(health, 0.1);
      g.tick(1 / 60);
    }
    // The scene of the loss, the game's page for it and the way back.
    final lost = g.clock;
    while (fightOf(g) == null && g.clock < lost + 30) {
      hold(0x0d, g.clock > lost + 6 && (g.clock * 2).floor().isEven);
    }
    final again = fightOf(g)!;
    waits(g, 1);
    expect(again.friends.inNeed, 3);
    for (final p in again.friends.all) {
      expect(p.ring.length, p.size);
      expect(isShown(g, p.agent!), isTrue);
      expect(way(p, p.values.at[0], p.values.at[1]), lessThan(3));
    }
    expect(errors, isEmpty);
  }, skip: noHorde);
}
