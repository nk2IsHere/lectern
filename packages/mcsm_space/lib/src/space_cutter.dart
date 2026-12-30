// The cut of triangles into the cells of a space, off the frame.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:lectern_mod/space.dart';
import 'package:vector_math/vector_math_64.dart';

/// Triangles in units of the scene, all of one kind of [SpaceKind].
typedef SpaceSurface = ({
  Float32List positions,
  Uint32List indices,

  /// The normal of each vertex, whose side is the front of a triangle, or null
  /// for counter-clockwise fronts.
  Float32List? normals,
  int kind,

  /// Whether crossed planes of it are plants, which stop nobody.
  bool cutOut,
});

// alloc-cold: once per scene, in an isolate of its own.
/// Cuts the part of [surfaces] between [low] and [high] into cells of [cell]
/// units. Returns null without a surface there.
///
/// A cell just inside of a surface is marked. Its byte has the height at which
/// the surfaces in it end, thus a floor keeps its height to a 32nd of a cell.
/// A side of a wall that is not on the edge of a cell moves to one, by a third
/// of a cell into the wall or by the rest of the cell out of it.
SpaceGrid? cutSpace(
  List<SpaceSurface> surfaces, {
  required Vector3 low,
  required Vector3 high,
  double cell = 0.25,
}) {
  final shift = _shiftOf(surfaces, low, high);
  final n = List.filled(3, 0), origin = Vector3.zero();
  final brick = 8 * cell;
  for (var a = 0; a < 3; a++) {
    origin[a] = (low[a] - shift[a]).floorToDouble() + shift[a];
    n[a] = math.max(1, ((high[a] - origin[a]) / brick).ceil());
  }
  final b = _Builder(origin, cell, n[0], n[1], n[2]);
  for (final undersides in const [false, true]) {
    for (final s in surfaces) {
      b.mark(s, undersides: undersides);
    }
  }
  return b.finish();
}

/// The place of the scene's blocks within a unit on each axis. Most flat sides
/// of a scene are on the edges of its blocks. A scene can have parts beside
/// that grid, thus the most frequent place counts and not the mean.
Vector3 _shiftOf(List<SpaceSurface> surfaces, Vector3 low, Vector3 high) {
  const bins = 64;
  final area = List.generate(3, (_) => Float64List(bins));
  final off = List.generate(3, (_) => Float64List(bins));
  final t = _Triangle();
  for (final s in surfaces) {
    for (var i = 0; i + 2 < s.indices.length; i += 3) {
      if (!t.take(s, i) || !t.meets(low, high)) continue;
      final a = t.axis;
      if (t.n[a].abs() < 0.99) continue;
      final at = t.a[a] - t.a[a].floorToDouble();
      // One surface over the whole scene is not more than a street.
      final w = math.min(t.area, 32.0), bin = (at * bins).round() % bins;
      area[a][bin] += w;
      off[a][bin] += w * (at - bin / bins - (at * bins).round() ~/ bins);
    }
  }
  final out = Vector3.zero();
  for (var a = 0; a < 3; a++) {
    var best = 0;
    for (var i = 1; i < bins; i++) {
      if (area[a][i] > area[a][best]) best = i;
    }
    if (area[a][best] > 0) {
      out[a] = best / bins + off[a][best] / area[a][best];
    }
  }
  return out;
}

/// A triangle of a surface with its front.
final class _Triangle {
  final a = Vector3.zero(), b = Vector3.zero(), c = Vector3.zero();
  final n = Vector3.zero();
  final _e1 = Vector3.zero(), _e2 = Vector3.zero();
  double area = 0;

  /// The axis that the triangle faces the most.
  int axis = 0;

