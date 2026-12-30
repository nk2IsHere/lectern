@Tags(['slicedata'])
library;

import 'dart:math' as math;

import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'game_side.dart';
import 'street.dart';

/// The dodge and the parry against the zombies in the street of Ep202.
void main() {
  final skip = noStreet;
  setUpAll(registerStreet);
  setUp(errors.clear);

  const back = 0x53, dodge = 0x43, guard = 2;

  /// Stands and turns to the nearest enemy until a blow lands in [left] seconds
  /// or less. Gives the enemy.
  Foe blow(GameSession g, double left) {
    final f = fightOf(g)!;
    for (var i = 0; i < 60 * 60; i++) {
      Foe? near;
      for (final o in f.foes) {
        if (!o.alive) continue;
        if (near == null || o.away < near.away) near = o;
        // One that comes near late in its blow leaves less time.
        final to = Dodge.leftOf(o);
        final comes = to <= left && to > left - 0.06;
        if (o.striking > 0 && comes && o.away < 2.2) return o;
      }
      if (near != null) {
        final way = math.atan2(near.x - f.follow.x, near.z - f.follow.z);
        final turn = wrapAngle(way - f.follow.yaw) * 0.1 / math.pi;
        g.controls.hostCursor = (x: 0.5 - turn.clamp(-0.03, 0.03), y: 0.5);
      }
      g.tick(1 / 60);
      g.controls.hostCursor = (x: 0.5, y: 0.5);
      // The hand does not defend itself in this time.
      if (f.hearts < 6) g.propsOf(f.player.live).set(_hearts, 10.0);
    }
    fail('no enemy attacks');
  }

  /// Holds [keys] for [seconds] and gives the hearts that it cost.
  double holds(GameSession g, List<int> keys, double seconds) {
    final f = fightOf(g)!, had = f.hearts;
    g.controls.keysDown.addAll(keys);
    waits(g, seconds);
    g.controls.keysDown.clear();
    g.tick(1 / 60);
    return had - f.hearts;
  }

  test('a guard that goes up shortly before a blow parries it', () {
    final g = inFight(), f = fightOf(g)!, k = f.values.parry;
    waits(g, 2);
    final foe = blow(g, 0.12), stamina = f.stamina.left;
    expect(holds(g, [guard], 0.4), 0);
    expect((f.parry.count, f.hands.blocks), (1, 0));
    expect(f.stamina.left, greaterThanOrEqualTo(stamina));
    expect(foe.striking, -1, reason: 'the attack is over');
    expect(f.openings.left(foe), inInclusiveRange(0.5, k.opens));
    // The next swing at it is a critical hit, on the ground too.
    final had = foe.health, crits = f.criticals;
    for (var i = 0; i < 30 && f.criticals == crits; i++) {
      final way = math.atan2(foe.x - f.follow.x, foe.z - f.follow.z);
      final turn = wrapAngle(way - f.follow.yaw) * 0.1 / math.pi;
      g.controls.hostCursor = (x: 0.5 - turn.clamp(-0.03, 0.03), y: 0.5);
      if (i == 5) click(g);
      g.tick(1 / 60);
    }
    expect(f.criticals, crits + 1);
    waits(g, 0.05);
    expect(foe.health, lessThan(had));
    expect(f.openings.left(foe), 0);
    expect(errors, isEmpty);
  }, skip: skip);

  test('after a parry nobody begins a blow for a moment', () {
    final g = inFight(), f = fightOf(g)!;
    waits(g, 2);
    blow(g, 0.12);
    // All are near and do not wait.
    void near() {
      for (final (i, o) in f.foes.where((o) => o.alive).indexed) {
        final to = f.follow.yaw + 0.5 * i;
        if (o.isOpen || o.striking >= 0) continue;
        o
          ..feet.place(f.x + math.sin(to) * 2, f.y, f.z + math.cos(to) * 2)
          ..pause = 0
          ..writeIn(g);
      }
    }

    g.controls.keysDown.add(guard);
    for (var i = 0; i < 30 && f.parry.count == 0; i++) {
      g.tick(1 / 60);
    }
    g.controls.keysDown.clear();
    expect(f.parry.count, 1);
    var first = -1.0;
    for (var i = 0; i < 180 && first < 0; i++) {
      near();
      g.tick(1 / 60);
      if (f.foes.any((o) => o.begins)) first = i / 60;
    }
    expect(first, inInclusiveRange(f.setting.breath - 0.1, 3));
    expect(errors, isEmpty);
  }, skip: skip);

  test('one that is up before is a block, and one that comes late is none', () {
    final g = inFight(), f = fightOf(g)!;
    waits(g, 2);
    final foe = blow(g, f.setting.parry + 0.1), stamina = f.stamina.left;
    expect(holds(g, [guard], 0.45), 0);
    expect((f.parry.count, f.hands.blocks), (0, 1));
    expect(f.stamina.left, lessThan(stamina));
    expect(f.openings.left(foe), 0);
    waits(g, 1.5);
    // A button that is held for long is no parry either.
    blow(g, 0.4);
    holds(g, [guard], 1);
    expect(f.parry.count, 0);
  }, skip: skip);

  test('a dodge goes in the direction that is held, without harm', () {
    final g = inFight(), f = fightOf(g)!, k = f.values.dodge;
    waits(g, 2);
    final foe = blow(g, 0.1), stamina = f.stamina.left;
    final x = f.x, z = f.z, yaw = f.follow.yaw;
    g.controls.keysDown.addAll([back, dodge]);
    var least = 100.0;
    for (var i = 0; i < 18; i++) {
      g.tick(1 / 60);
      least = math.min(least, f.stamina.left);
    }
    g.controls.keysDown.clear();
    final dx = f.x - x, dz = f.z - z;
    expect(f.dodge.count, 1);
    // An answer to a blow costs less.
    expect(least, closeTo(stamina - f.values.stamina.answer, 1.5));
    expect(math.sqrt(dx * dx + dz * dz), closeTo(k.moves[2].way, 0.35));
    final way = wrapAngle(math.atan2(dx, dz) - yaw).abs();
    expect(way, greaterThan(math.pi - 0.3), reason: 'backward');
    waits(g, 0.1);
    // The blow went past in the last moment.
    expect(f.openings.left(foe), inInclusiveRange(0.2, k.opens));
    expect(f.sinceHurt, greaterThan(0.4));
    waits(g, 0.5);
    // Its clip has left the body, which looks to the front again.
    expect(f.dodge.share, 0);
    expect(wrapAngle(f.gait.trunk - f.follow.yaw).abs(), lessThan(0.4));
    expect(errors, isEmpty);
  }, skip: skip);

  test('a dodge waits half a second for the next one, and a tired player has '
      'none', () {
    final g = inFight(), f = fightOf(g)!;
    waits(g, 1);
    void press() {
      g.controls.keysDown.add(dodge);
      g.tick(1 / 60);
      g.controls.keysDown.remove(dodge);
      g.tick(1 / 60);
    }

    final stamina = f.stamina.left;
    press();
    expect(f.dodge.count, 1);
    final cost = f.values.stamina.dodge;
    expect(f.stamina.left, closeTo(stamina - cost, 1.5));
    waits(g, 0.2);
    press();
    waits(g, 0.2);
    expect(f.dodge.count, 1, reason: 'too early');
    waits(g, 0.3);
    press();
    expect(f.dodge.count, 2);
    waits(g, 0.6);
    f.stamina.use(100);
    press();
    expect(f.dodge.count, 2);
  }, skip: skip);

  test('the key of the sprint dodges near an enemy and then runs', () {
    final g = inFight(), f = fightOf(g)!;
    waits(g, 1);
    void put(double away) {
      for (final (i, o) in f.foes.where((o) => o.alive).indexed) {
        final to = f.follow.yaw + math.pi + 0.3 * i;
        o
          ..feet.place(
            f.x + math.sin(to) * away,
            f.y,
            f.z + math.cos(to) * away,
          )
          ..writeIn(g);
      }
      g.tick(1 / 60);
    }

    const shift = 0x10, w = 0x57;
    // Far from all of them it only runs.
    put(12);
    g.controls.keysDown.addAll([w, shift]);
    waits(g, 0.4);
    expect((f.dodge.count, f.sprinting), (0, true));
    // One comes near, and the key that is held does nothing new.
    put(4);
    waits(g, 0.3);
    expect((f.dodge.count, f.sprinting), (0, true));
    g.controls.keysDown.remove(shift);
    waits(g, 0.2);
    put(4);
    g.controls.keysDown.add(shift);
    g.tick(1 / 60);
    expect((f.dodge.count, f.dodge.moves), (1, true), reason: 'at once');
    var slowest = 100.0;
    for (var i = 0; i < 30; i++) {
      g.tick(1 / 60);
      final v = math.sqrt(f.vx * f.vx + f.vz * f.vz);
      if (!f.dodge.moves) slowest = math.min(slowest, v);
    }
    expect((f.dodge.count, f.sprinting), (1, true), reason: 'one press');
    expect(slowest, greaterThan(f.values.steps.walk), reason: 'without a stop');
    // Without a way it goes back.
    g.controls.keysDown.clear();
    waits(g, 0.6);
    put(4);
    final x = f.x, z = f.z;
    g.controls.keysDown.add(shift);
    waits(g, 0.3);
    final yaw = f.follow.yaw;
    final way = (f.x - x) * math.sin(yaw) + (f.z - z) * math.cos(yaw);
    expect((f.dodge.count, way < -1.5), (2, true));
  }, skip: skip);

  test('a snapshot in a dodge and after a parry plays on as the fight', () {
    final g = inFight(), reg = gameSnapRegistry();
    waits(g, 2);
    blow(g, 0.12);
    holds(g, [guard], 0.15);
    expect(fightOf(g)!.parry.count, 1);
    g.controls.keysDown.addAll([0x41, dodge]);
    waits(g, 0.1);
    final b = street()..readSnapshot(reg, g.writeSnapshot(reg));
    b.controls.keysDown.addAll(g.controls.keysDown);
    for (var i = 0; i < 90; i++) {
      g.tick(1 / 60);
      b.tick(1 / 60);
      final f = fightOf(g)!, o = fightOf(b)!;
      expect(
        (o.x, o.z, o.dodge.share, o.openings.left(o.foes.first), o.hearts),
        (f.x, f.z, f.dodge.share, f.openings.left(f.foes.first), f.hearts),
      );
    }
  }, skip: skip);
}

final _hearts = symbolOfLua('Health - Current');
