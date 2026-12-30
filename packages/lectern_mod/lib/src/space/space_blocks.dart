// Whole blocks that come into a space and go while it is in use.
import 'dart:typed_data';

import 'scene_space.dart';
import 'space_body.dart';
import 'space_floors.dart';
import 'space_grid.dart';
import 'space_light.dart';
import 'space_ways.dart';

/// A space into which blocks can be put. It is a copy, as others use the space of
/// the scene too, and as large as that one and a little more.
///
/// A block is one unit wide and lies in line with the blocks of the scene. It has
/// whole numbers for its place, counted from the lowest corner of the space. All
/// questions to [grid], [floors] and the [ways] know of it at once. The field of
/// distances of the ways is computed again by their next `work`.
final class SpaceBlocks {
  // alloc-cold: once per place that a mod sets up.
  /// A copy of [of] with room for [most] blocks. The blocks are in copies of the
  /// grids [beside] too, such as that of a camera.
  factory SpaceBlocks(
    SceneSpace of, {
    int most = 32,
    List<SpaceGrid> beside = const [],
  }) {
    final f = of.floors, spare = (most + 1) * _columns * _slot;
    final whole = f.count + spare;
    Int32List ints(Int32List from, int n) =>
        Int32List(n)..setRange(0, from.length, from);
    return SpaceBlocks._(
      most,
      [
        for (final g in [of.grid, ...beside]) _GridCopy(g, most),
      ],
      f,
      SpaceFloors(
        x0: f.x0,
        z0: f.z0,
        spacing: f.spacing,
        nx: f.nx,
        nz: f.nz,
        first: Int32List.fromList(f.first),
        last: Int32List.fromList(f.last),
        heights: Float32List(whole)..setRange(0, f.count, f.heights),
        rooms: Float32List(whole)..setRange(0, f.count, f.rooms),
        marks: Uint8List(whole)..setRange(0, f.count, f.marks),
        columns: ints(f.columns, whole),
      ),
      of.walkers,
      [
        for (final l in of.links)
          Int32List(whole * 8)
            ..setRange(0, l.length, l)
            ..fillRange(l.length, whole * 8, -1),
      ],
      of.light,
    );
  }

  SpaceBlocks._(
    this.most,
    this._grids,
    this._base,
    this.floors,
    this.walkers,
    this._links,
    this._light,
  );

  /// The most blocks at once.
  final int most;
  final List<_GridCopy> _grids;
  final SpaceFloors _base;
  final SpaceFloors floors;
  final List<SpaceWalker> walkers;
  final List<Int32List> _links;
  final SpaceLight? _light;
  final _ways = <SpaceWays>[];

  SpaceGrid get grid => _grids[0].grid;

  /// The copy of the grid [i] of those beside.
  SpaceGrid beside(int i) => _grids[i + 1].grid;

  // alloc-cold: once per place that a mod sets up.
  /// Returns the ways of the walker [w] of [walkers], with fields of their own.
  SpaceWays ways({int w = 0, int never = PlaceMark.lava, int only = 0}) {
    final out = SpaceWays(floors, _links[w], never: never, only: only);
    _ways.add(out);
    return out;
  }

  /// Gives [out] the red, green and blue of the light that the scene has baked on
  /// the ground under the block [bx], [by], [bz], also where others are between
  /// them ([SpaceLight.under]). False without any.
  bool lightUnder(int bx, int by, int bz, Float64List out) =>
      _light?.under(_base, xOf(bx), yOf(by) + 0.3, zOf(bz), out) ?? false;

  /// The places of the blocks that are there, three numbers for each.
  late final _at = Int32List(most * 3);
  int count = 0;

  /// The number of the block at the place [x], [y], [z] of the scene along each
  /// axis, and the lowest corner of a block there.
  int blockX(double x) => (x - grid.x0).floor();
  int blockY(double y) => (y - grid.y0).floor();
  int blockZ(double z) => (z - grid.z0).floor();
  double xOf(int bx) => grid.x0 + (bx + 0.0);
  double yOf(int by) => grid.y0 + (by + 0.0);
  double zOf(int bz) => grid.z0 + (bz + 0.0);

