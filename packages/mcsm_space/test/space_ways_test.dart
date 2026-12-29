import 'package:mcsm_space/mcsm_space.dart';
import 'package:test/test.dart';

import 'made_world.dart';

SpaceWays waysOf(SpaceGrid g, {SpaceWalker walker = spaceWalker}) {
  final f = SpaceFloors.of(g);
  return SpaceWays(f, SpaceWays.linksOf(f, g, walker));
}

extension on SpaceWays {
  void aimAt(double x, double y, double z) {
    expect(aim(x, y, z), isTrue);
    expect(work(floors.count + 1), isTrue);
  }

  /// The distance from a place in units, or null without a way.
  double? distance(double x, double y, double z) {
    final d = field[floors.at(x, y, z)];
    return d >= SpaceWays.far ? null : d * floors.spacing / SpaceWays.stepCost;
  }

  int marksAt(double x, double y, double z) => floors.marks[floors.at(x, y, z)];
}

void main() {
  final way = SpaceWay();

  group('the floors', () {
    test('have a place for each floor with room', () {
      final f = SpaceFloors.of(
        world([box(8, 2, 8, 12, 3, 12), box(20, 1, 8, 24, 1.5, 12)]),
      );
      final under = f.columnAt(10, 10), low = f.columnAt(22, 10);
      expect(f.heights.sublist(f.first[under], f.first[under + 1]), [3, 0]);
      expect(f.rooms[f.first[under] + 1], 2);
      expect(f.rooms[f.first[under]], double.infinity);
      // There is no room for a person under the second one.
      expect(f.heights.sublist(f.first[low], f.first[low + 1]), [1.5]);
      expect(f.heights[f.at(10, 0, 10)], 0);
      expect(f.heights[f.at(10, 3.5, 10)], 3);
      expect(f.at(-20, 0, 0), -1);
    });

    test('have a place in the middle of a gap of one block', () {
      final f = SpaceFloors.of(
        world([box(8, 0, 8, 10, 3, 12), box(11, 0, 8, 13, 3, 12)]),
      );
      final p = f.at(10.4, 0, 10, around: 0.4);
      expect((f.xOf(f.columnAt(10.4, 10)), f.heights[p]), (10.5, 0));
    });

    test('know lava and water around a body', () {
      final g = world([
        sheet(4, 4, 8, 8, 0.3, kind: SpaceKind.lava),
        sheet(12, 4, 16, 8, 1.2, kind: SpaceKind.water),
        sheet(20, 4, 24, 8, 3.2, kind: SpaceKind.water),
      ]);
      final f = SpaceFloors.of(g);
      expect(f.marks[f.at(6, 0, 6)], PlaceMark.lava);
      expect(f.marks[f.at(14, 0, 6)], PlaceMark.water);
      expect(f.marks[f.at(22, 0, 6)], 0);
      expect(f.marks[f.at(10, 0, 6)], 0);
    });

    test('go through a veil, which covers the view of a camera alone', () {
      final g = world([box(4, 0, 4, 4.2, 3, 8, kind: SpaceKind.veil)]);
      final f = SpaceFloors.of(g), hit = SpaceHit();
      expect(f.marks[f.at(4, 0, 6)], 0);
      expect(g.ray(2, 1, 6, 8, 1, 6, hit, mask: SpaceKind.any), isFalse);
      expect(g.ray(2, 1, 6, 8, 1, 6, hit), isFalse);
      expect(g.ray(2, 1, 6, 8, 1, 6, hit, mask: SpaceKind.cover), isTrue);
      expect(hit.kind, SpaceKind.veil);
    });

    test('take the marks of a mod', () {
      final f = SpaceFloors.of(world([]));
      f.mark(PlaceMark.limits, (x, y, z) => x < 10);
      expect(f.marks[f.at(5, 0, 5)], PlaceMark.limits);
      expect(f.marks[f.at(15, 0, 5)], 0);
      f.mark(PlaceMark.limits, (x, y, z) => x > 10);
      expect(f.marks[f.at(5, 0, 5)], 0);
    });
  });

  test('a body keeps out of lava and within its limits', () {
    final g = world([
      box(8, -0.2, 0, 32, 0, 32),
      sheet(8, 0, 12, 32, 0.2, kind: SpaceKind.lava),
    ]);
    final f = SpaceFloors.of(g)..mark(PlaceMark.limits, (x, y, z) => z < 20);
    final b = SpaceBody()
      ..x = 6
      ..z = 16;
    expect(b.walk(g, 3, 0), isTrue);
    b
      ..x = 6
      ..floors = f;
    expect(b.walk(g, 3, 1), isFalse);
    expect((b.stoppedX, b.stoppedZ, b.atEdge), (true, false, true));
    expect(b.x, inInclusiveRange(7, 8));
    b.only = PlaceMark.limits;
    expect(b.walk(g, 0, 5), isFalse);
    expect(b.z, closeTo(19.7, 0.4));
    // One that starts outside comes in again.
    b.z = 24;
    expect(b.walk(g, 0, -6), isTrue);
    expect(b.walk(g, 0, 6), isFalse);
  });

  group('the steps', () {
    // A stair of half blocks, a step of one and one of one and a half.
    final g = world([
      for (var i = 1; i <= 4; i++) box(8.0 + i, 0, 8, 9.0 + i, i / 2, 12),
      box(13, 0, 8, 16, 3, 12),
      box(16, 0, 8, 18, 4.5, 12),
      box(24, 0, 8, 26, 6, 12),
    ]);

    test('go up what the walker goes up', () {
      final jumps = waysOf(g), walks = waysOf(g, walker: (up: 0.6, down: 3));
      final from = jumps.floors.at(4, 0, 10);
      final a = jumps.reachedFrom(from), b = walks.reachedFrom(from);
      bool top(double x, double y, List<int> reached) =>
          reached[jumps.floors.at(x, y, 10)] != 0;
      expect((top(12.5, 2, a), top(12.5, 2, b)), (true, true));
      expect((top(14.5, 3, a), top(14.5, 3, b)), (true, false));
      expect((top(17, 4.5, a), top(17, 4.5, b)), (false, false));
    });

    test('go down three blocks and not six, whose edge is marked', () {
      final w = waysOf(g);
      expect(w.marksAt(15.5, 3, 10) & PlaceMark.edge, 0);
      expect(w.marksAt(25, 6, 10) & PlaceMark.edge, 0);
      expect(w.marksAt(25.9, 6, 10) & PlaceMark.edge, PlaceMark.edge);
      expect(w.marksAt(23.5, 0, 10) & PlaceMark.edge, 0);
      w.aimAt(4, 0, 4);
      expect(w.distance(14.5, 3, 10), isNotNull);
      expect(w.distance(25, 6, 10), isNull);
    });

    test('do not cut the corner of a wall', () {
      final w = waysOf(world([box(8, 0, 8, 10, 3, 10)])), f = w.floors;
      final p = f.at(7.5, 0, 8), q = f.at(8, 0, 7.5);
      expect(w.isStraight(p, q), isFalse);
      expect(w.isStraight(f.at(7.5, 0, 7), f.at(8, 0, 7.5)), isTrue);
    });
  });

  group('the field', () {
    // A wall with a gap at its end.
    final g = world([box(16, 0, 0, 17, 3, 28)]);

    test('has the way round a wall', () {
      final w = waysOf(g)..aimAt(20, 0, 4);
      expect(w.distance(24, 0, 4), closeTo(4, 0.01));
      expect(w.distance(12, 0, 4), greaterThan(48));
      expect(w.next(12, 0, 4, way), isTrue);
      expect(way.atGoal, isFalse);
      expect(way.z, greaterThan(9));
      expect(w.next(24.2, 0, 4.1, way), isTrue);
      expect((way.x, way.z, way.atGoal), (20, 4, true));
    });

    test('leads each step nearer to the goal', () {
      final w = waysOf(g)..aimAt(20, 0, 4);
      final body = SpaceBody()
        ..x = 12
        ..z = 4;
      var last = double.infinity, steps = 0;
      while (w.next(body.x, body.y, body.z, way) && last > 0.6) {
        final dx = way.x - body.x, dz = way.z - body.z;
        final d = dx.abs() + dz.abs();
        expect(body.walk(g, dx / d * 0.3, dz / d * 0.3), isTrue);
        expect(way.distance, lessThanOrEqualTo(last + 0.5));
        last = way.distance;
        expect(++steps, lessThan(400));
      }
      expect(last, lessThanOrEqualTo(0.6));
    });

    test('keeps the last whole field while a new one is on its way', () {
      final w = waysOf(g)..aimAt(20, 0, 4);
      final before = w.distance(24, 0, 4);
      expect(w.aim(28, 0, 4), isTrue);
      expect(w.aim(4, 0, 4), isFalse);
      expect(w.work(50), isFalse);
      expect((w.busy, w.distance(24, 0, 4)), (true, before));
      var n = 0;
      while (!w.work(50)) {
        n++;
      }
      expect(n, greaterThan(20));
      expect((w.busy, w.distance(28, 0, 4)), (false, 0));
    });

    test('is the same whatever the budget', () {
      final a = waysOf(g)..aimAt(20, 0, 4), b = waysOf(g)..aim(20, 0, 4);
      while (!b.work(7)) {}
      expect(b.field, a.field);
    });

    test('stays out of lava and within the limits', () {
      final pool = world([
        sheet(8, 0, 12, 24, 0.2, kind: SpaceKind.lava),
        sheet(20, 0, 24, 24, 0.2, kind: SpaceKind.lava),
      ]);
      final f = SpaceFloors.of(pool);
      final links = SpaceWays.linksOf(f, pool, spaceWalker);
      final w = SpaceWays(f, links)..aimAt(16, 0, 4);
      expect(w.distance(4, 0, 4), greaterThan(40));
      expect(w.distance(10, 0, 4), isNull);
      f.mark(PlaceMark.limits, (x, y, z) => x < 20);
      final near = SpaceWays(f, links, only: PlaceMark.limits)..aimAt(16, 0, 4);
      expect(near.distance(4, 0, 4), isNotNull);
      expect(near.distance(28, 0, 4), isNull);
    });

    test('tells of a jump on the way', () {
      final step = world([box(16, 0, 0, 32, 1, 32)]);
      final w = waysOf(step)..aimAt(24, 1, 16);
      expect(w.next(14.5, 0, 16, way), isTrue);
      expect(way.jump, 1);
      expect(w.next(18, 1, 16, way), isTrue);
      expect(way.jump, 0);
    });

    test('goes on from its state', () {
      final w = waysOf(g)
        ..aimAt(20, 0, 4)
        ..aim(24.3, 0, 8)
        ..work(300);
      final other = waysOf(g)..restore(w.state);
      expect(other.state, w.state);
      while (!w.work(100)) {
        expect(other.work(100), isFalse);
      }
      expect(other.work(100), isTrue);
      expect(other.field, w.field);
      expect(waysOf(g).state, List.filled(9, 0));
    });
  });
}
