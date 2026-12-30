// The places of a scene at which a body can stand.
import 'dart:math' as math;
import 'dart:typed_data';

import 'space_body.dart';
import 'space_grid.dart';

/// The marks of a place, one bit each.
abstract final class PlaceMark {
  /// A body there is in lava or in water.
  static const lava = 1, water = 2;

  /// The ground falls away beside the place, deeper than a walker goes
  /// (`SpaceWays.linksOf`).
  static const edge = 4;

  /// The place is on the walk boxes of the game, or within the limits that a
  /// mod sets. The caller fills them ([SpaceFloors.mark]).
  static const boxes = 8, limits = 16;
}

/// The places of a grid at which a body has ground and room, in columns
/// [spacing] units apart. A column has a place for each floor, the highest one
/// first. The columns are on the edges and in the middle of the blocks, thus a
/// gap of one block has one in its middle.
final class SpaceFloors {
  SpaceFloors({
    required this.x0,
    required this.z0,
    required this.spacing,
    required this.nx,
    required this.nz,
    required this.first,
    required this.heights,
    required this.rooms,
    required this.marks,
    Int32List? last,
    Int32List? columns,
  }) : assert(first.length == nx * nz + 1),
       _columns = columns,
       last = last ?? Int32List.sublistView(first, 1);

  // alloc-cold: once per scene, off the frame.
  /// Finds the places of a body of [height] with a half width of [half] in
  /// [grid].
  factory SpaceFloors.of(
    SpaceGrid grid, {
    double spacing = 0.5,
    double half = SpaceBody.halfWidth,
    double height = SpaceBody.tall,
  }) {
    final scan = FloorScan(grid, spacing, half, height);
    final nx = (grid.nx * grid.cell / spacing).round() + 1;
    final nz = (grid.nz * grid.cell / spacing).round() + 1;
    final first = Int32List(nx * nz + 1);
    for (var k = 0; k < nz; k++) {
      for (var i = 0; i < nx; i++) {
        first[i + nx * k] = scan.count;
        scan.column(i, k);
      }
    }
    first[nx * nz] = scan.count;
    return SpaceFloors(
      x0: grid.x0,
      z0: grid.z0,
      spacing: spacing,
      nx: nx,
      nz: nz,
      first: first,
      heights: Float32List.sublistView(scan.heights, 0, scan.count),
      rooms: Float32List.sublistView(scan.rooms, 0, scan.count),
      marks: Uint8List.sublistView(scan.marks, 0, scan.count),
    );
  }

  /// The place of the first column, and the columns along x and z.
  final double x0, z0, spacing;
  final int nx, nz;

  /// The number of the first place of each column i + [nx] * k, and the count
  /// of all places at the end.
  final Int32List first;

  /// The number after the last place of each column.
  final Int32List last;

  /// The height of each place, the free height above it, infinity in the open,
  /// and its marks ([PlaceMark]).
  final Float32List heights, rooms;
  final Uint8List marks;

  int get count => heights.length;

  /// The column of each place.
  late final Int32List columns = _columns ?? _columnsOf();
  final Int32List? _columns;

  // alloc-cold: once per scene.
  Int32List _columnsOf() {
    final out = Int32List(count);
    for (var c = 0; c < nx * nz; c++) {
      out.fillRange(first[c], last[c], c);
    }
    return out;
  }

  // A whole number times a double is boxed, but not one plus 0.0.
  double xOf(int column) => x0 + (column % nx + 0.0) * spacing;
  double zOf(int column) => z0 + (column ~/ nx + 0.0) * spacing;

  /// The column next to [x], [z], or -1 outside.
  int columnAt(double x, double z) {
    // `round` makes a box on its way, and `floor` does not.
    final i = ((x - x0) / spacing + 0.5).floor();
    final k = ((z - z0) / spacing + 0.5).floor();
    return i < 0 || k < 0 || i >= nx || k >= nz ? -1 : i + nx * k;
  }

  /// The highest place of [column] at or below [y], or -1.
  int below(int column, double y) {
    for (var p = first[column]; p < last[column]; p++) {
      if (heights[p] <= y) return p;
    }
    return -1;
  }

  /// The place next to [x], [y], [z], or -1 without one within [around] units.
  /// A place up to [up] above [y] counts and one up to [down] below it.
  @pragma('vm:prefer-inline')
  int at(
    double x,
    double y,
    double z, {
    double around = 1.5,
    double up = 0.6,
    double down = 4,
  }) => _at(x, y, z, around, up, down);

  int _at(double x, double y, double z, double around, double up, double down) {
    // `round` makes a box on its way, and `floor` does not.
    final i = ((x - x0) / spacing + 0.5).floor();
    final k = ((z - z0) / spacing + 0.5).floor();
    final rings = (around / spacing).ceil();
    var best = -1, least = around * around + 1e-9;
    for (var r = 0; r <= rings; r++) {
      // A nearer ring has the nearer place.
      final inner = (r - 1.0) * spacing;
      if (best >= 0 && inner * inner > least) break;
      for (var dk = -r; dk <= r; dk++) {
        final ring = dk == -r || dk == r;
        for (var di = -r; di <= r; di += ring || r == 0 ? 1 : 2 * r) {
          final ci = i + di, ck = k + dk;
          if (ci < 0 || ck < 0 || ci >= nx || ck >= nz) continue;
          final p = below(ci + nx * ck, y + up);
          if (p < 0 || heights[p] < y - down) continue;
          final ex = x0 + (ci + 0.0) * spacing - x;
          final ez = z0 + (ck + 0.0) * spacing - z;
          final d = ex * ex + ez * ez;
          if (d < least) {
            least = d;
            best = p;
          }
        }
      }
    }
    return best;
  }

