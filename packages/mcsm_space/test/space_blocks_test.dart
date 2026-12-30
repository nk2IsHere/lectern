import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_space/mcsm_space.dart';
import 'package:test/test.dart';

import 'made_world.dart';

/// A scene with a wall, a stair, a roof and a pool.
List<SpaceSurface> scene() => [
  box(16, 0, 0, 17, 3, 20),
  box(8, 0, 8, 9, 1, 12),
  box(9, 0, 8, 10, 2, 12),
  box(20, 3, 20, 26, 4, 26),
  sheet(4, 20, 10, 26, 0.3, kind: SpaceKind.water),
];

SceneSpace spaceOf(SpaceGrid g) {
  final f = SpaceFloors.of(g);
  return SceneSpace(
    g,
    f,
    const [spaceWalker],
    [SpaceWays.linksOf(f, g, spaceWalker)],
  );
}

/// The places of the column [c] with their marks and with where their steps lead,
/// without the numbers of the places.
List<Object> column(SpaceFloors f, Int32List links, int c) => [
  for (var p = f.first[c]; p < f.last[c]; p++)
    (
      f.heights[p],
      f.rooms[p],
      f.marks[p],
      [
        for (var d = 0; d < 8; d++)
          links[p * 8 + d] < 0
              ? null
              : (f.columns[links[p * 8 + d]], f.heights[links[p * 8 + d]]),
      ].join(' '),
    ),
];

