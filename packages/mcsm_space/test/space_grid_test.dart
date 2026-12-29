import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_space/mcsm_space.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math_64.dart';

import 'made_world.dart';

void main() {
  final hit = SpaceHit();

  group('the cut', () {
    test('marks the cells inside of a surface and keeps the heights', () {
      final g = world([box(8, 0, 8, 9, 0.5, 9), box(12, 0, 8, 13, 0.0625, 9)]);
      expect(g.kindAt(8.1, 0.4, 8.1), SpaceKind.solid);
      expect(g.kindAt(7.9, 0.4, 8.1), SpaceKind.free);
      expect(g.kindAt(8.1, 0.6, 8.1), SpaceKind.free);
      expect(g.groundAt(8.5, 4, 8.5), 0.5);
      // A carpet of a sixteenth is no quarter.
      expect(g.groundAt(12.5, 4, 8.5), 0.0625);
      expect(g.groundAt(20, 4, 20), 0);
    });

    test('knows a thin plate from a shelf by its upper side', () {
      final g = world([
        box(8, 1, 8, 9, 1.1875, 9),
        // A ceiling without an upper side.
        sheet(12, 8, 13, 9, 3),
      ]);
      expect(g.groundAt(8.5, 4, 8.5), 1.1875);
      expect(g.headroom(8.5, 0, 8.5, 8), 1);
      expect(g.kindAt(12.5, 2.9, 8.5), SpaceKind.solid);
    });

    test('lines up with blocks that are off the whole units', () {
      final g = cutSpace(
        [for (var i = 0; i < 4; i++) box(i + 0.3, 0.1, 2.7, i + 1.3, 1.1, 3.7)],
        low: Vector3(-2, -2, -2),
        high: Vector3(8, 4, 8),
      )!;
      expect(g.x0 % 1, closeTo(0.3, 1e-6));
      expect(g.y0 % 1, closeTo(0.1, 1e-6));
      expect(g.z0 % 1, closeTo(0.7, 1e-6));
      expect(g.groundAt(2.3, 3, 3.2), closeTo(1.1, 1e-6));
      expect(g.fits(2.3, 0, 2.7 - 0.3), isTrue);
      expect(g.fits(2.3, 0, 2.7 - 0.25), isFalse);
    });

    test('a side between two cells moves by less than a cell', () {
      for (final x in [8.05, 8.1, 8.15, 8.2, 8.24]) {
        // The ground gives the place of the blocks.
        final g = world([box(x, 0, 4, 12, 3, 12)]);
        g.ray(2, 1, 8, 20, 1, 8, hit);
        expect(hit.x, closeTo(x, 0.18), reason: '$x');
      }
    });

    test('a thin wall has no gap, a plant and a long thin bar', () {
      final g = world([box(8, 0, 0.2, 8.06, 3, 31.7)]);
      for (var z = 0.4; z < 31.5; z += 0.1) {
        expect(g.ray(4, 1, z, 12, 1, z, hit), isTrue, reason: '$z');
      }
      final plant = (
        positions: Float32List.fromList(
          [
            ...[8, 0, 8, 9, 0, 9, 9, 1, 9, 8, 1, 8],
          ].cast<num>().map((v) => v.toDouble()).toList(),
        ),
        indices: Uint32List.fromList([0, 1, 2, 0, 2, 3]),
        normals: null,
        kind: SpaceKind.solid,
        cutOut: true,
      );
      expect(world([plant]).fits(8.5, 0, 8.5), isTrue);
    });

    test('a part without a surface has no space', () {
      expect(
        cutSpace(
          [box(0, 0, 0, 1, 1, 1)],
          low: Vector3.all(20),
          high: Vector3.all(30),
        ),
        isNull,
      );
    });
  });

  group('a ray', () {
    final g = world([
      box(8, 0, 8, 10, 3, 10),
      box(20, 0, 8, 22, 3, 10, kind: SpaceKind.glass),
      box(16, 0, 20, 17, 0.5, 21),
    ]);

    test('stops at the side that it meets', () {
      expect(g.ray(4, 1, 9, 12, 1, 9, hit), isTrue);
      expect((hit.x, hit.share, hit.nx), (8, 0.5, -1));
      expect(g.ray(12, 1, 9, 4, 1, 9, hit), isTrue);
      expect((hit.x, hit.nx), (10, 1));
      expect(g.ray(9, 1, 4, 9, 1, 12, hit), isTrue);
      expect((hit.z, hit.nz), (8, -1));
      expect(g.ray(9, 8, 9, 9, -1, 9, hit), isTrue);
      expect((hit.y, hit.ny), (3, 1));
    });

    test('goes past, over and out of the grid', () {
      expect(g.ray(4, 1, 10.5, 30, 1, 10.5, hit), isFalse);
      expect((hit.x, hit.share, hit.kind), (30, 1, SpaceKind.free));
      expect(g.ray(4, 3.01, 9, 30, 3.01, 9, hit), isFalse);
      expect(g.ray(4, 4, 4, 4, 400, 4, hit), isFalse);
      expect(g.ray(-50, 1, 9, 60, 1, 9, hit), isTrue);
      expect(hit.x, closeTo(8, 1e-9));
      expect(g.ray(-50, 1, 9, -40, 1, 9, hit), isFalse);
    });

    test('of no length knows its cell', () {
      expect(g.ray(4, 1, 9, 4, 1, 9, hit), isFalse);
      expect(g.ray(8.1, 1, 9, 8.1, 1, 9, hit), isTrue);
      expect((hit.share, hit.nx, hit.ny, hit.nz), (0, 0, 0, 0));
    });

    test('asks for kinds', () {
      expect(g.ray(18, 1, 9, 26, 1, 9, hit), isFalse);
      expect(g.ray(18, 1, 9, 26, 1, 9, hit, mask: SpaceKind.body), isTrue);
      expect((hit.x, hit.kind), (20, SpaceKind.glass));
    });

    test('comes down on a low block and passes above it', () {
      expect(g.ray(14, 0.6, 20.5, 19, 0.6, 20.5, hit), isFalse);
      expect(g.ray(15, 1.5, 20.5, 18, -0.6, 20.5, hit), isTrue);
      expect(hit.y, closeTo(0.5, 1e-6));
      expect(hit.ny, 1);
    });

    test('agrees with a march in small steps', () {
      final r = math.Random(5);
      double next(double most) => r.nextDouble() * most;
      for (var i = 0; i < 400; i++) {
        final a = [next(32), next(4) + 0.3, next(32)];
        final b = [next(32), next(4) + 0.3, next(32)];
        final isHit = g.ray(a[0], a[1], a[2], b[0], b[1], b[2], hit);
        var marched = 2.0;
        const n = 8000;
        for (var s = 0; s <= n && marched > 1; s++) {
          final t = s / n;
          double at(int k) => a[k] + (b[k] - a[k]) * t;
          if (g.kindAt(at(0), at(1), at(2)) == SpaceKind.solid) marched = t;
        }
        expect(isHit, marched <= 1, reason: '$a $b');
        if (isHit) expect(hit.share, closeTo(marched, 2 / n));
      }
    });
  });

  group('a sphere', () {
    final g = world([box(8, 0, 8, 10, 3, 10)]);

    test('stops by its radius before a wall', () {
      final share = g.sweep(4, 1, 9, 12, 1, 9, 0.25, hit);
      expect(hit.x, closeTo(7.75, 0.01));
      expect(share, closeTo(3.75 / 8, 0.002));
      expect(hit.kind, SpaceKind.solid);
    });

    test('goes along a wall and a floor and turns round a corner', () {
      expect(g.sweep(4, 0.31, 7.7, 14, 0.31, 7.7, 0.3, hit), 1);
      // The corner is round, thus the way at 45 degrees comes nearer than a
      // box would.
      expect(g.sweep(7, 1, 7, 7.8, 1, 7.8, 0.25, hit), 1);
      expect(g.sweep(7, 1, 7, 7.9, 1, 7.9, 0.25, hit), lessThan(1));
      expect((hit.x - 8) * (hit.x - 8) * 2, closeTo(0.0625, 0.004));
    });

    test('is smaller on its way when it starts near a wall', () {
      expect(g.sweep(7.9, 1, 9, 4, 1, 9, 0.3, hit), 1);
      expect(g.sweep(7.9, 1, 9, 7.9, 1, 4, 0.3, hit), 1);
      expect(g.sweep(7.9, 1, 9, 12, 1, 9, 0.3, hit), lessThan(0.02));
    });

    test('gives the room around a place', () {
      expect(g.room(7.2, 1.5, 9, 2), closeTo(0.8, 1e-6));
      expect(g.room(4, 1.5, 4, 1), 1);
      expect(g.room(9, 3.4, 9, 2), closeTo(0.4, 1e-6));
      expect(g.room(7, 1.5, 7, 3), closeTo(math.sqrt2, 1e-6));
    });
  });

  group('a body', () {
    final g = world([
      box(8, 0, 8, 10, 3, 10),
      box(16, 0, 8, 18, 0.5, 10),
      box(20, 0, 8, 22, 1, 10),
      // A roof at 1.5 and one at 2.
      box(24, 1.5, 8, 26, 2, 10),
      box(28, 2, 8, 30, 3, 10),
    ]);
    SpaceBody at(double x, double z) => SpaceBody()
      ..x = x
      ..z = z;

    test('fits beside a wall and not in it', () {
      expect(g.fits(7.7, 0, 9), isTrue);
      expect(g.fits(7.75, 0, 9), isFalse);
      expect(g.fits(17, 0.5, 9), isTrue);
      expect(g.fits(17, 0.4, 9), isFalse);
      expect(g.fits(25, 0, 9), isFalse);
      expect(g.fits(29, 0, 9), isTrue);
      expect(g.headroom(29, 0, 9, 8), 2);
      expect(g.headroom(4, 0, 4, 8), 8);
    });

    test('knows the ground under all of its width', () {
      expect(g.groundAt(15.75, 2, 9), 0.5);
      expect(g.groundAt(15.6, 2, 9), 0);
      expect(g.groundAt(8.2, 2, 9), double.infinity);
      expect(g.groundAt(-4, 2, 9), SpaceGrid.none);
    });

    test('walks along a wall', () {
      final b = at(7, 9);
      expect(b.walk(g, 2, 0.5), isFalse);
      expect((b.stoppedX, b.stoppedZ), (true, false));
      expect(b.x, closeTo(7.7, 0.2));
      expect(b.z, closeTo(9.5, 1e-9));
    });

    test('goes up a half block and a whole one with a jump alone', () {
      final b = at(15, 9);
      expect(b.walk(g, 1.5, 0), isTrue);
      expect(b.y, 0.5);
      expect(b.walk(g, 2.5, 0), isTrue);
      expect(b.y, 0);
      expect(b.walk(g, 1, 0), isFalse);
      b.up = 1;
      expect(b.walk(g, 1, 0), isTrue);
      expect(b.y, 1);
    });

    test('does not go under a low roof', () {
      expect(at(23, 9).walk(g, 2, 0), isFalse);
      expect(at(27, 9).walk(g, 2, 0), isTrue);
    });

    test('stops at an edge that is deeper than it goes down', () {
      final cliff = world([box(0, 0, 0, 8, 4, 32)]);
      final b = at(6, 16)
        ..y = 4
        ..down = 3;
      expect(b.walk(cliff, 4, 0), isFalse);
      expect(b.atEdge, isTrue);
      expect(b.x, closeTo(8.2, 0.21));
      b.down = double.infinity;
      expect(b.walk(cliff, 2, 0), isTrue);
      // It is in the air now, and the caller brings it down.
      expect((b.y, b.ground), (4, 0));
    });

    test('gets out of a thing that it starts in', () {
      final b = at(8.1, 9);
      expect(b.walk(g, -1, 0), isTrue);
      expect(g.fits(b.x, b.y, b.z), isTrue);
    });
  });
}
