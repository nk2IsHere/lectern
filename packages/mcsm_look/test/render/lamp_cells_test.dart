import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_look/src/render/builder/lamp_cells.dart';
import 'package:test/test.dart';

/// A camera at [eye] that is turned by [turn] and looks [down], with the
/// tangents [wide] and [high] of half its view, as the transform of a mirrored
/// place.
Float32List _view(List<double> eye, double turn, double down) {
  const wide = 0.9, high = 0.51;
  final s = math.sin(turn), c = math.cos(turn);
  final ds = math.sin(down), dc = math.cos(down);
  final right = [c, 0.0, -s];
  final forward = [s * dc, -ds, c * dc];
  final up = [s * ds, dc, c * ds];
  double dot(List<double> a) => a[0] * eye[0] + a[1] * eye[1] + a[2] * eye[2];
  final rows = [
    [for (final v in right) v / wide, -dot(right) / wide],
    [for (final v in up) v / high, -dot(up) / high],
    [0.0, 0.0, 0.0, 0.0],
    [...forward, -dot(forward)],
  ];
  return Float32List.fromList([
    for (var column = 0; column < 4; column++)
      for (final row in rows) column == 2 ? -row[column] : row[column],
  ]);
}

void main() {
  final random = math.Random(5);
  double from(double a, double b) => a + (b - a) * random.nextDouble();
  List<double> place(double side) => [
    for (var i = 0; i < 3; i++) from(-side, side),
  ];

  /// The cell that holds [p] in [view], or null outside of the screen.
  int? cellOf(Float32List view, List<double> p) {
    double row(int r) =>
        view[r] * p[0] + view[4 + r] * p[1] - view[8 + r] * p[2] + view[12 + r];
    final w = row(3), x = row(0) / w, y = row(1) / w;
    if (w < 0.05 || x.abs() > 1 || y.abs() > 1) return null;
    return LampCells.cellOf(x * 0.5 + 0.5, 0.5 - y * 0.5, w);
  }

  test('a cell names every lamp whose light reaches a place in it', () {
    var met = 0;
    for (var n = 0; n < 400; n++) {
      final view = _view(place(8), from(-3, 3), from(-1, 1));
      final cells = LampCells(Uint32List(LampCells.count))..clear();
      final q = Float64List.fromList(place(20)), reach = from(1, 16);
      cells.mark(7, q, null, reach, view);
      for (var k = 0; k < 200; k++) {
        final way = place(reach * 1.2);
        final far = math.sqrt(way.fold(0, (a, b) => a + b * b));
        final all = way.fold<double>(0, (a, b) => a + b.abs()) * 0.8;
        if (0.4 * far + 0.6 * all >= reach) continue;
        final cell = cellOf(view, [for (var i = 0; i < 3; i++) q[i] + way[i]]);
        if (cell == null) continue;
        met++;
        expect(cells.words[cell], 1 << 7, reason: '$q $way $reach');
      }
    }
    expect(met, greaterThan(1500));
  });

  test('a cell names a beam along all of its way', () {
    for (var n = 0; n < 200; n++) {
      final view = _view(place(8), from(-3, 3), from(-1, 1));
      final cells = LampCells(Uint32List(LampCells.count))..clear();
      final q = Float64List.fromList(place(20)),
          way = Float64List.fromList(place(20));
      cells.mark(0, q, way, 3, view);
      for (var k = 0; k <= 50; k++) {
        final cell = cellOf(view, [
          for (var i = 0; i < 3; i++) q[i] + way[i] * k / 50,
        ]);
        if (cell != null) expect(cells.words[cell], 1);
      }
    }
  });

  test('a small lamp is in few cells', () {
    final cells = LampCells(Uint32List(LampCells.count))..clear();
    cells.mark(
      3,
      Float64List.fromList([0, 0, 10]),
      null,
      2,
      _view([0, 0, 0], 0, 0),
    );
    expect(cells.words.where((w) => w != 0).length, lessThan(80));
  });
}
