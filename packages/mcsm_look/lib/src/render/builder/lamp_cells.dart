/// The cells of the view that name the lamps whose light reaches them
/// (bodies/sunlit_lamps.glsl). They divide the screen into columns and rows and
/// the depth into steps, thus a pixel leaves out the lamps behind and in front
/// of its place.
library;

import 'dart:math' as math;
import 'dart:typed_data';

/// The words of the cells with a bit for each lamp.
class LampCells {
  /// The cells in [words], of which there are [count].
  LampCells(this.words);
  final Uint32List words;

  static const columns = 16, rows = 9, steps = 12;
  static const count = columns * rows * steps;

  /// How much farther than its reach a lamp's light goes along the axes, where
  /// its pool has the corners of a diamond.
  static const _corner = 1.14;

  /// The depths at which the steps begin. Each is the square root of 2 times
  /// the one before, and all that is nearer belongs to the first.
  static final _from = Float64List.fromList([
    for (var i = 0; i < steps; i++) i == 0 ? 0 : math.pow(2, i / 2).toDouble(),
  ]);

  /// The first and the last column and row of a lamp in a step.
  final _range = Int32List(4);

  void clear() => words.fillRange(0, count, 0);

  /// The cell of the place [x], [y] of the screen, from 0 to 1 each, at the
  /// depth [z], as `lampsAt` of the shaders has it.
  static int cellOf(double x, double y, double z) {
    final column = (x * columns).toInt().clamp(0, columns - 1);
    final row = (y * rows).toInt().clamp(0, rows - 1);
    return (stepOf(z) * rows + row) * columns + column;
  }

  /// The step of the depth [z].
  static int stepOf(double z) {
    var step = 0;
    while (step < steps - 1 && z >= _from[step + 1]) {
      step++;
    }
    return step;
  }

  /// Sets the bit of [lamp] in the cells that its light can meet. It is at [q]
  /// and reaches [reach] units far, or is a beam from there to the end [way]
  /// away. [view] takes a mirrored place to the clip space, by columns.
  void mark(
    int lamp,
    Float64List q,
    Float64List? way,
    double reach,
    Float32List view,
  ) {
    final wide = reach * _corner, bit = 1 << lamp;
    var x = q[0], y = q[1], z = q[2];
    final own = _depth(view, x, y, z);
    var other = own;
    if (way != null) {
      x += way[0];
      y += way[1];
      z += way[2];
      other = _depth(view, x, y, z);
    }
    final last = math.max(own, other) + wide;
    if (last <= 0) return;
    final to = stepOf(last), r = _range;
    for (var s = stepOf(math.min(own, other) - wide); s <= to; s++) {
      r
        ..[0] = columns
        ..[1] = -1
        ..[2] = rows
        ..[3] = -1;
      if (way == null) {
        // The part of the sphere in the step is a slice of it.
        final near = _from[s], far = s == steps - 1 ? last : _from[s + 1];
        final off = math.max(near - own, math.max(own - far, 0.0));
        if (off >= wide) continue;
        final a = math.max(near, own - wide), b = math.min(far, own + wide);
        // alloc: the radius of the slice
        final across = math.sqrt(wide * wide - off * off);
        _widen(q[0], q[1], q[2], across, a, b, view);
      } else {
        _widen(q[0], q[1], q[2], wide, own - wide, own + wide, view);
        _widen(x, y, z, wide, other - wide, other + wide, view);
      }
      for (var row = r[2]; row <= r[3]; row++) {
        final first = (s * rows + row) * columns;
        for (var column = r[0]; column <= r[1]; column++) {
          words[first + column] |= bit;
        }
      }
    }
  }

  static double _depth(Float32List m, double x, double y, double z) =>
      m[3] * x + m[7] * y - m[11] * z + m[15];

  /// Widens the range to the columns and the rows that a disc of the radius
  /// [across] around the place [x], [y], [z] can meet at the depths from [first]
  /// to [last].
  void _widen(
    double x,
    double y,
    double z,
    double across,
    double first,
    double last,
    Float32List m,
  ) {
    // The clip space of the middle and how far the disc reaches in it.
    final cx = m[0] * x + m[4] * y - m[8] * z + m[12];
    final cy = m[1] * x + m[5] * y - m[9] * z + m[13];
    // alloc: the lengths of two rows for each lamp
    final sx = math.sqrt(m[0] * m[0] + m[4] * m[4] + m[8] * m[8]) * across;
    // alloc: as above
    final sy = math.sqrt(m[1] * m[1] + m[5] * m[5] + m[9] * m[9]) * across;
    var x0 = 0, x1 = columns - 1, y0 = 0, y1 = rows - 1;
    if (first > 0.05) {
      final near = 1 / first, far = 1 / last;
      x0 = _edge(cx - sx, near, far, columns);
      x1 = _edge(cx + sx, far, near, columns);
      y0 = _edge(-cy - sy, near, far, rows);
      y1 = _edge(-cy + sy, far, near, rows);
    }
    _range
      ..[0] = math.min(_range[0], x0)
      ..[1] = math.max(_range[1], x1)
      ..[2] = math.min(_range[2], y0)
      ..[3] = math.max(_range[3], y1);
  }

  /// The column or the row of [many] at the edge [c] in the clip space, which is
  /// divided by the depth of one over [below] when it is negative and of one
  /// over [above] else.
  static int _edge(double c, double below, double above, int many) {
    final at = (c * (c > 0 ? above : below) * 0.5 + 0.5) * many;
    if (at <= 0) return 0;
    return at >= many ? many - 1 : at.toInt();
  }
}
