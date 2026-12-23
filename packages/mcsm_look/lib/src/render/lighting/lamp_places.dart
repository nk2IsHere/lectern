// The places of the lamps in the triangles of a mesh, for a build-time mod's
// block lights (builder/block_lights.dart).
import 'dart:math' as math;
import 'dart:typed_data';

/// The numbers of a lamp in the list of [lampPlaces]. They are its place, the
/// direction in which its faces look with the share of them that does as its
/// length, the distance from its place within which it is itself and the count
/// of its blocks.
const lampStride = 8;

/// The most blocks of a lamp along an axis. A longer row or a surface of lava
/// becomes a lamp for each part.
const _part = 3;

/// The lamps of a batch that a mesh of any size gives at most, about.
const _most = 48;

/// Returns the lamps of the triangles [corners], three points of three numbers
/// each, in units of a block. A block that glows gives one lamp together with
/// the glowing blocks beside it, at the height [at] of them from 0 to 1 or in
/// their middle.
// alloc-cold: once per batch of a mesh that glows.
Float32List lampPlaces(Float32List corners, {double? at}) {
  final cells = <(int, int, int), _Cell>{};
  for (var i = 0; i + 8 < corners.length; i += 9) {
    double of(int corner, int axis) => corners[i + corner * 3 + axis];
    final c = [
      for (var k = 0; k < 3; k++) (of(0, k) + of(1, k) + of(2, k)) / 3,
    ];
    final a = [for (var k = 0; k < 3; k++) of(1, k) - of(0, k)];
    final b = [for (var k = 0; k < 3; k++) of(2, k) - of(0, k)];
    final n = [
      (a[1] * b[2] - a[2] * b[1]) / 2,
      (a[2] * b[0] - a[0] * b[2]) / 2,
      (a[0] * b[1] - a[1] * b[0]) / 2,
    ];
    final area = math.sqrt(n[0] * n[0] + n[1] * n[1] + n[2] * n[2]);
    if (area < 1e-6) continue;
    // A point under the face is in the block that the face belongs to.
    final cell =
        cells[(
              (c[0] - 0.05 * n[0] / area).floor(),
              (c[1] - 0.05 * n[1] / area).floor(),
              (c[2] - 0.05 * n[2] / area).floor(),
            )] ??=
            _Cell();
    cell.area += area;
    for (var k = 0; k < 3; k++) {
      cell.normal[k] += n[k];
      for (var corner = 0; corner < 3; corner++) {
        cell.low[k] = math.min(cell.low[k], of(corner, k));
        cell.high[k] = math.max(cell.high[k], of(corner, k));
      }
    }
  }
  final part = math.max(_part, math.sqrt(cells.length / _most).ceil());
  final out = <double>[];
  while (cells.isNotEmpty) {
    final group = _touching(cells);
    final low = [
      for (var k = 0; k < 3; k++)
        group.keys.map((c) => _axis(c, k)).reduce(math.min),
    ];
    final parts = <(int, int, int), List<_Cell>>{};
    for (final MapEntry(key: c, value: cell) in group.entries) {
      (parts[(
                (c.$1 - low[0]) ~/ part,
                (c.$2 - low[1]) ~/ part,
                (c.$3 - low[2]) ~/ part,
              )] ??=
              [])
          .add(cell);
    }
    for (final p in parts.values) {
      out.addAll(_lamp(p, at));
    }
  }
  return Float32List.fromList(out);
}

/// The lamp of a glowing column in the box [box], its least and then its
/// greatest corner. It stands near the lower end, where the ground is.
// alloc-cold: once per mesh of a beam.
Float32List columnPlaces(List<double> box) => Float32List.fromList([
  (box[0] + box[3]) / 2,
  box[1] + math.min(3.0, (box[4] - box[1]) / 2),
  (box[2] + box[5]) / 2,
  0,
  0,
  0,
  (box[3] - box[0]) / 2,
  1,
]);

// alloc-cold: once per mesh of a beam.
/// The least and then the greatest corner of the points [corners].
List<double> boxOf(Float32List corners) {
  final box = [1e9, 1e9, 1e9, -1e9, -1e9, -1e9];
  for (var i = 0; i < corners.length; i++) {
    box[i % 3] = math.min(box[i % 3], corners[i]);
    box[3 + i % 3] = math.max(box[3 + i % 3], corners[i]);
  }
  return box;
}

int _axis((int, int, int) c, int k) => switch (k) {
  0 => c.$1,
  1 => c.$2,
  _ => c.$3,
};

/// Takes a cell of [cells] out with every cell that touches it or another
/// one of the group.
// alloc-cold: as [lampPlaces].
Map<(int, int, int), _Cell> _touching(Map<(int, int, int), _Cell> cells) {
  final group = <(int, int, int), _Cell>{};
  final open = [cells.keys.first];
  group[open.first] = cells.remove(open.first)!;
  while (open.isNotEmpty) {
    final (x, y, z) = open.removeLast();
    for (var i = 0; i < 27; i++) {
      final beside = (x + i % 3 - 1, y + i ~/ 3 % 3 - 1, z + i ~/ 9 - 1);
      final cell = cells.remove(beside);
      if (cell == null) continue;
      group[beside] = cell;
      open.add(beside);
    }
  }
  return group;
}

// alloc-cold: as [lampPlaces].
List<double> _lamp(List<_Cell> cells, double? at) {
  final all = _Cell();
  for (final c in cells) {
    all.area += c.area;
    for (var k = 0; k < 3; k++) {
      all.normal[k] += c.normal[k];
      all.low[k] = math.min(all.low[k], c.low[k]);
      all.high[k] = math.max(all.high[k], c.high[k]);
    }
  }
  final facing = [for (final n in all.normal) n / all.area];
  final share = math.sqrt(
    facing[0] * facing[0] + facing[1] * facing[1] + facing[2] * facing[2],
  );
  final half = [for (var k = 0; k < 3; k++) (all.high[k] - all.low[k]) / 2];
  // A lamp in a wall lights from before its face, one in the air from its
  // middle.
  var out = 0.0;
  if (share > 0.3) {
    for (var k = 0; k < 3; k++) {
      out += (facing[k] / share).abs() * half[k];
    }
    out += 0.2;
  }
  return [
    for (var k = 0; k < 3; k++)
      (k == 1 && at != null
              ? all.low[k] + at * (all.high[k] - all.low[k])
              : (all.low[k] + all.high[k]) / 2) +
          (share > 0.3 ? facing[k] / share * out : 0),
    ...facing,
    math.sqrt(half[0] * half[0] + half[1] * half[1] + half[2] * half[2]) + out,
    cells.length.toDouble(),
  ];
}

/// The faces of a block that glows.
final class _Cell {
  // alloc-cold: as [lampPlaces].
  _Cell();
  final normal = [0.0, 0.0, 0.0];
  final low = [1e9, 1e9, 1e9], high = [-1e9, -1e9, -1e9];
  double area = 0;
}