  /// The number of the block at [bx], [by], [bz], or -1.
  int indexOf(int bx, int by, int bz) {
    for (var i = 0; i < count; i++) {
      if (_at[3 * i] == bx && _at[3 * i + 1] == by && _at[3 * i + 2] == bz) {
        return i;
      }
    }
    return -1;
  }

  /// Whether nothing that stops a body is at [bx], [by], [bz] within the space.
  bool isFree(int bx, int by, int bz) {
    final g = grid, n = _grids[0].wide;
    if (bx < 0 || by < 0 || bz < 0) return false;
    if ((bx + 1) * n > g.nx || (by + 1) * n > g.ny || (bz + 1) * n > g.nz) {
      return false;
    }
    for (var z = bz * n; z < (bz + 1) * n; z++) {
      for (var y = by * n; y < (by + 1) * n; y++) {
        for (var x = bx * n; x < (bx + 1) * n; x++) {
          if ((SpaceKind.body >> (g.at(x, y, z) >> 5)) & 1 != 0) return false;
        }
      }
    }
    return true;
  }

  // alloc-cold: some times in a fight.
  /// Puts a block to [bx], [by], [bz]. False when it is not free there or when
  /// [most] are there.
  bool put(int bx, int by, int bz) {
    if (count == most || !isFree(bx, by, bz)) return false;
    final x = xOf(bx), y = yOf(by), z = zOf(bz);
    for (var i = 0; i < _grids.length; i++) {
      _grids[i].fill(x, y, z, count);
    }
    _at
      ..[3 * count] = bx
      ..[3 * count + 1] = by
      ..[3 * count + 2] = bz;
    count++;
    _changed(bx, bz);
    return true;
  }

  // alloc-cold: some times in a fight.
  /// Takes the block at [bx], [by], [bz] away. False without one there.
  bool take(int bx, int by, int bz) {
    final i = indexOf(bx, by, bz);
    if (i < 0) return false;
    final last = --count;
    final x = xOf(bx), y = yOf(by), z = zOf(bz);
    for (var k = 0; k < _grids.length; k++) {
      _grids[k].clear(x, y, z, i, last);
    }
    // The last one takes its number.
    for (var k = 0; k < 3; k++) {
      _at[3 * i + k] = _at[3 * last + k];
    }
    _changed(bx, bz);
    return true;
  }

  // The floors around a block that came or went. A column that a block reaches
  // has its places in a slot behind those of the scene.

  /// The columns that a block reaches, and the places that a slot has.
  static const _columns = 9, _slot = 8;
  late final _scan = FloorScan(
    grid,
    floors.spacing,
    SpaceBody.halfWidth,
    SpaceBody.tall,
  );
  late final _free = Int32List((most + 1) * _columns);
  late int _left = _allFree();
  final _moved = Int32List(_columns * _slot * 2);
  final _done = Int32List(_columns);

  int _allFree() {
    for (var i = 0; i < _free.length; i++) {
      _free[i] = _base.count + i * _slot;
    }
    return _free.length;
  }

  /// The first and the last column along an axis that a body beside the block
  /// [b] can reach.
  int _low(int b) => ((b - _reach) / floors.spacing).ceil();
  int _high(int b) => ((b + 1 + _reach) / floors.spacing).floor();
  static const _reach = SpaceBody.halfWidth - 0.005;

