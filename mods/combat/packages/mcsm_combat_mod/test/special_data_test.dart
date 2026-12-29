@Tags(['slicedata'])
library;

import 'dart:math' as math;

import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'horde.dart';

/// The enemies of the mod's own kinds, before the fortress of Ep105.
void main() {
  final skip = noHorde;
  setUpAll(registerHorde);
  setUp(errors.clear);

  /// One frame in which [one] stands [away] in front of the look and the others
  /// far away.
  void frame(GameSession g, {Foe? one, double away = 2}) {
    final f = fightOf(g)!, to = f.follow.yaw;
    for (final (i, o) in f.foes.indexed) {
      if (!o.alive) continue;
      if (identical(o, one)) {
        o.feet.place(f.x + math.sin(to) * away, f.y, f.z + math.cos(to) * away);
      } else {
        o
          ..feet.place(f.x + 25 + i, f.y, f.z)
          ..pause = 3;
      }
      o.write();
    }
    g.tick(1 / 60);
  }

  /// Lets one of [kind] come and waits until it is there.
  Foe comes(GameSession g, String kind, double health) {
    final f = fightOf(g)!;
    f.tells.comes(kind, f.x, f.y, f.z - 9, health: health);
    for (var i = 0; i < 6; i++) {
      frame(g);
    }
    return f.foes.lastWhere((o) => identical(o.values, f.values.foes[kind]));
  }

  bool meshShown(GameSession g, GameAgent a, String mesh) =>
      g.propsOf(a).get(symbolOfLua('Mesh $mesh - Visible'))?.value != false;

  test('a blade bounces off an armour until a hit from above breaks it', () {
    final g = inHorde(), f = fightOf(g)!;
    for (var i = 0; i < 60; i++) {
      frame(g);
    }
    final o = comes(g, 'ArmouredZombie', 4), a = o.armour!;
    expect(f.foes, hasLength(greaterThan(20)));
    final parts = [
      for (final c in o.agent.children)
        if (c.name.startsWith('freeCombat_suit')) c,
    ]..sort((p, q) => p.name.length - q.name.length);
    expect(parts, hasLength(2));
    final [suit, helmet] = parts;
    expect(a.isWhole, isTrue);
    expect(isShown(g, suit), isTrue);
    expect(
      g
          .propsOf(suit)
          .get(symbolOfLua('Render Share Skeleton With Agent'))!
          .value,
      o.agent.name,
    );
    for (final (m, on) in [
      ('skM1_jesse_torso', true),
      ('skM1_jesse_head', false),
      ('skM1_jesse_armLeft', false),
    ]) {
      expect(meshShown(g, suit, m), on, reason: m);
    }
    expect(meshShown(g, o.agent, 'skM1_zombie_torso'), isFalse);
    expect(meshShown(g, o.agent, 'skM1_zombie_head'), isTrue);

    // The model of this episode has no helmet, which is a thing on the head. Its
    // mesh is around the head of the model, 1.5 to 2 units over the ground.
    expect(isShown(g, helmet), isTrue);
    final mesh = g.propsOf(helmet).get(symbolOfLua('D3D Mesh'))!.value;
    expect('$mesh', contains('skM1_jesse_helmetIvor'));
    final (at, turn) = helmet.world;
    final middle = turn.rotate(const Vec(0, 1.79, 0));
    expect(at.x + middle.x, closeTo(o.x, 0.25));
    expect(at.y + middle.y, closeTo(o.y + 1.75, 0.15));
    expect(at.z + middle.z, closeTo(o.z, 0.25));

    /// One whole swing at it, in a jump or not.
    void swing({bool jump = false}) {
      while (f.attack.sword.ready < 1 || o.noHarm > 0) {
        o.pause = 3;
        frame(g, one: o, away: 1.6);
      }
      if (jump) {
        g.controls.keysDown.add(0x20);
        for (var i = 0; i < 16; i++) {
          frame(g, one: o, away: 1.6);
        }
        g.controls.keysDown.clear();
      }
      click(g);
      for (var i = 0; i < 30; i++) {
        o.pause = 3;
        frame(g, one: o, away: 1.6);
      }
    }

    for (var i = 0; i < 3; i++) {
      swing();
    }
    expect((o.health, a.isWhole, f.criticals), (4, true, 0));
    expect(f.hints.now, 'armour');
    swing(jump: true);
    expect(f.criticals, 1);
    expect((o.alive, a.isWhole), (true, false));
    expect(o.health, lessThan(4));
    expect(isShown(g, suit) || isShown(g, helmet), isFalse);
    expect(meshShown(g, o.agent, 'skM1_zombie_torso'), isTrue);
    final shards = [
      for (final p in f.player.scene.agents)
        if (p.name.contains('shard') && isShown(g, p)) p,
    ];
    expect(shards, hasLength(10));
    swing();
    expect(o.alive, isFalse);
    expect(errors, isEmpty);
  }, skip: skip);

  test('a small one stands before it leaps, and a dodge lets it pass', () {
    final g = inHorde(), f = fightOf(g)!;
    for (var i = 0; i < 60; i++) {
      frame(g);
    }
    final o = comes(g, 'SmallZombie', 2);
    expect(
      g.propsOf(o.agent).get(symbolOfLua('Render Global Scale'))!.value,
      closeTo(0.56, 1e-6),
    );
    final kHearts = symbolOfLua('Health - Current');
    double hearts() =>
        (g.propsOf(f.player).get(kHearts)!.value as num).toDouble();

    /// Lets it attack from 4.4 m before Jesse, who does [each] frame something.
    /// Returns the way that it stood and the way of its leap.
    (double, double) attack(void Function(double left) each) {
      do {
        frame(g, one: o, away: 4.4);
        o.pause = 3;
      } while (f.sinceHurt < 1.5 || o.striking >= 0 || o.stagger > 0);
      o
        ..pause = 0
        ..takeTurn(f.eyes);
      for (var i = 0; i < 120 && o.striking < 0; i++) {
        g.tick(1 / 60);
      }
      expect(o.striking, greaterThanOrEqualTo(0));
      var x = o.x, z = o.z, stood = 0.0, way = 0.0;
      while (o.striking >= 0) {
        each(o.landsIn);
        for (final p in f.foes) {
          if (!identical(p, o)) p.pause = 3;
        }
        g.tick(1 / 60);
        final went = math.sqrt(math.pow(o.x - x, 2) + math.pow(o.z - z, 2));
        o.striking < o.values.waits && o.striking >= 0
            ? stood += went
            : way += went;
        x = o.x;
        z = o.z;
      }
      return (stood, way);
    }

    final had = hearts();
    final (stood, way) = attack((_) {});
    expect(stood, lessThan(0.5));
    expect(way, greaterThan(2.5));
    expect(hearts(), lessThan(had));
    // A dodge to the side as it leaves the ground.
    final left = hearts(), dodges = f.dodge.count;
    attack((to) {
      final now = to >= 0 && to < 0.08 && f.dodge.count == dodges;
      final keys = g.controls.keysDown;
      now ? keys.addAll([0x41, 0x43]) : keys.clear();
    });
    expect(f.dodge.count, dodges + 1);
    expect(hearts(), greaterThanOrEqualTo(left));
    expect(errors, isEmpty);
  }, skip: skip);

  test(
    'an archer draws, its arrow flies to Jesse, and a parry sends it back',
    () {
      final g = inHorde(), f = fightOf(g)!;
      for (var i = 0; i < 60; i++) {
        frame(g);
      }
      final o = comes(g, 'SkeletonSpawn', 3);
      expect(o.values.manner, Manner.shoot);
      final things = [
        for (final c in o.agent.children)
          if (c.name.contains('_thing')) c,
      ];
      expect(things, hasLength(2));
      expect(things.every((c) => isShown(g, c)), isTrue);
      final arrow = things.singleWhere((c) => c.name.endsWith('2'));

      /// Lets it shoot from 9 m before Jesse, who does [each] frame something.
      void shot(void Function(Arrow? flies) each) {
        for (var i = 0; i < 90 || o.striking >= 0; i++) {
          frame(g, one: o, away: 9);
          o.pause = 3;
        }
        expect(isShown(g, arrow), isTrue);
        o
          ..pause = 0
          ..takeTurn(f.eyes);
        var flew = false, gone = false;
        for (var i = 0; i < 150; i++) {
          final flies = f.hands.arrows.all
              .where((a) => a.flies && a.harms)
              .firstOrNull;
          each(flies);
          flew |= flies != null;
          gone |= !isShown(g, arrow);
          for (final p in f.foes) {
            if (!identical(p, o)) p.pause = 3;
          }
          g.tick(1 / 60);
        }
        expect((flew, gone), (true, true));
      }

      final kHearts = symbolOfLua('Health - Current');
      double hearts() =>
          (g.propsOf(f.player).get(kHearts)!.value as num).toDouble();
      final had = hearts();
      shot((_) {});
      expect(hearts(), lessThan(had));
      // The guard goes up as the arrow is a tenth of a second away.
      final parries = f.parry.count, health = o.health;
      shot((a) {
        final keys = g.controls.keysDown..clear();
        if (a == null || a.from == null) return;
        final dx = a.x - f.x, dz = a.z - f.z;
        if (math.sqrt(dx * dx + dz * dz) < 3) keys.add(2);
      });
      expect(f.parry.count, parries + 1);
      expect(o.health, lessThan(health));
      // It dies as the others, and its bow goes with it.
      f.tells.blasted(o, 9);
      for (var i = 0; i < 120; i++) {
        frame(g);
      }
      expect(o.alive, isFalse);
      expect(isShown(g, o.agent), isFalse);
      expect(things.any((c) => isShown(g, c)), isFalse);
      expect(errors, isEmpty);
    },
    skip: skip,
  );
}