  /// Takes the triangle at [at] of the indices of [s]. Returns false for one
  /// without an area.
  bool take(SpaceSurface s, int at) {
    final p = s.positions, i0 = s.indices[at];
    final i1 = s.indices[at + 1], i2 = s.indices[at + 2];
    a.setValues(p[i0 * 3], p[i0 * 3 + 1], p[i0 * 3 + 2]);
    b.setValues(p[i1 * 3], p[i1 * 3 + 1], p[i1 * 3 + 2]);
    c.setValues(p[i2 * 3], p[i2 * 3 + 1], p[i2 * 3 + 2]);
    _e1
      ..setFrom(b)
      ..sub(a);
    _e2
      ..setFrom(c)
      ..sub(a);
    _e1.crossInto(_e2, n);
    area = n.length * 0.5;
    if (area <= 1e-9) return false;
    n.scale(0.5 / area);
    if (s.normals case final f?) {
      var side = 0.0;
      for (final i in [i0, i1, i2]) {
        side += f[i * 3] * n.x + f[i * 3 + 1] * n.y + f[i * 3 + 2] * n.z;
      }
      if (side < 0) n.negate();
    }
    final x = n.x.abs(), y = n.y.abs(), z = n.z.abs();
    axis = y >= x && y >= z
        ? 1
        : x >= z
        ? 0
        : 2;
    return true;
  }

  bool meets(Vector3 low, Vector3 high) {
    for (var k = 0; k < 3; k++) {
      if (math.max(a[k], math.max(b[k], c[k])) < low[k] ||
          math.min(a[k], math.min(b[k], c[k])) > high[k]) {
        return false;
      }
    }
    return true;
  }
}

final class _Builder {
  _Builder(this.origin, this.cell, this.bx, this.by, this.bz)
    : _index = Int32List(bx * by * bz),
      _high =
          origin + Vector3(bx * 8.0 * cell, by * 8.0 * cell, bz * 8.0 * cell);
  final Vector3 origin, _high;
  final double cell;
  final int bx, by, bz;
  final Int32List _index;
  var _bricks = Uint8List(256 * SpaceGrid.brickCells);
  int _count = 0;

  /// The part of a cell that a surface has to go into it to count.
  static const _least = 0.04;

  /// How far inside of a wall or of a ceiling its cell is taken, and inside of
  /// a floor, in cells. The first one also leaves out what hangs on a wall.
  static const _inside = 0.3, _under = 0.02;

  /// The corners of the triangle in cells, by the axis across and the two along
  /// it.
  final _d = Float64List(3), _u = Float64List(3), _v = Float64List(3);
  final _cell = Int32List(3);

  /// Marks the cells of [s], those of its [undersides] or of all its other
  /// triangles. An underside comes last, as it does not say where the thing
  /// above it ends. It leaves the height of a cell that has one.
  void mark(SpaceSurface s, {required bool undersides}) {
    final t = _Triangle(), n = t.n;
    for (var i = 0; i + 2 < s.indices.length; i += 3) {
      if (!t.take(s, i) || !t.meets(origin, _high)) continue;
      final a = t.axis;
      if ((a == 1 && n.y < 0) != undersides) continue;
      // Crossed planes are plants, but for those that cover a view.
      final crossed = s.cutOut && n[a].abs() < 0.9;
      if (crossed && s.kind != SpaceKind.veil) continue;
      _fill(t, s.kind);
    }
  }

