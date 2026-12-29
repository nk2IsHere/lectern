import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_space/mcsm_space.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math_64.dart';

import 'support/floor.dart';

/// The floors of a ground of 12 x 12 units at the height [y].
SpaceFloors _ground(double y) => SpaceFloors.of(
  cutSpace(
    [
      (
        positions: Float32List.fromList([
          ...[-6, y, -6, -6, y, 6],
          ...[6, y, 6, 6, y, -6],
        ]),
        indices: Uint32List.fromList([0, 1, 2, 0, 2, 3]),
        normals: null,
        kind: SpaceKind.solid,
        cutOut: false,
      ),
    ],
    low: Vector3(-6, -4, -6),
    high: Vector3(6, 4, 6),
  )!,
);

void main() {
  late WalkBoxes boxes;
  setUp(() => boxes = WalkBoxes.load(floor())!);

  List<(double, double)> marked(SpaceFloors f) => [
    for (var c = 0; c < f.nx * f.nz; c++)
      for (var p = f.first[c]; p < f.first[c + 1]; p++)
        if (f.marks[p] & PlaceMark.boxes != 0) (f.xOf(c), f.zOf(c)),
  ];

  test('the walk boxes mark the places on them, their edges included', () {
    final f = _ground(0);
    markWalkBoxes(f, boxes);
    expect(marked(f), [
      for (final z in [0.0, 0.5, 1.0])
        for (final x in [0.0, 0.5, 1.0, 1.5, 2.0]) (x, z),
    ]);
  });

  test('a blocked triangle and a floor far below it have no marks', () {
    boxes.disableTri(1);
    final f = _ground(0);
    markWalkBoxes(f, boxes);
    expect(marked(f), isNot(contains((2.0, 0.0))));
    expect(marked(f), contains((0.0, 1.0)));
    boxes.enableAll();
    final low = _ground(-1);
    markWalkBoxes(low, boxes);
    expect(marked(low), isEmpty);
  });

  test('the box of the walk boxes leaves out the blocked ones', () {
    expect(walkBoxesBox(boxes, aside: 4, above: 2), [-4, -2, -4, 6, 2, 5]);
    boxes
      ..disableTri(0)
      ..disableTri(1);
    expect(walkBoxesBox(boxes), isNull);
  });
}
