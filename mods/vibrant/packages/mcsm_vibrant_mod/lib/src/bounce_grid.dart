// The cells of a scene for the bounce light. The world is cut into cells that
// line up with its blocks. A cell just inside a surface is marked with its
// colour, and each of its sides towards the open has a number. The light of the
// surroundings is kept for each of these sides.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:prismarine_gi/prismarine_gi.dart' show GiMesh;
import 'package:vector_math/vector_math_64.dart';

/// The cells of a scene as one buffer of words.
///
/// The first word of each cell has the Chebyshev distance to the next marked
/// or solid cell in its low byte, and for a marked one its mark above it,
/// counted from 1. 0 there is a cell inside of a closed part. Two words per mark
/// follow at [marksAt]. The first has the square roots of red, green, blue and
/// of a sixteenth of the emission in a byte each. The second is the number of
/// the first open side with the mask of the open sides above bit [maskAt], or
/// [glass]. One word per side follows at [sidesAt], its cell with the side
/// above bit [sideAt].
class BounceGrid {
  /// The cells of [words], as [of] made them.
  BounceGrid({
    required this.origin,
    required this.cell,
    required this.nx,
    required this.ny,
    required this.nz,
    required this.words,
    required this.marksAt,
    required this.sidesAt,
    required this.sides,
    required this.low,
    required this.high,
  });

  final Vector3 origin;
  final double cell;
  final int nx, ny, nz;
  final Uint32List words;
  final int marksAt, sidesAt;

  /// The number of open sides.
  final int sides;

  /// The lowest and the highest place with the whole light of the cells. It ends
  /// within [ends] units behind them, which are inside of the cells where these
  /// cut the scene.
  final Vector3 low, high;
  static const ends = 8.0;

  static const maskAt = 26, sideAt = 28, glass = 0x3ffffff;

  int get cells => nx * ny * nz;

  /// The distance in cells from [x], [y], [z] in world units to the next
  /// marked or solid cell, 255 outside of the grid.
  int clearance(double x, double y, double z) {
    final cx = ((x - origin.x) / cell).floor();
    final cy = ((y - origin.y) / cell).floor();
    final cz = ((z - origin.z) / cell).floor();
    if (cx < 0 || cy < 0 || cz < 0 || cx >= nx || cy >= ny || cz >= nz) {
      return 255;
    }
    return words[cx + nx * (cy + ny * cz)] & 0xff;
  }

  // alloc-cold: once per scene, in an isolate of its own.
  /// Cuts the part of [meshes] between [min] and [max] into at most about
  /// [most] cells of a half, one or two units, the smallest that fits the whole
  /// part, as the meshes that a scene shows change with its story. A part that
  /// [grows] then takes in as much around it as these cells still allow, since a
  /// wall in the view without cells has the light of the scene itself. A mesh of
  /// [panes] lets the light through and tints it. Returns null without a mesh
  /// there.
  static BounceGrid? of(
    List<GiMesh> meshes, {
    List<GiMesh> panes = const [],
    Vector3? min,
    Vector3? max,
    int most = 6000000,
    bool grows = false,
  }) {
    final lo = Vector3.all(double.infinity), hi = Vector3.all(-double.infinity);
    for (final m in meshes) {
      m.bounds(lo, hi);
    }
    final first = lo.clone(), last = hi.clone();
    final size = (max ?? hi) - (min ?? lo);
    final cell = cellOf(size.x, size.y, size.z, most);
    void clip(double more) {
      final m = Vector3.all(more);
      if (min != null) Vector3.max(first, min - m, lo);
      if (max != null) Vector3.min(last, max + m, hi);
    }

    clip(0);
    if (!(lo.x <= hi.x && lo.y <= hi.y && lo.z <= hi.z)) return null;
    if (grows) {
      var more = 0.0;
      for (var step = 1024.0; step >= 1; step /= 2) {
        clip(more + step);
        final all = hi - lo;
        final n =
            _count(all.x, cell) * _count(all.y, cell) * _count(all.z, cell);
        if (n <= most) more += step;
      }
      clip(more);
    }
    int count(int axis) => _count(hi[axis] - lo[axis], cell);
    // Two free cells on each side let rays and the flood around the scene. The
    // cell inside of the outermost surface is one of them.
    final shift = _shiftOf(meshes, cell, lo, hi);
    final origin = Vector3.zero();
    for (var a = 0; a < 3; a++) {
      origin[a] =
          ((lo[a] - shift[a]) / cell).floor() * cell + shift[a] - 2 * cell;
    }
    final b = _Builder(origin, cell, count(0), count(1), count(2));
    for (final m in meshes) {
      b.mark(m, pane: false);
    }
    for (final m in panes) {
      b.mark(m, pane: true);
    }
    final low = lo.clone(), high = hi.clone();
    for (var a = 0; a < 3; a++) {
      // A thin part has its light in the middle.
      final into = math.min(ends, (hi[a] - lo[a]) / 2);
      if (lo[a] > first[a]) low[a] += into;
      if (hi[a] < last[a]) high[a] -= into;
    }
    return b.finish(low, high);
  }

