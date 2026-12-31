@Tags(['slicedata'])
library;

import 'dart:math' as math;

import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'game_side.dart';
import 'horde.dart';

/// Bodies beside the blocks of the player. Nobody is pushed off a block or away
/// from a wall by those whom the block keeps off.
void main() {
  setUpAll(registerHorde);
  setUp(errors.clear);

  const use = 2, jump = 0x20, blocks = 0x33;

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

  Fight taken(GameSession g) {
    waits(g, 1);
    waits(g, 2 / 60, [blocks]);
    waits(g, 0.3);
    return fightOf(g)!;
  }

  /// Puts a block beside those that the button put.
  void puts(Fight f, int x, int y, int z) {
    if (!f.blocks.space!.put(x, y, z)) return;
    f.blocks.all.add(Block(x, y, z, f.blocks.all.first.agent, 99));
  }

  List<Foe> crowd(Fight f, int n) => [
    for (final o in f.foes)
      if (o.alive && o.values.manner == Manner.press && o.values.size == 1) o,
  ].take(n).toList();

  test('those at the foot of one block do not push the player off it', () {
    final g = inHorde(), f = taken(g), low = f.y;
    waits(g, 2 / 60, [jump]);
    waits(g, 2 / 60, [use]);
    waits(g, 0.9);
    final b = f.blocks.all.single, s = f.blocks.space!;
    expect(f.y, closeTo(low + 1, 0.1));
    // One stands on each side in a gap from which it cannot go back.
    const sides = [(1, 0), (-1, 0), (0, 1), (0, -1)];
    for (final (dx, dz) in sides) {
      puts(f, b.bx + 2 * dx, b.by, b.bz + 2 * dz);
      puts(f, b.bx + 2 * dx, b.by + 1, b.bz + 2 * dz);
    }
    final cx = s.xOf(b.bx) + 0.5, cz = s.zOf(b.bz) + 0.5;
    f.feet.place(cx + 0.3, f.y, cz);
    final all = crowd(f, 4), x = f.x, z = f.z, had = f.hearts;
    var moved = 0.0, held = 0;
    for (var i = 0; i < 180; i++) {
      // The others stay away, as a blow would throw the player off.
      for (final (n, o) in f.foes.indexed) {
        if (o.alive && !all.contains(o)) o.feet.place(cx + 20 + n, low, cz);
      }
      for (final (i, o) in all.indexed) {
        final (dx, dz) = sides[i];
        o
          ..pause = 9
          ..feet.place(cx + 1.19 * dx, low, cz + 1.19 * dz);
      }
      g.tick(1 / 60);
      held += all.where((o) => !o.feet.free).length;
      moved = math.max(moved, (f.x - x).abs() + (f.z - z).abs());
    }
    expect(held, greaterThan(0));
    expect(f.hearts, had, reason: 'no blow in this test');
    expect(moved, lessThan(0.01));
    expect(f.y, closeTo(low + 1, 0.1));
    expect(errors, isEmpty);
  }, skip: noHorde);

  test('those who break a wall do not push the player away from it', () {
    final g = inHorde(), f = taken(g), low = f.y;
    waits(g, 2 / 60, [use]);
    final s = f.blocks.space!, by = f.blocks.all.first.by;
    // A cell of two blocks high, in which the player stands at one side.
    final bx = s.blockX(f.x), bz = s.blockZ(f.z);
    for (var i = 0; i < 9; i++) {
      if (i == 4) continue;
      puts(f, bx + i % 3 - 1, by, bz + i ~/ 3 - 1);
      puts(f, bx + i % 3 - 1, by + 1, bz + i ~/ 3 - 1);
    }
    final whole = s.count, cx = s.xOf(bx) + 0.5, cz = s.zOf(bz) + 0.5;
    f.feet.place(cx + 0.19, low, cz);
    final x = f.x, z = f.z;
    var moved = 0.0, strikes = 0;
    for (var i = 0; i < 60 * 40 && s.count == whole; i++) {
      f.did.add('build');
      g.tick(1 / 60);
      for (final o in f.foes) {
        if (o.alive && o.fromPlayer < 2.2 && o.striking >= 0) strikes++;
      }
      if (s.count < whole) break;
      moved = math.max(moved, (f.x - x).abs() + (f.z - z).abs());
    }
    expect(strikes, greaterThan(30));
    expect(moved, lessThan(0.02));
    expect(errors, isEmpty);
  }, skip: noHorde);
}
