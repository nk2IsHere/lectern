import 'dart:typed_data';

import 'package:vector_math/vector_math.dart';

/// The maps of S1's occlusion pass listed per cell of a grid in each shadow
/// light's plane. A map is orthographic along its light. The points whose
/// taps reach into its tile form a rectangle in that plane. A pixel walks only
/// the maps that its cell lists and leaves out maps that add 0 to its
/// occlusion. A light's grid covers its maps' rectangles inside the ball
/// around the eye that holds every visible point.
///
/// The rows are TtShadowInfo's (occlusion.frag), with map i's sample matrix
/// rows u and v in texels 0 and 1 of row i and its light in texel 3's w.
/// Texels 2 and 3 of light k's row get the rows that take a point to its
/// column and row of light k's grid. The margins cover the float32 rounding
/// of the shader's dot products many times over.
final class OcclusionCells {
  // alloc-cold: once per view
  /// Holds the cells of [lights] lights.
  OcclusionCells(int lights)
    : words = Uint32List(lights * cells * 2),
      _lo = Float64List(lights * 2),
      _hi = Float64List(lights * 2),
      _start = Float64List(lights * 2),
      _scale = Float64List(lights * 2),
      _margin = Float64List(lights * 2),
      _axes = Float64List(lights * 6),
      _state = Int8List(lights);

  /// The cells along each side of a light's grid.
  static const side = 32;
  static const cells = side * side;

  /// Two words per cell, row after row. Bit i of a cell's pair is set for map
  /// i. Light k's cells start at cell k × [cells].
  final Uint32List words;

  // Per light and axis of its plane: the union of its maps' spans, the
  // grid's start, cells per unit and margin. Per light: the axes of its
  // plane, each with a sum of absolute values of 1, and the state of its
  // grid.
  final Float64List _lo, _hi, _start, _scale, _margin, _axes;
  final Int8List _state;
  static const _none = 0, _grid = 1, _whole = 2;

  /// Fills the cells of the [maps] maps in [rows] and the grid rows of their
  /// lights, whose rows start at row [lightRow]. [reach] is the reach of the
  /// taps outside a map's tile in the map's units. Every visible point lies
  /// within [radius] of [eye]. Returns the number of lights up to the last
  /// one with a map, whose cells [words] holds.
  int build(
    Float32List rows,
    int maps,
    int lightRow,
    double reach,
    Vector3 eye,
    double radius,
  ) {
    final lights = _state.length;
    _state.fillRange(0, lights, _none);
    var used = 0;
    for (var i = 0; i < maps; i++) {
      final k = _lightOf(rows, i);
      if (k >= lights) continue;
      if (_state[k] == _none) {
        _state[k] = radius.isFinite && _axesOf(rows, i, k) ? _grid : _whole;
        _lo[2 * k] = _lo[2 * k + 1] = double.infinity;
        _hi[2 * k] = _hi[2 * k + 1] = double.negativeInfinity;
      }
      if (k + 1 > used) used = k + 1;
    }
    words.fillRange(0, used * cells * 2, 0);
    final ex = eye.x, ey = eye.y, ez = eye.z;
    // At least the largest distance of a visible point from the origin. A
    // sum of absolute values stands for a length here and below, which it
    // never falls below.
    final extent = ex.abs() + ey.abs() + ez.abs() + radius;
    for (var i = 0; i < maps; i++) {
      final k = _lightOf(rows, i);
      if (k >= lights || _state[k] != _grid) continue;
      for (var a = 0; a < 2; a++) {
        if (!_span(rows, i, a, k, reach, ex, ey, ez, radius, extent)) {
          _state[k] = _whole;
          break;
        }
        if (_spanLo < _lo[2 * k + a]) _lo[2 * k + a] = _spanLo;
        if (_spanHi > _hi[2 * k + a]) _hi[2 * k + a] = _spanHi;
      }
    }
    for (var k = 0; k < used; k++) {
      final r = (lightRow + k) * 16;
      if (_state[k] == _whole) {
        // Every point in cell 0, which holds all of the light's maps.
        _put(rows, r + 8, 0, 0, 0, 0.5);
        _put(rows, r + 12, 0, 0, 0, 0.5);
        continue;
      }
      if (_state[k] == _none) continue;
      for (var a = 0; a < 2; a++) {
        final o = 6 * k + 3 * a, at = 2 * k + a;
        final ax = _axes[o], ay = _axes[o + 1], az = _axes[o + 2];
        final c = ax * ex + ay * ey + az * ez;
        // An axis no longer than 1 moves by at most the radius over the
        // ball.
        final lo = _lo[at] > c - radius ? _lo[at] : c - radius;
        final hi = _hi[at] < c + radius ? _hi[at] : c + radius;
        _scale[at] = 0;
        if (!(lo <= hi)) {
          // No map of the light reaches a visible point. Every point is
          // outside the grid.
          _put(rows, r + 8 + 4 * a, 0, 0, 0, -1);
          continue;
        }
        final margin = _marginOf(extent + lo.abs() + hi.abs());
        final start = lo - 2 * margin;
        final scale = side / (hi - lo + 4 * margin);
        _start[at] = start;
        _scale[at] = scale;
        _margin[at] = margin;
        _put(
          rows,
          r + 8 + 4 * a,
          ax * scale,
          ay * scale,
          az * scale,
          -start * scale,
        );
      }
    }
    for (var i = 0; i < maps; i++) {
      final k = _lightOf(rows, i);
      if (k >= lights) continue;
      if (_state[k] == _whole) {
        _mark(k, i, 0, 0, 0, 0);
        continue;
      }
      if (!(_scale[2 * k] > 0 && _scale[2 * k + 1] > 0)) continue;
      _span(rows, i, 0, k, reach, ex, ey, ez, radius, extent);
      final x0 = _cell(_spanLo, -1, 2 * k), x1 = _cell(_spanHi, 1, 2 * k);
      _span(rows, i, 1, k, reach, ex, ey, ez, radius, extent);
      final y0 = _cell(_spanLo, -1, 2 * k + 1);
      final y1 = _cell(_spanHi, 1, 2 * k + 1);
      if (x1 < 0 || y1 < 0 || x0 >= side || y0 >= side) continue;
      _mark(
        k,
        i,
        x0 < 0 ? 0 : x0,
        x1 > side - 1 ? side - 1 : x1,
        y0 < 0 ? 0 : y0,
        y1 > side - 1 ? side - 1 : y1,
      );
    }
    return used;
  }