  void _changed(int bx, int bz) {
    final f = floors, li = _low(bx), hi = _high(bx), lk = _low(bz);
    final hk = _high(bz);
    var n = 0, gone = 0;
    for (var k = _within(lk, f.nz); k <= _within(hk, f.nz); k++) {
      for (var i = _within(li, f.nx); i <= _within(hi, f.nx); i++) {
        final c = i + f.nx * k, was = f.first[c], end = f.last[c];
        final first = _isReached(i, k) ? _scanInto(i, k) : _base.first[c];
        final last = first >= _base.count ? first + _found : _base.last[c];
        for (var p = first; p < last; p++) {
          var old = -1;
          for (var q = was; q < end; q++) {
            if (f.heights[q] == f.heights[p]) old = q;
          }
          _moved
            ..[2 * n] = p
            ..[2 * n + 1] = old;
          n++;
        }
        if (was >= _base.count) _done[gone++] = was;
        f.first[c] = first;
        f.last[c] = last;
      }
    }
    for (var i = 0; i < _ways.length; i++) {
      _ways[i].follow(_moved, n);
    }
    while (gone > 0) {
      _free[_left++] = _done[--gone];
    }
    for (var k = _within(lk - 1, f.nz); k <= _within(hk + 1, f.nz); k++) {
      for (var i = _within(li - 1, f.nx); i <= _within(hi + 1, f.nx); i++) {
        final c = i + f.nx * k;
        for (var p = f.first[c]; p < f.last[c]; p++) {
          f.marks[p] &= ~PlaceMark.edge;
          for (var w = 0; w < _links.length; w++) {
            SpaceWays.link(
              _links[w],
              f,
              grid,
              walkers[w],
              SpaceBody.tall,
              c,
              p,
            );
          }
        }
      }
    }
  }

  static int _within(int v, int n) => v < 0
      ? 0
      : v >= n
      ? n - 1
      : v;

  /// Whether a block that is there reaches the column [i], [k].
  bool _isReached(int i, int k) {
    for (var b = 0; b < count; b++) {
      final x = _at[3 * b], z = _at[3 * b + 2];
      if (i >= _low(x) && i <= _high(x) && k >= _low(z) && k <= _high(z)) {
        return true;
      }
    }
    return false;
  }

  /// The places that the last [_scanInto] found.
  int _found = 0;

  /// Finds the places of the column [i], [k] with the blocks that are there and
  /// returns the first one, in a slot.
  int _scanInto(int i, int k) {
    final f = floors, s = _scan, to = _free[--_left], c = i + f.nx * k;
    s
      ..count = 0
      ..column(i, k);
    // The highest ones count where a column has more than a slot.
    _found = s.count < _slot ? s.count : _slot;
    for (var n = 0; n < _found; n++) {
      final p = to + n;
      f.heights[p] = s.heights[n];
      f.rooms[p] = s.rooms[n];
      f.marks[p] = s.marks[n] | _marksUnder(c, f.heights[p]);
      f.columns[p] = c;
    }
    return to;
  }

  /// The marks that a mod gave the ground of the column [c] under the height
  /// [y]. A place on a block is where its ground is.
  int _marksUnder(int c, double y) {
    const given = PlaceMark.boxes | PlaceMark.limits;
    for (var p = _base.first[c]; p < _base.last[c]; p++) {
      if (_base.heights[p] <= y + 0.01) return _marks[p] & given;
    }
    return 0;
  }

  /// The marks of the copy, in which a mod sets its own.
  Uint8List get _marks => floors.marks;

  // alloc-cold: once per snapshot.
  /// The places of the blocks for a snapshot, three numbers for each.
  List<int> get state => _at.sublist(0, count * 3);

  // alloc-cold: once per restore.
  /// Puts the blocks of [state] into a space without one.
  void restore(List<int> state) {
    for (var i = 0; i + 2 < state.length; i += 3) {
      put(state[i], state[i + 1], state[i + 2]);
    }
  }
}