  /// The width of the cells of a part of [x] by [y] by [z] units, the smallest
  /// with at most [most] of them.
  static double cellOf(double x, double y, double z, int most) {
    var cell = 0.5;
    while (_count(x, cell) * _count(y, cell) * _count(z, cell) > most) {
      cell *= 2;
    }
    return cell;
  }

  static int _count(double size, double cell) => (size / cell).ceil() + 5;

  /// The place of the block grid in a cell. Most flat sides of a scene lie on it.
  static Vector3 _shiftOf(
    List<GiMesh> meshes,
    double cell,
    Vector3 lo,
    Vector3 hi,
  ) {
    final c = Float64List(3), s = Float64List(3);
    final t = _Triangle();
    for (final m in meshes) {
      for (var i = 0; i + 2 < m.indices.length; i += 3) {
        if (!t.take(m, i)) continue;
        for (var a = 0; a < 3; a++) {
          if (t.n[a].abs() < 0.99) continue;
          final turn = t.a[a] / cell * 2 * math.pi;
          c[a] += math.cos(turn) * t.area;
          s[a] += math.sin(turn) * t.area;
        }
      }
    }
    return Vector3(
      _turn(c, s, 0) * cell,
      _turn(c, s, 1) * cell,
      _turn(c, s, 2) * cell,
    );
  }

  /// The mean turn of axis [a] as a share of a cell.
  static double _turn(Float64List c, Float64List s, int a) =>
      c[a] == 0 && s[a] == 0 ? 0 : math.atan2(s[a], c[a]) / (2 * math.pi);
}

/// A triangle of a mesh with its front.
class _Triangle {
  final a = Vector3.zero(), e1 = Vector3.zero(), e2 = Vector3.zero();
  final n = Vector3.zero();
  double area = 0;
  int i0 = 0, i1 = 0, i2 = 0;

  /// Takes the triangle at [at] of the indices of [m]. Returns false for one
  /// without an area.
  bool take(GiMesh m, int at) {
    final p = m.positions;
    i0 = m.indices[at];
    i1 = m.indices[at + 1];
    i2 = m.indices[at + 2];
    a.setValues(p[i0 * 3], p[i0 * 3 + 1], p[i0 * 3 + 2]);
    e1.setValues(p[i1 * 3] - a.x, p[i1 * 3 + 1] - a.y, p[i1 * 3 + 2] - a.z);
    e2.setValues(p[i2 * 3] - a.x, p[i2 * 3 + 1] - a.y, p[i2 * 3 + 2] - a.z);
    e1.crossInto(e2, n);
    area = n.length * 0.5;
    if (area <= 1e-9) return false;
    n.scale(0.5 / area);
    if (m.normals case final f?) {
      var side = 0.0;
      for (final i in [i0, i1, i2]) {
        side += f[i * 3] * n.x + f[i * 3 + 1] * n.y + f[i * 3 + 2] * n.z;
      }
      if (side < 0) n.negate();
    }
    return true;
  }
}

