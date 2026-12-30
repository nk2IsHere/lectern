@Tags(['slicedata'])
library;

import 'dart:math' as math;

import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'horde.dart';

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
            ..write();
        }
      }
      g.tick(1 / 60);
    }
    g.controls.keysDown.clear();
  }

  const build = 0x45, jump = 0x20;

  List<(int, int, int)> cells(Fight f) => [
    for (final b in f.blocks.all) (b.bx, b.by, b.bz),
  ];

  test('a press puts one block before the player, which stops him', () {
    final g = inHorde(), f = fightOf(g)!;
    waits(g, 1);
    final had = f.blocks.left, x = f.x, z = f.z;
    expect(had, f.values.blocks.count);
    waits(g, 2 / 60, [build]);
    waits(g, 0.5);
    expect((f.blocks.left, f.blocks.all.length), (had - 1, 1));
    final b = f.blocks.all.single, s = f.blocks.space!;
    final at = b.agent.world.$1;
    expect(isShown(g, b.agent), isTrue);
    expect(at.x, closeTo(s.xOf(b.bx) + 0.5, 1e-4));
    expect(at.y - 0.5, closeTo(f.y, 0.1));
    final dx = at.x - x, dz = at.z - z, far = math.sqrt(dx * dx + dz * dz);
    expect(far, inInclusiveRange(1, 2.6));
    final way = math.atan2(dx, dz) - f.follow.yaw;
    expect(wrapAngle(way).abs(), lessThan(0.5));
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

  test('the held key goes on with a wall, two blocks high and in one line', () {
    final g = inHorde(), f = fightOf(g)!, had = f.blocks.left;
    waits(g, 1);
    waits(g, 1.1, [build]);
    final all = cells(f);
    expect(all.length, inInclusiveRange(5, 7));
    expect({for (final c in all) c.$2}, hasLength(2));
    final xs = {for (final c in all) c.$1}, zs = {for (final c in all) c.$3};
    expect(math.min(xs.length, zs.length), 1);
    waits(g, 3, [build]);
    expect((f.blocks.left, f.blocks.all.length), (0, had));
    expect(errors, isEmpty);
  }, skip: noHorde);

  test('in a jump the block comes under the feet', () {
    final g = inHorde(), f = fightOf(g)!;
    waits(g, 1);
    final y = f.y;
    for (var n = 1; n <= 3; n++) {
      waits(g, 2 / 60, [jump]);
      waits(g, 2 / 60, [build]);
      waits(g, 0.9);
      expect(f.blocks.all, hasLength(n));
      expect(f.feet.inAir, isFalse);
      expect(f.y, closeTo(y + n, 0.1));
    }
    // A blast at the foot of it sends the player down.
    f.blocks.blast(g, f.x + 1.5, y, f.z, 2.5);
    waits(g, 1.2);
    expect(f.blocks.all, isEmpty);
    expect(f.y, closeTo(y, 0.05));
    expect(errors, isEmpty);
  }, skip: noHorde);

  /// Jesse stands on a pillar of [n] blocks.
  void stands(GameSession g, int n) {
    waits(g, 1);
    for (var i = 0; i < n; i++) {
      waits(g, 2 / 60, [jump]);
      waits(g, 2 / 60, [build]);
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
        g.propsOf(f.player).set(symbolOfLua('Health - Current'), 10.0);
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

  test('a snapshot has the blocks, and the space without them is whole', () {
    final a = inHorde(), f = fightOf(a)!, reg = gameSnapRegistry();
    waits(a, 1);
    waits(a, 0.7, [build]);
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
          ..addAll([if (i > 60 && i < 75) build, if (i > 90) 0x57]);
        g.tick(1 / 60);
      }
      expect(state(b), state(a), reason: '$i');
    }
    for (final o in fightOf(b)!.blocks.all) {
      expect(isShown(b, o.agent), isTrue);
    }
    f.blocks.blast(a, f.x, f.y, f.z, 60);
    expect((f.blocks.all.length, f.blocks.space!.count), (0, 0));
    expect(errors, isEmpty);
  }, skip: noHorde);
}