  void _fill(_Triangle t, int kind) {
    final a = t.axis, by = 1 / cell;
    final u = (a + 1) % 3, w = (a + 2) % 3;
    final side = t.n[a] > 0 ? -1.0 : 1.0;
    final floor = a == 1 && side < 0;
    final into = side * (floor ? _under : _inside);
    for (final (k, p) in [t.a, t.b, t.c].indexed) {
      _d[k] = (p[a] - origin[a]) * by;
      _u[k] = (p[u] - origin[u]) * by;
      _v[k] = (p[w] - origin[w]) * by;
    }
    final least = math.min(_d[0], math.min(_d[1], _d[2]));
    final most = math.max(_d[0], math.max(_d[1], _d[2]));
    // The distance across the triangle at the place u, v.
    final slopeU = -t.n[u] / t.n[a], slopeV = -t.n[w] / t.n[a];
    final wide = (slopeU.abs() + slopeV.abs()) / 2;
    double across(double pu, double pv) =>
        _d[0] + (pu - _u[0]) * slopeU + (pv - _v[0]) * slopeV;
    final size = [bx * 8, this.by * 8, bz * 8];
    final low = math.min(_v[0], math.min(_v[1], _v[2]));
    final high = math.max(_v[0], math.max(_v[1], _v[2]));
    // The highest place of a side, whose end can be within a cell.
    final top = math.max(t.a.y, math.max(t.b.y, t.c.y)) * by - origin.y * by;
    final jh = math.min(size[w] - 1, _last(low, high));
    for (var j = math.max(0, _first(low, high)); j <= jh; j++) {
      _spanAt(j.toDouble(), j + 1.0);
      if (_from > _to) continue;
      final ih = math.min(size[u] - 1, _last(_from, _to));
      for (var i = math.max(0, _first(_from, _to)); i <= ih; i++) {
        final d = across(i + 0.5, j + 0.5);
        final near = math.max(least, d - wide), far = math.min(most, d + wide);
        final kl = math.max(0, (near + into).floor());
        final kh = math.min(size[a] - 1, (far + into).floor());
        for (var k = kl; k <= kh; k++) {
          _cell[a] = k;
          _cell[u] = i;
          _cell[w] = j;
          if (a != 1) {
            _put(kind, top);
          } else if (floor) {
            _put(kind, far);
          } else {
            _put(kind, k + 1.0, isUnderside: true);
          }
        }
      }
    }
  }

  /// The first and the last cell of the span [from] to [to]. A surface that is
  /// thinner than what counts has the cell of its middle.
  static int _first(double from, double to) => to - from <= 2 * _least
      ? ((from + to) / 2).floor()
      : (from + _least).floor();
  static int _last(double from, double to) => to - from <= 2 * _least
      ? ((from + to) / 2).floor()
      : (to - _least).ceil() - 1;

  double _from = 0, _to = 0;

  /// Finds the span of the triangle along u between the lines v = [low] and
  /// v = [high].
  void _spanAt(double low, double high) {
    _from = double.infinity;
    _to = double.negativeInfinity;
    for (var k = 0; k < 3; k++) {
      final m = k == 2 ? 0 : k + 1;
      final v = _v[k], w = _v[m], u = _u[k], du = _u[m] - u;
      if (v >= low && v <= high) _widen(u);
      if (v == w) continue;
      for (var e = 0; e < 2; e++) {
        final s = ((e == 0 ? low : high) - v) / (w - v);
        if (s >= 0 && s <= 1) _widen(u + du * s);
      }
    }
  }

  void _widen(double u) {
    if (u < _from) _from = u;
    if (u > _to) _to = u;
  }

  /// Marks the cell [_cell] with [kind] up to the height [top] in cells.
  void _put(int kind, double top, {bool isUnderside = false}) {
    final x = _cell[0], y = _cell[1], z = _cell[2];
    final at = (x >> 3) + bx * ((y >> 3) + by * (z >> 3));
    var b = _index[at];
    if (b == 0) {
      b = _index[at] = ++_count;
      if (b * SpaceGrid.brickCells > _bricks.length) {
        _bricks = Uint8List(_bricks.length * 2)..setAll(0, _bricks);
      }
    }
    final c = (b - 1) << 9 | (z & 7) << 6 | (y & 7) << 3 | (x & 7);
    final own = kind << 5 | ((top - y) * 32).round().clamp(1, 32) - 1;
    final had = _bricks[c];
    // The first kind stays, with its highest surface.
    if (had == 0 ||
        own >> 5 < had >> 5 ||
        own >> 5 == had >> 5 && own > had && !isUnderside) {
      _bricks[c] = own;
    }
  }

  SpaceGrid? finish() => _count == 0
      ? null
      : SpaceGrid(
          x0: origin.x,
          y0: origin.y,
          z0: origin.z,
          cell: cell,
          bx: bx,
          by: by,
          bz: bz,
          index: _index,
          bricks: Uint8List.sublistView(
            _bricks,
            0,
            _count * SpaceGrid.brickCells,
          ),
        );
}