class _Builder {
  _Builder(this.origin, this.cell, this.nx, this.ny, this.nz)
    : _markOf = Int32List(nx * ny * nz),
      _distance = Uint8List(nx * ny * nz);
  final Vector3 origin;
  final double cell;
  final int nx, ny, nz;

  /// The mark of each cell, counted from 1.
  final Int32List _markOf;
  final Uint8List _distance;

  /// The sums of each mark: the area, the colour, the emission and the area of
  /// panes.
  static const _fields = 6;
  var _sums = Float32List(_fields * 65536);
  int _marks = 0;

  /// The least and the greatest place of each mark's surfaces in its cell, from
  /// 0 to 1 on each axis.
  static const _ends = 6;
  var _reach = Float32List(_ends * 65536);

  /// The least way that the surfaces of a block take in its cell on two axes.
  static const _wide = 0.5;

  /// Whether a small thing such as a button, a torch or a post stands alone in
  /// the cell of the mark [id]. As a block it would close the wall behind it,
  /// whose light and contact would then differ from the wall around.
  bool _isThin(int id) {
    var wide = 0;
    for (var a = 0; a < 3; a++) {
      final o = id * _ends + a;
      if (_reach[o + 3] - _reach[o] >= _wide) wide++;
    }
    return wide < 2;
  }

  /// How far inside of a surface its cell is taken, in cells.
  static const _inside = 0.3;

  /// The least area of the surfaces in a cell that is marked, in sides of a
  /// cell. Rods and fences leave the light through.
  static const _least = 0.2;

  void mark(GiMesh m, {required bool pane}) {
    final t = _Triangle(), n = t.n;
    final uv = m.uvs, tex = m.texture, f = m.color, emission = m.emission;
    for (var i = 0; i + 2 < m.indices.length; i += 3) {
      if (!t.take(m, i)) continue;
      // Crossed planes with holes are grass and flowers. They would hide the
      // ground that they stand on.
      final flat = math.max(n.x.abs(), math.max(n.y.abs(), n.z.abs()));
      if (m.alphaCutoff > 0 && flat < 0.9) continue;
      final edge = math.max(
        t.e1.length,
        math.max(t.e2.length, (t.e2 - t.e1).length),
      );
      final steps = math.max(1, (edge / (cell * 0.4)).ceil());
      final w = t.area / (steps * steps);
      // The middles of the steps * steps small triangles.
      for (var si = 0; si < steps; si++) {
        for (var sj = 0; sj < steps - si; sj++) {
          for (var half = 0; half < (sj < steps - si - 1 ? 2 : 1); half++) {
            final s = (si + (half == 0 ? 1 / 3 : 2 / 3)) / steps;
            final r = (sj + (half == 0 ? 1 / 3 : 2 / 3)) / steps;
            final x = t.a.x + t.e1.x * s + t.e2.x * r - n.x * _inside * cell;
            final y = t.a.y + t.e1.y * s + t.e2.y * r - n.y * _inside * cell;
            final z = t.a.z + t.e1.z * s + t.e2.z * r - n.z * _inside * cell;
            final cx = ((x - origin.x) / cell).floor();
            final cy = ((y - origin.y) / cell).floor();
            final cz = ((z - origin.z) / cell).floor();
            if (cx < 1 || cy < 1 || cz < 1) continue;
            if (cx >= nx - 1 || cy >= ny - 1 || cz >= nz - 1) continue;
            var red = f[0], green = f[1], blue = f[2];
            if (tex != null && uv != null) {
              double at(int c) =>
                  uv[t.i0 * 2 + c] +
                  (uv[t.i1 * 2 + c] - uv[t.i0 * 2 + c]) * s +
                  (uv[t.i2 * 2 + c] - uv[t.i0 * 2 + c]) * r;
              final p = tex.at(at(0), at(1)), px = tex.rgba;
              if (m.alphaCutoff > 0 && px[p + 3] * f[3] < m.alphaCutoff) {
                continue;
              }
              red *= px[p];
              green *= px[p + 1];
              blue *= px[p + 2];
            }
            final c = cx + nx * (cy + ny * cz);
            var id = _markOf[c];
            if (id == 0) {
              // A pane in a wall leaves the wall.
              id = _markOf[c] = ++_marks;
              if (id * _fields >= _sums.length) {
                _sums = Float32List(_sums.length * 2)..setAll(0, _sums);
                _reach = Float32List(_reach.length * 2)..setAll(0, _reach);
              }
              _reach.fillRange(id * _ends, id * _ends + 3, 1);
            }
            final e = id * _ends, reach = _reach;
            for (var a = 0; a < 3; a++) {
              final v = a == 0
                  ? (x - origin.x) / cell - cx
                  : a == 1
                  ? (y - origin.y) / cell - cy
                  : (z - origin.z) / cell - cz;
              if (v < reach[e + a]) reach[e + a] = v;
              if (v > reach[e + 3 + a]) reach[e + 3 + a] = v;
            }
            final o = id * _fields, sums = _sums;
            if (pane) {
              sums[o + 5] += w;
            } else {
              sums[o] += w;
            }
            sums[o + 1] += w * red;
            sums[o + 2] += w * green;
            sums[o + 3] += w * blue;
            if (emission != null) {
              sums[o + 4] += w * emission(red, green, blue);
            }
          }
        }
      }
    }
  }