  /// The light of map [i], from texel 3's w of its row, which holds the
  /// atlas's rows + 16 × light + 256 × (cascade + 1).
  static int _lightOf(Float32List rows, int i) =>
      (rows[i * 16 + 15] / 16).floor() % 16;

  /// Takes light [k]'s plane axes from map [i]'s rows u and v. Returns
  /// false for a row with no direction.
  bool _axesOf(Float32List rows, int i, int k) {
    for (var a = 0; a < 2; a++) {
      final o = i * 16 + 4 * a;
      final x = rows[o], y = rows[o + 1], z = rows[o + 2];
      final n = x.abs() + y.abs() + z.abs();
      if (!(n > 0) || !n.isFinite) return false;
      _axes[6 * k + 3 * a] = x / n;
      _axes[6 * k + 3 * a + 1] = y / n;
      _axes[6 * k + 3 * a + 2] = z / n;
    }
    return true;
  }

  /// Puts the span of map [i] along axis [a] of light [k]'s plane into
  /// [_spanLo] and [_spanHi]. The span holds every point within [radius] of
  /// the eye whose taps reach into the map's tile along that axis. The map's
  /// row is the axis scaled plus a rest at a right angle to it that float32
  /// rounding leaves. The rest moves the map's coordinate by at most its
  /// length times the point's distance from the eye. Returns false for a row
  /// with no span.
  bool _span(
    Float32List rows,
    int i,
    int a,
    int k,
    double reach,
    double ex,
    double ey,
    double ez,
    double radius,
    double extent,
  ) {
    final o = i * 16 + 4 * a, x = 6 * k + 3 * a;
    final rx = rows[o], ry = rows[o + 1], rz = rows[o + 2], rw = rows[o + 3];
    final ax = _axes[x], ay = _axes[x + 1], az = _axes[x + 2];
    final s = (rx * ax + ry * ay + rz * az) / (ax * ax + ay * ay + az * az);
    final dx = rx - s * ax, dy = ry - s * ay, dz = rz - s * az;
    final rest = dx.abs() + dy.abs() + dz.abs();
    final length = rx.abs() + ry.abs() + rz.abs();
    final slack = reach + rest * radius + _marginOf(length * extent + rw.abs());
    final move = dx * ex + dy * ey + dz * ez + rw;
    final lo = (-slack - move) / s, hi = (1 + slack - move) / s;
    _spanLo = lo < hi ? lo : hi;
    _spanHi = lo < hi ? hi : lo;
    return _spanLo.isFinite && _spanHi.isFinite;
  }

  double _spanLo = 0, _spanHi = 0;

  /// The cell of the grid's axis [at] that holds [v] moved by its margin
  /// toward [toward] (−1 or 1), clamped to just outside the grid.
  int _cell(double v, int toward, int at) {
    final c = (v + toward * _margin[at] - _start[at]) * _scale[at];
    return c < -1 ? -1 : (c > side ? side : c.floor());
  }

  /// The margin of a float32 dot product whose terms add up to at most
  /// [size].
  static double _marginOf(double size) => 1e-5 * size + 1e-6;

  void _mark(int k, int i, int x0, int x1, int y0, int y1) {
    final word = i >> 5, bit = 1 << (i & 31);
    for (var y = y0; y <= y1; y++) {
      var at = (k * cells + y * side + x0) * 2 + word;
      for (var x = x0; x <= x1; x++, at += 2) {
        words[at] |= bit;
      }
    }
  }

  static void _put(
    Float32List v,
    int o,
    double a,
    double b,
    double c,
    double d,
  ) {
    v[o] = a;
    v[o + 1] = b;
    v[o + 2] = c;
    v[o + 3] = d;
  }
}
