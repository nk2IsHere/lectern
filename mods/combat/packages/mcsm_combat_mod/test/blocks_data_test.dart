@Tags(['slicedata'])
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'boxes.dart';
import 'calls.dart';
import 'game_side.dart';
import 'horde.dart';

final _value = symbolOfLua('Render Light Map Color');
final _groups = symbolOfLua('Render Lighting Groups');

/// The blocks of the player in the horde of Ep105.
void main() {
  setUpAll(registerHorde);
  setUp(errors.clear);

  /// Goes on for [seconds] with the held [keys]. The enemies stay away.
  void waits(GameSession g, double seconds, [List<int> keys = const []]) {
    g.controls.keysDown
      ..clear()
      ..addAll(keys);
    for (var i = 0; i < (seconds * 60).round(); i++) {
      final f = fightOf(g)!;
      for (final o in f.foes) {
        if (o.alive && o.fromPlayer < 9) {
          o
            ..feet.place(f.x + 14, o.y, f.z + 14)
            ..writeIn(g);
        }
      }
      g.tick(1 / 60);
    }
    g.controls.keysDown.clear();
  }

  const use = 2, jump = 0x20, sword = 0x31, blocks = 0x33;

  List<(int, int, int)> cells(Fight f) => [
    for (final b in f.blocks.all) (b.bx, b.by, b.bz),
  ];

  /// Takes the blocks into the hand.
  Fight taken(GameSession g) {
    waits(g, 1);
    waits(g, 2 / 60, [blocks]);
    waits(g, 0.3);
    return fightOf(g)!;
  }

  /// Turns the look down to [tilt] by the mouse.
  void looks(GameSession g, double tilt) {
    final f = fightOf(g)!;
    for (var i = 0; i < 120 && (f.follow.tilt - tilt).abs() > 0.01; i++) {
      final way = (tilt - f.follow.tilt).clamp(-0.05, 0.05);
      g.controls.hostCursor = (x: 0.5, y: 0.5 + way / 2);
      waits(g, 1 / 60);
    }
    g.controls.hostCursor = (x: 0.5, y: 0.5);
    waits(g, 0.2);
    expect(f.follow.tilt, closeTo(tilt, 0.05));
  }

  test(
    'the blocks are a thing in the hand, and the sword is one press away',
    () {
      final g = inHorde();
      final f = taken(g), h = f.hands;
      GameAgent? held() => f.player.scene.agents
          .where((a) => a.name.contains('held'))
          .firstOrNull;
      final blade = within(g, () => f.attack.weapon)!;
      expect((h.slot, isShown(g, blade)), (Hands.building, false));
      expect(isShown(g, g.handle(held()!)), isTrue);
      expect(f.blocks.aims, isTrue, reason: 'the outline without a button');
      // No shield with them.
      f.blocks.left = 0;
      waits(g, 2 / 60);
      expect((h.slot, isShown(g, blade)), (Hands.sword, true));
      f.blocks.left = 3;
      waits(g, 2 / 60, [blocks]);
      expect(h.slot, Hands.building);
      // The press of a swing takes the sword and swings.
      g.post(InputEvent(0x1080, 0, x: 0.5, y: 0.5));
      waits(g, 2 / 60);
      expect((h.slot, f.attack.plays), (Hands.sword, true));
      expect((isShown(g, blade), isShown(g, g.handle(held()!))), (true, false));
      waits(g, 1);
      // The wheel goes through all that is there, on and back.
      void wheel(int code) {
        g.post(InputEvent(code, 1, x: 0.5, y: 0.5));
        waits(g, 1 / 60);
      }

      wheel(FightKeys.wheelDown);
      expect(h.slot, Hands.building);
      wheel(FightKeys.wheelDown);
      expect(h.slot, Hands.sword);
      wheel(FightKeys.wheelUp);
      expect(h.slot, Hands.building);
      waits(g, 2 / 60, [sword]);
      expect(h.slot, Hands.sword);
      expect(errors, isEmpty);
    },
    skip: noHorde,
  );

  test('a press puts one block before the player, which stops him', () {
    final g = inHorde(), f = taken(g);
    final had = f.blocks.left, x = f.x, z = f.z;
    // The outline of its place is not behind the player, and what is there is
    // hidden.
    final space = f.blocks.space!, eye = f.follow;
    int seen(double px, double py, double pz) =>
        OutlineSight().of(f, space.grid, px, py, pz, px, py + 1, pz);
    final bx = space.xOf(f.blocks.tx) + 0.5, bz = space.zOf(f.blocks.tz) + 0.5;
    expect(seen(bx, f.y, bz), 0xff);
    expect(seen(x + (x - eye.x) * 0.3, f.y, z + (z - eye.z) * 0.3), 0);
    expect(had, f.values.blocks.count);
    // One that is let go in time puts no second one.
    waits(g, 0.3, [use]);
    waits(g, 0.5);
    expect((f.blocks.left, f.blocks.all.length), (had - 1, 1));
    final b = f.blocks.all.single, s = f.blocks.space!;
    final at = b.agent.world.$1;
    expect(isShown(g, b.agent), isTrue);
    expect(at.x, closeTo(s.xOf(b.bx) + 0.5, 1e-4));
    // The mesh of this place stands on its origin.
    expect(at.y, closeTo(f.y, 0.1));
    final dx = at.x - x, dz = at.z - z, far = math.sqrt(dx * dx + dz * dz);
    expect(far, inInclusiveRange(1.7, 3.3));
    // It is on the line through the middle of the frame, which goes beside the
    // player.
    final c = f.follow, sn = math.sin(c.yaw), cs = math.cos(c.yaw);
    double aside(double px, double pz) => (px - c.x) * cs - (pz - c.z) * sn;
    expect(aside(at.x, at.z).abs(), lessThan(0.71));
    expect(aside(x, z).abs(), greaterThan(0.8));
    // Nobody goes through it, and a look meets it.
    expect(
      f.ground.flight(x, f.y + 0.5, z, at.x, f.y + 0.5, at.z),
      lessThan(1),
    );
    waits(g, 1, [0x57]);
    final d = math.sqrt(math.pow(f.x - at.x, 2) + math.pow(f.z - at.z, 2));
    expect(d, greaterThan(0.7));
    expect(errors, isEmpty);
  }, skip: noHorde);

  test('a block has the baked light of the ground under it', () {
    final g = inHorde(), f = taken(g), s = f.blocks.space!;
    waits(g, 2 / 60, [use]);
    final b = f.blocks.all.single, light = Float64List(3);
    expect(s.lightUnder(b.bx, b.by, b.bz, light), isTrue);
    // A light map holds the root of the light.
    final value = g.propsOf(b.agent.live).get(_value)!.value! as List;
    for (var i = 0; i < 3; i++) {
      final v = (value[i] as num).toDouble();
      expect(v * v, closeTo(light[i], 1e-9));
    }
    // The moonlight there is blue and weak, as in the map of that ground.
    expect(light[0], inInclusiveRange(0.08, 0.35));
    expect(light[2], greaterThan(light[0] * 1.3));
    // One on top of it has the same.
    expect(s.lightUnder(b.bx, b.by + 1, b.bz, Float64List(3)), isTrue);
    // It has left the lights of the figures for the group of the scene.
    expect(g.propsOf(b.agent.live).get(_groups)!.value, {r'$map': isEmpty});
    expect(errors, isEmpty);
  }, skip: noHorde);

  test('the held button goes on with a wall, also while the player turns', () {
    final g = inHorde(), f = taken(g), had = f.blocks.left;
    waits(g, 0.4, [use]);
    expect(f.blocks.all.length, 2);
    for (var i = 0; i < 40; i++) {
      g.controls.hostCursor = (x: 0.51, y: 0.5);
      waits(g, 1 / 60, [use]);
    }
    final all = cells(f);
    expect(all.length, inInclusiveRange(4, 6));
    expect({for (final c in all) c.$2}, hasLength(2));
    final xs = {for (final c in all) c.$1}, zs = {for (final c in all) c.$3};
    expect(math.min(xs.length, zs.length), 1);
    waits(g, 3, [use]);
    expect((f.blocks.left, f.blocks.all.length), (0, had));
    // After the last one the sword is back. The button is still that of the block.
    expect(f.hands.slot, Hands.sword);
    expect(f.hands.raised, 0);
    waits(g, 0.1);
    waits(g, 0.4, [use]);
    expect(f.hands.raised, 1);
    expect(errors, isEmpty);
  }, skip: noHorde);

  test('a look at a near place puts the block there', () {
    final g = inHorde(), f = taken(g), s = f.blocks.space!;
    looks(g, 0.75);
    double far(Block b) {
      final dx = s.xOf(b.bx) + 0.5 - f.x, dz = s.zOf(b.bz) + 0.5 - f.z;
      return math.sqrt(dx * dx + dz * dz);
    }

    // The middle of the frame meets the ground this far from the player.
    final c = f.follow, way = (c.y - f.y) / math.tan(c.tilt);
    final px = c.x + math.sin(c.yaw) * way, pz = c.z + math.cos(c.yaw) * way;
    expect((f.blocks.tx, f.blocks.tz), (s.blockX(px), s.blockZ(pz)));
    waits(g, 2 / 60, [use]);
    expect(
      (s.blockX(px), s.blockZ(pz)),
      (f.blocks.all.single.bx, f.blocks.all.single.bz),
    );
    expect(far(f.blocks.all.single), lessThan(4.6));
    // The side of a block that is looked at has the next one.
    waits(g, 0.2);
    waits(g, 2 / 60, [use]);
    final [one, two] = cells(f);
    expect((one.$1 - two.$1).abs() + (one.$3 - two.$3).abs(), 1);
    expect(one.$2, two.$2);
    // Held on one place it can go up there, but no block comes at its side.
    within(g, () => f.blocks.blast(f.x, f.y, f.z, 60));
    f.blocks.left = 8;
    waits(g, 0.2);
    waits(g, 1.5, [use]);
    expect({for (final b in f.blocks.all) (b.bx, b.bz)}, hasLength(1));
    expect(errors, isEmpty);
  }, skip: noHorde);

  test('in a jump the block comes under the feet', () {
    final g = inHorde(), f = taken(g), y = f.y;
    for (var n = 1; n <= 3; n++) {
      waits(g, 2 / 60, [jump]);
      waits(g, 2 / 60, [use]);
      waits(g, 0.9);
      expect(f.blocks.all, hasLength(n));
      expect(f.feet.inAir, isFalse);
      expect(f.y, closeTo(y + n, 0.1));
    }
    // A blast at the foot of it sends the player down.
    within(g, () => f.blocks.blast(f.x + 1.5, y, f.z, 2.5));
    waits(g, 1.2);
    expect(f.blocks.all, isEmpty);
    expect(f.y, closeTo(y, 0.05));
    expect(errors, isEmpty);
  }, skip: noHorde);

  /// Jesse stands on a pillar of [n] blocks.
  void stands(GameSession g, int n) {
    taken(g);
    for (var i = 0; i < n; i++) {
      waits(g, 2 / 60, [jump]);
      waits(g, 2 / 60, [use]);
      waits(g, 0.9);
    }
    expect(fightOf(g)!.blocks.all, hasLength(n));
  }

  test('enemies without a way to a pillar break it from below', () {
    final g = inHorde(), f = fightOf(g)!, y = f.y;
    stands(g, 3);
    var breakers = 0, cracks = 0;
    final heights = <int>{};
    for (var i = 0; i < 60 * 40 && f.y > y + 0.1; i++) {
      f.did.add('build');
      if (f.hearts < 5) {
        g.propsOf(f.player.live).set(symbolOfLua('Health - Current'), 10.0);
      }
      g.tick(1 / 60);
      heights.add(f.blocks.all.length);
      breakers = math.max(
        breakers,
        f.foes.where((o) => o.alive && o.target is Breach).length,
      );
      for (final b in f.blocks.all) {
        if (b.crack case final a? when isShown(g, a)) cracks++;
      }
    }
    // From the last one a blow throws the player down.
    expect(heights, containsAll([3, 2, 1]));
    expect((breakers, cracks > 60), (3, true));
    for (var i = 0; i < 40; i++) {
      g.tick(1 / 60);
    }
    expect(f.foes.where((o) => o.alive && o.target is Breach), isEmpty);
    expect(errors, isEmpty);
  }, skip: noHorde);

  test(
    'a hand from the ground gets to the legs of the player on one block',
    () {
      final g = inHorde(), f = fightOf(g)!, y = f.y;
      stands(g, 1);
      final gaps = <double>[], began = g.clock;
      var first = double.nan, hearts = f.hearts;
      for (var i = 0; i < 60 * 20; i++) {
        final from = f.y;
        g.tick(1 / 60);
        if (f.hearts < hearts) {
          if (first.isNaN) first = g.clock - began;
          final body = [
            ...boxesOf(g, f.player.live),
            ...legsOf(g, f.player.live),
          ];
          final near = [
            for (final o in f.foes)
              if (o.striking >= 0 && o.away < 2.5)
                gapOf(armsOf(g, o.agent.live, size: o.values.size), body),
          ]..sort();
          if (from > y + 0.5) gaps.add(near.first);
        }
        hearts = f.hearts;
      }
      printOnFailure('first $first, gaps $gaps, hearts $hearts');
      expect(first, lessThan(6));
      expect(gaps, isNotEmpty);
      expect(gaps, everyElement(lessThan(0.15)));
      expect(errors, isEmpty);
    },
    skip: noHorde,
  );

  test('nobody on the ground gets to the player on two blocks', () {
    final g = inHorde(), f = fightOf(g)!, y = f.y;
    stands(g, 2);
    final hearts = f.hearts;
    var on = 0, near = 0;
    while (f.y > y + 1.9 && on < 60 * 20) {
      on++;
      g.tick(1 / 60);
      // Those at the foot strike at the blocks or wait. Both count.
      if (f.foes.where((o) => o.alive && o.fromPlayer < 1.8).length > 1) near++;
      if (f.y > y + 1.9) expect(f.hearts, hearts);
    }
    expect((on > 120, near > 60), (true, true), reason: '$on $near');
    expect(errors, isEmpty);
  }, skip: noHorde);

  test('the step of a swing stops at the edge of a block, a walk does not', () {
    final g = inHorde(), f = fightOf(g)!, y = f.y;
    stands(g, 1);
    waits(g, 2 / 60, [sword]);
    final x = f.x, z = f.z;
    var went = 0.0, swings = 0;
    for (var i = 0; i < 300; i++) {
      // One stands before the block in the middle of the look.
      final to = f.follow.yaw, o = f.foes.firstWhere((o) => o.alive);
      for (final (n, e) in f.foes.indexed) {
        final r = identical(e, o) ? 2.6 : 20.0 + n;
        e
          ..feet.place(x + math.sin(to) * r, y, z + math.cos(to) * r)
          ..writeIn(g);
      }
      if (i % 60 == 0) click(g);
      g.tick(1 / 60);
      if (f.attack.steps) swings++;
      went = math.max(went, (f.x - x).abs() + (f.z - z).abs());
      expect(f.y, closeTo(y + 1, 0.06), reason: '$i');
    }
    expect((went > 0.3, went < 0.85, swings > 0), (true, true, true));
    for (var i = 0; i < 60; i++) {
      waits(g, 1 / 60, [0x57]);
    }
    expect(f.y, closeTo(y, 0.1));
    expect(errors, isEmpty);
  }, skip: noHorde);

  test('a snapshot has the blocks, and the space without them is whole', () {
    final a = inHorde(), f = taken(a), reg = gameSnapRegistry();
    waits(a, 0.7, [use]);
    waits(a, 0.1);
    final b = night()..readSnapshot(reg, a.writeSnapshot(reg));
    List<Object?> state(GameSession g) {
      final f = fightOf(g)!;
      return [
        f.x, f.y, f.z, f.blocks.left, ...cells(f), //
        for (final o in f.foes) ...[o.x, o.z, o.striking],
      ];
    }

    for (var i = 0; i < 240; i++) {
      for (final g in [a, b]) {
        g.controls.keysDown
          ..clear()
          ..addAll([if (i > 60 && i < 75) use, if (i > 90) 0x57]);
        g.tick(1 / 60);
      }
      expect(state(b), state(a), reason: '$i');
    }
    for (final o in fightOf(b)!.blocks.all) {
      expect(isShown(b, o.agent), isTrue);
    }
    within(a, () => f.blocks.blast(f.x, f.y, f.z, 60));
    expect((f.blocks.all.length, f.blocks.space!.count), (0, 0));
    expect(errors, isEmpty);
  }, skip: noHorde);
}