  /// Whether the place next to [x], [y], [z] has no mark of [never] and all
  /// marks of [only]. A spot without a place beside it has nothing against it.
  @pragma('vm:prefer-inline')
  bool allows(
    double x,
    double y,
    double z, {
    required int never,
    required int only,
  }) => _allows(x, y, z, never, only);

  bool _allows(double x, double y, double z, int never, int only) {
    final p = at(x, y, z, around: spacing);
    return p < 0 || marks[p] & never == 0 && marks[p] & only == only;
  }

  // alloc-cold: once per place that a mod sets up.
  /// Sets the mark [bit] on the places for which [test] is true and takes it
  /// from the others.
  void mark(int bit, bool Function(double x, double y, double z) test) {
    for (var c = 0; c < nx * nz; c++) {
      for (var p = first[c]; p < last[c]; p++) {
        marks[p] = test(xOf(c), heights[p], zOf(c))
            ? marks[p] | bit
            : marks[p] & ~bit;
      }
    }
  }
}

/// Finds the places of one column after the other.
final class FloorScan {
  FloorScan(this.g, this.spacing, this.half, this.height);
  final SpaceGrid g;
  final double spacing, half, height;
  int count = 0;
  var heights = Float32List(1 << 14), rooms = Float32List(1 << 14);
  var marks = Uint8List(1 << 14);

  /// The cells under a body in the way of its height, by their height.
  late final _tops = Float64List(g.ny), _liquids = Uint8List(g.ny);

  /// Adds the places of the column [i], [k], the highest one first.
  void column(int i, int k) {
    final x = i * spacing / g.cell, z = k * spacing / g.cell;
    final r = half / g.cell;
    final lx = math.max(0, (x - r + 0.02).floor());
    final hx = math.min(g.nx - 1, (x + r - 0.02).floor());
    final lz = math.max(0, (z - r + 0.02).floor());
    final hz = math.min(g.nz - 1, (z + r - 0.02).floor());
    // The bricks that have a surface under the body.
    var low = g.ny, high = -1;
    for (var bz = lz >> 3; bz <= hz >> 3; bz++) {
      for (var bx = lx >> 3; bx <= hx >> 3; bx++) {
        for (var by = 0; by < g.by; by++) {
          if (g.index[bx + g.bx * (by + g.by * bz)] == 0) continue;
          low = math.min(low, by * 8);
          high = math.max(high, by * 8 + 7);
        }
      }
    }
    if (high < 0) return;
    _tops.fillRange(low, high + 1, -1);
    _liquids.fillRange(low, high + 1, 0);
    for (var cz = lz; cz <= hz; cz++) {
      for (var cx = lx; cx <= hx; cx++) {
        final column = (cx >> 3) + g.bx * g.by * (cz >> 3);
        for (var b = low >> 3; b <= high >> 3; b++) {
          final at = g.index[column + g.bx * b];
          if (at == 0) continue;
          final from = (at - 1) << 9 | (cz & 7) << 6 | (cx & 7);
          for (var y = 0; y < 8; y++) {
            final v = g.bricks[from | y << 3];
            if (v == 0) continue;
            final kind = v >> 5, cy = b << 3 | y;
            if ((SpaceKind.body >> kind) & 1 != 0) {
              final top = cy + SpaceGrid.topOf(v);
              if (top > _tops[cy]) _tops[cy] = top;
            } else if ((SpaceKind.liquid >> kind) & 1 != 0) {
              _liquids[cy] |= kind == SpaceKind.lava
                  ? PlaceMark.lava
                  : PlaceMark.water;
            }
          }
        }
      }
    }
    // Down from the top, each surface with enough room above it is a place.
    var ceiling = double.infinity;
    for (var cy = high; cy >= low; cy--) {
      final top = _tops[cy];
      if (top < 0) continue;
      final room = (ceiling - top) * g.cell;
      if (room >= height - 0.01) _add(top, room, high);
      ceiling = cy.toDouble();
    }
  }

  void _add(double top, double room, int high) {
    if (count == heights.length) {
      heights = Float32List(count * 2)..setAll(0, heights);
      rooms = Float32List(count * 2)..setAll(0, rooms);
      marks = Uint8List(count * 2)..setAll(0, marks);
    }
    // The surface of a liquid is one layer of cells. A body stands in it when
    // the layer is between its feet and its head.
    var liquid = 0;
    final to = math.min(high, (top + height / g.cell).floor());
    for (var cy = top.floor(); cy <= to; cy++) {
      liquid |= _liquids[cy];
    }
    heights[count] = g.y0 + top * g.cell;
    rooms[count] = room;
    marks[count++] = liquid;
  }
}