/// A copy of a grid into which blocks can be put.
final class _GridCopy {
  // alloc-cold: once per place that a mod sets up.
  _GridCopy(SpaceGrid g, int most)
    : _own = g.bricks.length ~/ SpaceGrid.brickCells,
      wide = (1 / g.cell).round(),
      grid = SpaceGrid(
        x0: g.x0,
        y0: g.y0,
        z0: g.z0,
        cell: g.cell,
        bx: g.bx,
        by: g.by,
        bz: g.bz,
        index: Int32List.fromList(g.index),
        bricks: Uint8List(
          g.bricks.length + most * _spare * SpaceGrid.brickCells,
        )..setRange(0, g.bricks.length, g.bricks),
      ) {
    _was = Uint8List(most * wide * wide * wide);
    _used = Int32List(most * _spare);
  }
  final SpaceGrid grid;

  /// The cells of a block along an axis.
  final int wide;

  /// The bricks of the scene. Those of the blocks come after them.
  final int _own;

  /// The bricks that a block can lie in when the grid is not in line with it.
  static const _spare = 8;

  /// What was in the cells of each block, and the cells of the blocks that each
  /// of the bricks beside those of the scene has.
  late final Uint8List _was;
  late final Int32List _used;

  static const _solid = SpaceKind.solid << 5 | 31;

  /// The cell of the corner [v] of a block along an axis that begins at [from].
  int _cell(double v, double from) => ((v - from) * wide + 0.5).floor();

  /// Fills the block with the lowest corner [x], [y], [z] and the number [n].
  void fill(double x, double y, double z, int n) {
    final g = grid, lx = _cell(x, g.x0), ly = _cell(y, g.y0);
    final lz = _cell(z, g.z0);
    var at = n * wide * wide * wide;
    for (var cz = lz; cz < lz + wide; cz++) {
      for (var cy = ly; cy < ly + wide; cy++) {
        for (var cx = lx; cx < lx + wide; cx++, at++) {
          _was[at] = g.at(cx, cy, cz);
          _set(cx, cy, cz, _solid);
        }
      }
    }
  }

  /// Gives the cells of the block with the lowest corner [x], [y], [z] and the
  /// number [n] back what was there. The block [last] takes its number.
  void clear(double x, double y, double z, int n, int last) {
    final g = grid, lx = _cell(x, g.x0), ly = _cell(y, g.y0);
    final lz = _cell(z, g.z0), cells = wide * wide * wide;
    var at = n * cells;
    for (var cz = lz; cz < lz + wide; cz++) {
      for (var cy = ly; cy < ly + wide; cy++) {
        for (var cx = lx; cx < lx + wide; cx++, at++) {
          _unset(cx, cy, cz, _was[at]);
        }
      }
    }
    for (var i = 0; i < cells; i++) {
      _was[n * cells + i] = _was[last * cells + i];
    }
  }

  bool _isIn(int cx, int cy, int cz) =>
      cx >= 0 &&
      cy >= 0 &&
      cz >= 0 &&
      cx < grid.nx &&
      cy < grid.ny &&
      cz < grid.nz;

  int _brickOf(int cx, int cy, int cz) =>
      (cx >> 3) + grid.bx * ((cy >> 3) + grid.by * (cz >> 3));

  static int _cellOf(int cx, int cy, int cz) =>
      (cz & 7) << 6 | (cy & 7) << 3 | (cx & 7);

  void _set(int cx, int cy, int cz, int v) {
    if (!_isIn(cx, cy, cz)) return;
    final i = _brickOf(cx, cy, cz);
    var b = grid.index[i];
    if (b == 0) {
      var free = 0;
      while (_used[free] != 0) {
        free++;
      }
      b = grid.index[i] = _own + free + 1;
    }
    if (b > _own) _used[b - _own - 1]++;
    grid.bricks[(b - 1) << 9 | _cellOf(cx, cy, cz)] = v;
  }

  void _unset(int cx, int cy, int cz, int v) {
    if (!_isIn(cx, cy, cz)) return;
    final i = _brickOf(cx, cy, cz), b = grid.index[i];
    grid.bricks[(b - 1) << 9 | _cellOf(cx, cy, cz)] = v;
    if (b > _own && --_used[b - _own - 1] == 0) grid.index[i] = 0;
  }
}