  bool _isPane(int id) => _sums[id * _fields] < _sums[id * _fields + 5];

  BounceGrid finish(Vector3 low, Vector3 high) {
    final n = nx * ny * nz, least = _least * cell * cell;
    // What is left of the marks, in their order.
    final kept = Int32List(_marks + 1);
    var marks = 0;
    for (var id = 1; id <= _marks; id++) {
      final o = id * _fields;
      if (_sums[o] + _sums[o + 5] >= least && !_isThin(id)) kept[id] = ++marks;
    }
    for (var c = 0; c < n; c++) {
      final id = _markOf[c];
      if (id != 0 && kept[id] == 0) _markOf[c] = 0;
    }
    _measure(null);
    final solid = _solid();
    _measure(solid);
    bool open(int c) {
      final id = _markOf[c];
      return id == 0 ? solid[c] == 0 : _isPane(id);
    }

    final next = [1, -1, nx, -nx, nx * ny, -nx * ny];
    final sideWords = <int>[];
    final markWords = Uint32List(marks * 2);
    for (var c = 0; c < n; c++) {
      final id = _markOf[c];
      if (id == 0) continue;
      final o = id * _fields, at = (kept[id] - 1) * 2;
      final w = _sums[o] + _sums[o + 5];
      int byte(double v) => (math.sqrt(v.clamp(0, 1)) * 255).round();
      markWords[at] =
          byte(_sums[o + 1] / w) |
          byte(_sums[o + 2] / w) << 8 |
          byte(_sums[o + 3] / w) << 16 |
          byte(_sums[o + 4] / w / 16) << 24;
      if (_isPane(id)) {
        markWords[at + 1] = BounceGrid.glass;
        continue;
      }
      var mask = 0;
      final first = sideWords.length;
      for (var k = 0; k < 6; k++) {
        if (!open(c + next[k])) continue;
        mask |= 1 << k;
        sideWords.add(c | k << BounceGrid.sideAt);
      }
      markWords[at + 1] = first | mask << BounceGrid.maskAt;
    }
    final words = Uint32List(n + markWords.length + sideWords.length);
    for (var c = 0; c < n; c++) {
      final id = _markOf[c];
      words[c] = _distance[c] | (id == 0 ? 0 : kept[id]) << 8;
    }
    words
      ..setAll(n, markWords)
      ..setAll(n + markWords.length, sideWords);
    return BounceGrid(
      origin: origin,
      cell: cell,
      nx: nx,
      ny: ny,
      nz: nz,
      words: words,
      marksAt: n,
      sidesAt: n + markWords.length,
      sides: sideWords.length,
      low: low,
      high: high,
    );
  }

