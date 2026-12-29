import 'dart:typed_data';

import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:mcsm_space/mcsm_space.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math_64.dart';

/// The six sides of a solid box between two corners.
SpaceSurface _box(List<double> a, List<double> b) {
  final [x0, y0, z0] = a;
  final [x1, y1, z1] = b;
  final sides = [
    [x0, y1, z0, x0, y1, z1, x1, y1, z1, x1, y1, z0],
    [x0, y0, z0, x1, y0, z0, x1, y0, z1, x0, y0, z1],
    [x1, y0, z0, x1, y1, z0, x1, y1, z1, x1, y0, z1],
    [x0, y0, z0, x0, y0, z1, x0, y1, z1, x0, y1, z0],
    [x0, y0, z1, x1, y0, z1, x1, y1, z1, x0, y1, z1],
    [x0, y0, z0, x0, y1, z0, x1, y1, z0, x1, y0, z0],
  ];
  return (
    positions: Float32List.fromList([for (final s in sides) ...s]),
    indices: Uint32List.fromList([
      for (var i = 0; i < 24; i += 4) ...[i, i + 1, i + 2, i, i + 2, i + 3],
    ]),
    normals: null,
    kind: SpaceKind.solid,
    cutOut: false,
  );
}

/// A floor of 24 by 24 at the height 0 with a wall from x 10 on that is 3 high
/// and as long as z 16, and a block at 6 to 7.
SpaceGround _ground() {
  final box = <double>[0, -4, 0, 24, 12, 24];
  final grid = cutSpace(
    [
      _box([0, -2, 0], [24, 0, 24]),
      _box([10, 0, 0], [11, 3, 16]),
      _box([6, 0, 6], [7, 1, 7]),
    ],
    low: Vector3(0, -4, 0),
    high: Vector3(24, 12, 24),
  )!;
  final floors = SpaceFloors.of(grid);
  return SpaceGround(
    (
      folder: '',
      meshes: const [],
      rules: const [],
      box: box,
      cell: spaceCell,
      walkers: const [spaceWalker],
    ),
    SceneSpace(
      grid,
      floors,
      const [spaceWalker],
      [SpaceWays.linksOf(floors, grid, spaceWalker)],
    ),
    null,
  );
}

void main() {
  const dt = 1 / 60;

  test('feet a little under the floor come out of it, step and jump', () {
    final on = _ground(), f = Feet()..place(4, -0.07, 4);
    f.move(on, 0.05, 0, dt);
    expect((f.y, f.ground), (0, 0));
    expect(f.x, closeTo(4.05, 1e-6));
    // The body shows it over some frames.
    expect(f.shown, closeTo(-0.07, 0.02));
    expect(f.jump(1.25), isTrue);
    var most = 0.0;
    while (f.inAir) {
      f.move(on, 0, 0, dt);
      if (f.y > most) most = f.y;
    }
    expect(most, closeTo(1.25, 0.05));
  });

  test('a wall stops a push, and a jump comes on a block', () {
    final on = _ground(), f = Feet()..place(9, 0, 4);
    f.move(on, 3, 0, dt);
    expect(f.x, lessThan(9.71));
    expect(f.free, isFalse);
    f
      ..place(5.4, 0, 6.5)
      ..jump(1.25);
    for (var i = 0; i < 60; i++) {
      f.move(on, 0.04, 0, dt);
      if (f.x > 6.4) break;
    }
    for (var i = 0; i < 60; i++) {
      f.move(on, 0, 0, dt);
    }
    expect((f.y, f.inAir), (1, false));
  });

  test('a way leads around the wall and an arrow stops at it', () {
    final on = _ground(), out = Float64List(7);
    for (var i = 0; i < 60; i++) {
      on.lead(14, 0, 4);
    }
    final length = on.way(8, 0, 4, out);
    expect(length, greaterThan(20));
    expect(out[1], greaterThan(0.5), reason: 'along the wall to its end');
    expect(on.flight(8, 1, 4, 12, 1, 4), closeTo(0.5, 0.05));
    expect(on.flight(8, 4, 4, 12, 4, 4), 1);
    expect(on.free(8, 1.6, 4, 12, 1.6, 4), lessThan(0.5));
  });
}