void main() {
  test('blocks that come and go are as those of the scene', () {
    final base = spaceOf(world(scene()));
    final live = SpaceBlocks(base, most: 12), ways = live.ways();
    final had = base.grid.bricks.length;
    final rng = math.Random(5), there = <(int, int, int)>{};
    ways
      ..aim(24, 0, 10)
      ..work(live.floors.count);
    for (var n = 0; n < 60; n++) {
      final (bx, by, bz) = (
        6 + rng.nextInt(14),
        8 + rng.nextInt(3),
        6 + rng.nextInt(14),
      );
      if (there.isNotEmpty && rng.nextInt(3) == 0) {
        final (x, y, z) = there.elementAt(rng.nextInt(there.length));
        expect(live.take(x, y, z), isTrue);
        there.remove((x, y, z));
      } else {
        final free = live.isFree(bx, by, bz) && there.length < 12;
        expect(live.put(bx, by, bz), free);
        if (free) there.add((bx, by, bz));
      }
      expect(live.count, there.length);
      if (n % 6 != 5) continue;
      // The same scene with the blocks in it from the start.
      final other = spaceOf(
        world([
          ...scene(),
          for (final (x, y, z) in there)
            box(x + 0, y - 8, z + 0, x + 1, y - 7, z + 1),
        ]),
      );
      for (var c = 0; c < base.floors.nx * base.floors.nz; c++) {
        expect(
          column(live.floors, ways.links, c),
          column(other.floors, other.links[0], c),
          reason: '$n column $c with $there',
        );
      }
      final fresh = other.ways()
        ..aim(24, 0, 10)
        ..work(1 << 30);
      // The field of before is in use until the next one is whole.
      expect(ways.goal, greaterThanOrEqualTo(0));
      ways
        ..aim(24, 0, 10)
        ..work(1 << 30);
      for (var x = 0.5; x < 32; x += 1.5) {
        for (var z = 0.5; z < 32; z += 1.5) {
          expect(
            ways.field[live.floors.at(x, 0, z)],
            fresh.field[other.floors.at(x, 0, z)],
          );
        }
      }
    }
    for (final (x, y, z) in [...there]) {
      live.take(x, y, z);
    }
    expect(live.grid.index, base.grid.index);
    expect(live.grid.bricks.sublist(0, had), base.grid.bricks);
    expect(live.floors.first, base.floors.first);
  });

  test('all questions know of a block at once, and the scene does not', () {
    final base = spaceOf(world([])), hit = SpaceHit();
    final camera = world([box(2, 0, 2, 3, 1, 3)]);
    final live = SpaceBlocks(base, beside: [camera]), g = live.grid;
    bool blocked(SpaceGrid g) => g.ray(10, 0.5, 14.5, 20, 0.5, 14.5, hit);
    expect(blocked(g), isFalse);
    expect(live.put(14, 8, 14), isTrue);
    expect((blocked(g), blocked(live.beside(0))), (true, true));
    expect((blocked(base.grid), blocked(camera)), (false, false));
    expect((hit.x, live.xOf(14), live.yOf(8)), (20, 14, 0));
    expect(g.groundAt(14.5, 3, 14.5), 1);
    expect(g.fits(14.5, 0, 14.5), isFalse);
    expect(g.headroom(14.5, -1, 14.5, 3, mask: 0), 3);
    expect(live.floors.heights[live.floors.at(14.5, 1.2, 14.5)], 1);
    // Not where something is, twice, or outside.
    expect(live.put(14, 8, 14), isFalse);
    expect(live.put(14, 7, 14), isFalse);
    expect(live.put(-1, 8, 14), isFalse);
    expect(live.put(32, 8, 14), isFalse);
    expect(live.indexOf(14, 8, 14), 0);
    expect(live.take(14, 8, 14), isTrue);
    expect(live.take(14, 8, 14), isFalse);
    expect((blocked(g), blocked(live.beside(0))), (false, false));
  });

  test('a place on a block has the marks of the ground under it', () {
    final base = spaceOf(world([])), live = SpaceBlocks(base);
    live.floors.mark(PlaceMark.limits, (x, _, _) => x < 16);
    live
      ..put(10, 8, 10)
      ..put(20, 8, 10);
    int marks(double x) => live.floors.marks[live.floors.at(x, 1, 10.5)];
    expect((marks(10.5), marks(20.5)), (PlaceMark.limits, 0));
    expect(base.floors.marks[base.floors.at(10.5, 0, 10.5)], 0);
  });

  test('the old field is in use until the new one is there', () {
    final live = SpaceBlocks(spaceOf(world([]))), way = SpaceWay();
    final ways = live.ways()
      ..aim(20, 0, 14.5)
      ..work(1 << 30)
      ..aim(20.3, 0, 14.5)
      ..work(40);
    expect(ways.busy, isTrue);
    live.put(14, 8, 14);
    expect(ways.busy, isFalse);
    expect(ways.next(10, 0, 14.5, way), isTrue);
    expect(way.distance, closeTo(10, 0.01));
    // It does not lead into the block.
    expect(ways.next(13.2, 0, 14.5, way), isTrue);
    expect((way.x - 13).abs() + (way.z - 14.5).abs(), greaterThan(0));
    // A snapshot in this moment goes on in the same way.
    final other = SpaceBlocks(spaceOf(world([])))
      ..put(5, 8, 5)
      ..put(14, 8, 14)
      ..take(5, 8, 5);
    final again = other.ways()..restore(ways.state);
    expect(again.state, ways.state);
    for (var n = 0; n < 400; n++) {
      expect(again.aim(20.3, 0, 14.5), ways.aim(20.3, 0, 14.5));
      expect(again.work(40), ways.work(40));
      expect(again.state, ways.state);
    }
    expect(ways.next(12, 0, 14.5, way), isTrue);
    expect(way.distance, greaterThan(8));
    final kept = SpaceBlocks(spaceOf(world([])))..restore(live.state);
    expect((kept.count, kept.indexOf(14, 8, 14)), (1, 0));
  });

  test('a grid that is not in line with the scene has the block too', () {
    final live = SpaceBlocks(
      spaceOf(world([])),
      beside: [
        world([box(2.5, 0, 2.5, 30.5, 1, 30.5), box(0.5, 1, 0.5, 6.5, 6, 6.5)]),
      ],
    );
    final g = live.beside(0), hit = SpaceHit();
    for (var n = 0; n < 40; n++) {
      expect(live.put(10 + n % 9, 10, 10), isTrue);
      expect(g.ray(8, 2.5, 10.5, 24, 2.5, 10.5, hit), isTrue);
      expect(live.take(10 + n % 9, 10, 10), isTrue);
      expect(g.ray(8, 2.5, 10.5, 24, 2.5, 10.5, hit), isFalse);
    }
  });
}
