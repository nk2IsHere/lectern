import 'dart:typed_data';

import 'package:mcsm_look/src/render/lighting/lamp_places.dart';
import 'package:test/test.dart';

/// The two triangles of the side of the box from [low] to [high] that looks
/// along [axis], towards the greater end with [up].
List<double> _side(List<double> low, List<double> high, int axis, bool up) {
  final u = (axis + 1) % 3, v = (axis + 2) % 3;
  List<double> at(double s, double t) {
    final p = [0.0, 0.0, 0.0];
    p[axis] = up ? high[axis] : low[axis];
    p[u] = low[u] + s * (high[u] - low[u]);
    p[v] = low[v] + t * (high[v] - low[v]);
    return p;
  }

  final q = [at(0, 0), at(1, 0), at(1, 1), at(0, 1)];
  final order = up ? [0, 1, 2, 0, 2, 3] : [0, 2, 1, 0, 3, 2];
  return [for (final i in order) ...q[i]];
}

List<double> _box(List<double> low, List<double> high) => [
  for (var axis = 0; axis < 3; axis++)
    for (final up in [false, true]) ..._side(low, high, axis, up),
];

List<List<double>> _lamps(List<double> corners) {
  final places = lampPlaces(Float32List.fromList(corners));
  return [
    for (var i = 0; i < places.length; i += lampStride)
      places.sublist(i, i + lampStride),
  ];
}

void main() {
  test('a block in the air lights from its middle to every side', () {
    final [lamp] = _lamps(_box([4, 2, -3], [5, 3, -2]));
    expect(lamp.sublist(0, 3), [4.5, 2.5, -2.5]);
    expect(lamp.sublist(3, 6), everyElement(closeTo(0, 1e-6)));
    expect(lamp[6], closeTo(0.866, 0.001));
    expect(lamp[7], 1);
  });

  test('a face in a wall lights from before the wall', () {
    final [lamp] = _lamps(_side([4, 2, -3], [5, 3, -2], 0, true));
    expect(lamp[0], closeTo(5.2, 1e-5));
    expect(lamp.sublist(1, 3), [2.5, -2.5]);
    expect(lamp.sublist(3, 6), [1, 0, 0]);
  });

  test('blocks that touch are one lamp and a long row is several', () {
    expect(
      _lamps([
        ..._box([0, 0, 0], [1, 1, 1]),
        ..._box([1, 1, 0], [2, 2, 1]),
      ]),
      hasLength(1),
    );
    expect(
      _lamps([
        ..._box([0, 0, 0], [1, 1, 1]),
        ..._box([3, 0, 0], [4, 1, 1]),
      ]),
      hasLength(2),
    );
    final row = _lamps([
      for (var x = 0.0; x < 9; x++) ..._box([x, 0, 0], [x + 1, 1, 1]),
    ]);
    expect([for (final l in row) l[0]], unorderedEquals([1.5, 4.5, 7.5]));
    expect([for (final l in row) l[7]], everyElement(3));
  });

  test('a lamp stands at its own height in the block', () {
    final box = Float32List.fromList(_box([4, 2, -3], [5, 4, -2]));
    expect(lampPlaces(box, at: 0.1)[1], closeTo(2.2, 1e-5));
    expect(lampPlaces(box)[1], 3);
  });

  test('a beam lights from near its lower end', () {
    final beam = columnPlaces([-0.2, 0, -0.2, 0.2, 256, 0.2]);
    expect(beam, hasLength(lampStride));
    expect(beam.sublist(0, 6), [0, 3, 0, 0, 0, 0]);
    expect(beam[7], 1);
    expect(columnPlaces([0, 0, 0, 1, 2, 1])[1], 1);
  });

  test('a lake of lava has a limited number of lamps', () {
    final lake = _lamps([
      for (var x = 0.0; x < 60; x++)
        for (var z = 0.0; z < 60; z++)
          ..._side([x, 0, z], [x + 1, 1, z + 1], 1, true),
    ]);
    expect(lake.length, inInclusiveRange(20, 64));
    expect([for (final l in lake) l[4]], everyElement(closeTo(1, 1e-6)));
  });
}