  /// Sets the distances from the marked and the [solid] cells with two passes
  /// over the neighbours that come earlier.
  void _measure(Uint8List? solid) {
    final d = _distance, n = d.length;
    for (var i = 0; i < n; i++) {
      d[i] = _markOf[i] != 0 || solid != null && solid[i] != 0 ? 0 : 255;
    }
    final around = [
      for (var k = 0; k < 13; k++)
        (k % 3 - 1) + nx * ((k ~/ 3) % 3 - 1 + ny * (k ~/ 9 - 1)),
    ];
    // The cells at the border are always free, thus they are left out.
    for (var z = 0; z < nz; z++) {
      for (var y = 0; y < ny; y++) {
        for (var x = 0; x < nx; x++) {
          if (x == 0 || y == 0 || z == 0 || x == nx - 1) continue;
          if (y == ny - 1 || z == nz - 1) continue;
          final i = x + nx * (y + ny * z);
          var m = d[i];
          if (m == 0) continue;
          for (var k = 0; k < 13; k++) {
            final v = d[i + around[k]] + 1;
            if (v < m) m = v;
          }
          d[i] = m;
        }
      }
    }
    for (var z = nz - 2; z > 0; z--) {
      for (var y = ny - 2; y > 0; y--) {
        for (var x = nx - 2; x > 0; x--) {
          final i = x + nx * (y + ny * z);
          var m = d[i];
          if (m == 0) continue;
          for (var k = 0; k < 13; k++) {
            final v = d[i - around[k]] + 1;
            if (v < m) m = v;
          }
          d[i] = m;
        }
      }
    }
    // A free cell of the border does not know its distance.
    for (var i = 0; i < n; i++) {
      final x = i % nx, y = (i ~/ nx) % ny, z = i ~/ (nx * ny);
      final edge = x == 0 || y == 0 || z == 0 || x == nx - 1;
      if ((edge || y == ny - 1 || z == nz - 1) && d[i] != 0) d[i] = 1;
    }
  }

  /// The cells of closed parts that are no rooms. A room has a cell three
  /// quarters of a unit or more away from its surfaces.
  Uint8List _solid() {
    final n = nx * ny * nz, out = Uint8List(n), state = Uint8List(n);
    final queue = Int32List(n);
    var head = 0, tail = 0;
    void push(int i) {
      if (state[i] != 0) return;
      final id = _markOf[i];
      if (id != 0 && !_isPane(id)) return;
      state[i] = 1;
      queue[tail++] = i;
    }

    final slice = nx * ny;
    void flood() {
      while (head < tail) {
        final i = queue[head++];
        final x = i % nx, y = (i ~/ nx) % ny, z = i ~/ slice;
        if (x > 0) push(i - 1);
        if (x < nx - 1) push(i + 1);
        if (y > 0) push(i - nx);
        if (y < ny - 1) push(i + nx);
        if (z > 0) push(i - slice);
        if (z < nz - 1) push(i + slice);
      }
    }

    push(0);
    flood();
    final room = math.max(2, (0.75 / cell).ceil());
    for (var i = 0; i < n; i++) {
      if (state[i] != 0 || _markOf[i] != 0) continue;
      final start = tail;
      push(i);
      flood();
      var far = 0;
      for (var j = start; j < tail; j++) {
        far = math.max(far, _distance[queue[j]]);
      }
      if (far >= room) continue;
      for (var j = start; j < tail; j++) {
        if (_markOf[queue[j]] == 0) out[queue[j]] = 1;
      }
    }
    return out;
  }
}
