// The cells of a scene and the questions to them. None of the questions
// allocates.
import 'dart:math' as math;
import 'dart:typed_data';

import 'space_body.dart';

/// The kinds of cells. A cell with surfaces of several kinds has the first one
/// of them.
abstract final class SpaceKind {
  static const free = 0, solid = 1, glass = 2, leaves = 3, lava = 4, water = 5;
  static const veil = 6;

  /// The sets of kinds that a question asks for, one bit each. [body] stops a
  /// body, [sight] a look and [any] has liquids too. [cover] is what covers the
  /// view of a camera beside walls. A [veil], such as hanging vines, is in none
  /// of the others.
  static const body = 1 << solid | 1 << glass | 1 << leaves;
  static const sight = 1 << solid | 1 << leaves;
  static const liquid = 1 << lava | 1 << water;
  static const any = body | liquid;
  static const cover = 1 << leaves | 1 << veil;
}

/// The answer of a ray or of a moving sphere, filled in place.
final class SpaceHit {
  /// The share of the way up to the hit, 1 without one.
  double share = 1;

  /// The place at [share]. For a sphere it is the middle.
  double x = 0, y = 0, z = 0;

  /// The kind of the cell that was hit, [SpaceKind.free] without a hit.
  int kind = SpaceKind.free;

  /// The side of the cell that a ray came through, one of these is 1 or -1.
  /// All are 0 for a ray that starts in a cell of the kinds asked for.
  int nx = 0, ny = 0, nz = 0;
}

/// A part of a scene in cells that line up with its blocks.
///
/// Bricks of 8 x 8 x 8 cells hold a byte for each cell. Its upper three bits
/// are the kind. The lower five give the height of the highest surface in the
/// cell in 32nds of the cell, less one. A brick without surfaces takes no
/// memory. Places and lengths are in units of the scene, one for a block.
final class SpaceGrid {
  /// The cells of [bricks], as the cutter made them.
  SpaceGrid({
    required this.x0,
    required this.y0,
    required this.z0,
    required this.cell,
    required this.bx,
    required this.by,
    required this.bz,
    required this.index,
    required this.bricks,
  }) : assert(index.length == bx * by * bz),
       assert(bricks.length % brickCells == 0);

  static const brickCells = 512, _brick = 8;

  /// The lowest corner, a corner of a block.
  final double x0, y0, z0;

  /// The width of a cell.
  final double cell;

  /// The bricks along each axis.
  final int bx, by, bz;

  /// The place of each brick in [bricks], counted from 1, 0 for a free one.
  final Int32List index;
  final Uint8List bricks;

  late final int nx = bx * _brick, ny = by * _brick, nz = bz * _brick;
  late final double x1 = x0 + nx * cell,
      y1 = y0 + ny * cell,
      z1 = z0 + nz * cell;
  late final double _by = 1 / cell;

  /// What the cells take in memory.
  int get bytes => index.lengthInBytes + bricks.lengthInBytes;

  /// The byte of the cell [cx], [cy], [cz], 0 for a free one and outside.
  int at(int cx, int cy, int cz) {
    if (cx < 0 || cy < 0 || cz < 0 || cx >= nx || cy >= ny || cz >= nz) {
      return 0;
    }
    final b = index[(cx >> 3) + bx * ((cy >> 3) + by * (cz >> 3))];
    if (b == 0) return 0;
    return bricks[(b - 1) << 9 | (cz & 7) << 6 | (cy & 7) << 3 | (cx & 7)];
  }

  /// The kind of the cell at the place [x], [y], [z].
  int kindAt(double x, double y, double z) =>
      at(
        ((x - x0) * _by).floor(),
        ((y - y0) * _by).floor(),
        ((z - z0) * _by).floor(),
      ) >>
      5;

  /// The height of the surfaces of a cell with the byte [v], in cells.
  static double topOf(int v) => ((v & 31) + 1) * (1 / 32);

  /// The least part of a cell that counts as an overlap. Surfaces that touch a
  /// body would stop it without it.
  static const _touch = 0.02;

  static const _never = double.infinity;

  // The questions have optional values. The compiler boxes the numbers of a call
  // with optional ones, thus each question is a front that it puts into the caller
  // and a part with fixed ones.

  /// Finds the first cell of the kinds [mask] on the way from [x], [y], [z] to
  /// [tx], [ty], [tz]. Returns false without one. [out] gets the place, or the
  /// end of the way.
  @pragma('vm:prefer-inline')
  bool ray(
    double x,
    double y,
    double z,
    double tx,
    double ty,
    double tz,
    SpaceHit out, {
    int mask = SpaceKind.sight,
  }) => _ray(x, y, z, tx, ty, tz, out, mask);

  bool _ray(
    double x,
    double y,
    double z,
    double tx,
    double ty,
    double tz,
    SpaceHit out,
    int mask,
  ) {
    out
      ..share = 1
      ..x = tx
      ..y = ty
      ..z = tz
      ..kind = SpaceKind.free
      ..nx = 0
      ..ny = 0
      ..nz = 0;
    // The way in cells from here on.
    final px = (x - x0) * _by, py = (y - y0) * _by, pz = (z - z0) * _by;
    final dx = (tx - x) * _by, dy = (ty - y) * _by, dz = (tz - z) * _by;
    final ix = dx == 0 ? _never : 1 / dx;
    final iy = dy == 0 ? _never : 1 / dy;
    final iz = dz == 0 ? _never : 1 / dz;
    // The part of the way within the grid.
    var t = 0.0, end = 1.0;
    if (dx != 0) {
      final a = -px * ix, b = (nx - px) * ix;
      t = math.max(t, math.min(a, b));
      end = math.min(end, math.max(a, b));
    } else if (px < 0 || px >= nx) {
      return false;
    }
    if (dy != 0) {
      final a = -py * iy, b = (ny - py) * iy;
      t = math.max(t, math.min(a, b));
      end = math.min(end, math.max(a, b));
    } else if (py < 0 || py >= ny) {
      return false;
    }
    if (dz != 0) {
      final a = -pz * iz, b = (nz - pz) * iz;
      t = math.max(t, math.min(a, b));
      end = math.min(end, math.max(a, b));
    } else if (pz < 0 || pz >= nz) {
      return false;
    }
    if (t > end) return false;
    var cx = _within((px + dx * t).floor(), 0, nx - 1);
    var cy = _within((py + dy * t).floor(), 0, ny - 1);
    var cz = _within((pz + dz * t).floor(), 0, nz - 1);
    final ux = dx > 0 ? 1 : 0, uy = dy > 0 ? 1 : 0, uz = dz > 0 ? 1 : 0;
    // The axis of the last step, 0 to 2, or 3 at the start.
    var axis = 3;
    while (true) {
      final b = index[(cx >> 3) + bx * ((cy >> 3) + by * (cz >> 3))];
      // A free brick is one step.
      final s = b == 0 ? 3 : 0;
      final ex = dx == 0 ? _never : ((((cx >> s) + ux) << s) - px) * ix;
      final ey = dy == 0 ? _never : ((((cy >> s) + uy) << s) - py) * iy;
      final ez = dz == 0 ? _never : ((((cz >> s) + uz) << s) - pz) * iz;
      final leave = math.min(ex, math.min(ey, ez));
      if (b != 0) {
        final v =
            bricks[(b - 1) << 9 | (cz & 7) << 6 | (cy & 7) << 3 | (cx & 7)];
        if ((mask >> (v >> 5)) & 1 != 0) {
          final top = cy + topOf(v), at = py + dy * t;
          // Above a surface that does not fill its cell, the ray can come down
          // on it before it leaves the cell.
          final onTop = at >= top && dy < 0 ? (top - py) * iy : _never;
          if (at < top || onTop <= leave && onTop <= end) {
            final share = at < top ? t : onTop;
            out
              ..share = share
              ..x = x + (tx - x) * share
              ..y = y + (ty - y) * share
              ..z = z + (tz - z) * share
              ..kind = v >> 5;
            if (at >= top) {
              out.ny = 1;
            } else if (axis == 0) {
              out.nx = ux == 0 ? 1 : -1;
            } else if (axis == 1) {
              out.ny = uy == 0 ? 1 : -1;
            } else if (axis == 2) {
              out.nz = uz == 0 ? 1 : -1;
            }
            return true;
          }
        }
      }
      t = leave;
      if (t > end) return false;
      if (leave == ex) {
        axis = 0;
        cx = ((cx >> s) + ux << s) - 1 + ux;
        if (cx < 0 || cx >= nx) return false;
        if (s != 0) {
          cy = _alongBrick(py + dy * t, cy);
          cz = _alongBrick(pz + dz * t, cz);
        }
      } else if (leave == ey) {
        axis = 1;
        cy = ((cy >> s) + uy << s) - 1 + uy;
        if (cy < 0 || cy >= ny) return false;
        if (s != 0) {
          cx = _alongBrick(px + dx * t, cx);
          cz = _alongBrick(pz + dz * t, cz);
        }
      } else {
        axis = 2;
        cz = ((cz >> s) + uz << s) - 1 + uz;
        if (cz < 0 || cz >= nz) return false;
        if (s != 0) {
          cx = _alongBrick(px + dx * t, cx);
          cy = _alongBrick(py + dy * t, cy);
        }
      }
    }
  }

  static int _within(int v, int low, int high) => v < low
      ? low
      : v > high
      ? high
      : v;

  /// The cell of the place [at] in the brick of the cell [c]. The place can be
  /// a rounding error outside of it.
  static int _alongBrick(double at, int c) =>
      _within(at.floor(), c & ~7, c | 7);

  /// The distance from [x], [y], [z] to the next surface of the kinds [mask],
  /// at most [most].
  @pragma('vm:prefer-inline')
  double room(
    double x,
    double y,
    double z,
    double most, {
    int mask = SpaceKind.body,
  }) => _room(x, y, z, most, mask);

  double _room(double x, double y, double z, double most, int mask) {
    final px = (x - x0) * _by, py = (y - y0) * _by, pz = (z - z0) * _by;
    final r = most * _by;
    var best = r * r;
    final lx = math.max(0, (px - r).floor()),
        hx = math.min(nx - 1, (px + r).floor());
    final ly = math.max(0, (py - r).floor()),
        hy = math.min(ny - 1, (py + r).floor());
    final lz = math.max(0, (pz - r).floor()),
        hz = math.min(nz - 1, (pz + r).floor());
    for (var cz = lz; cz <= hz; cz++) {
      final ez = _apart(pz, cz + 0.0, cz + 1.0);
      for (var cy = ly; cy <= hy; cy++) {
        for (var cx = lx; cx <= hx; cx++) {
          final b = index[(cx >> 3) + bx * ((cy >> 3) + by * (cz >> 3))];
          if (b == 0) {
            cx |= 7;
            continue;
          }
          final v =
              bricks[(b - 1) << 9 | (cz & 7) << 6 | (cy & 7) << 3 | (cx & 7)];
          if ((mask >> (v >> 5)) & 1 == 0) continue;
          final ex = _apart(px, cx + 0.0, cx + 1.0);
          final ey = _apart(py, cy + 0.0, cy + topOf(v));
          final d = ex * ex + ey * ey + ez * ez;
          if (d < best) best = d;
        }
      }
    }
    return _root(best) * cell;
  }

  // alloc: math.sqrt's num parameter, a double the VM passes unboxed
  static double _root(double v) => math.sqrt(v);

  /// The distance of [p] to the span [low] to [high].
  static double _apart(double p, double low, double high) => p < low
      ? low - p
      : p > high
      ? p - high
      : 0;

  /// Moves a sphere of [radius] from [x], [y], [z] to [tx], [ty], [tz] up to
  /// the first surface of the kinds [mask]. Returns the share of the way that
  /// is free and fills [out] with the middle of the sphere there. A sphere that
  /// has less room at its start is smaller on the whole way.
  @pragma('vm:prefer-inline')
  double sweep(
    double x,
    double y,
    double z,
    double tx,
    double ty,
    double tz,
    double radius,
    SpaceHit out, {
    int mask = SpaceKind.sight,
  }) => _sweep(x, y, z, tx, ty, tz, radius, out, mask);

  double _sweep(
    double x,
    double y,
    double z,
    double tx,
    double ty,
    double tz,
    double radius,
    SpaceHit out,
    int mask,
  ) {
    final own = room(x, y, z, radius, mask: mask) * _by;
    final r = math.max(0.0, own - _touch);
    final p = _p, d = _d, c = _c;
    p[0] = (x - x0) * _by;
    p[1] = (y - y0) * _by;
    p[2] = (z - z0) * _by;
    d[0] = (tx - x) * _by;
    d[1] = (ty - y) * _by;
    d[2] = (tz - z) * _by;
    // The layers of cells across the longest axis come one after the other.
    final d0 = _size(d[0]), d1 = _size(d[1]), d2 = _size(d[2]);
    final a = d0 >= d1 ? (d0 >= d2 ? 0 : 2) : (d1 >= d2 ? 1 : 2);
    final u = (a + 1) % 3, w = (a + 2) % 3;
    final length = _size(d[a]), forward = d[a] >= 0;
    var best = 1.0, kind = SpaceKind.free;
    if (length > 0) {
      final low = math.min(p[a], p[a] + d[a]) - r;
      final high = math.max(p[a], p[a] + d[a]) + r;
      final first = low.floor(), last = high.floor();
      for (var k = 0; k <= last - first; k++) {
        final l = forward ? first + k : last - k;
        // The shares of the way at which the sphere can touch the layer.
        // A whole number in a sum with a double is boxed, but not one plus 0.0.
        final at0 = l + 0.0, at1 = l + 1.0;
        final near = forward ? at0 - r - p[a] : p[a] - at1 - r;
        final far = forward ? at1 + r - p[a] : p[a] - at0 + r;
        final from = near <= 0 ? 0.0 : near / length;
        if (from >= best) break;
        final to = math.min(best, far / length);
        if (to < 0) continue;
        c[a] = l;
        final u0 = p[u] + d[u] * from, u1 = p[u] + d[u] * to;
        final w0 = p[w] + d[w] * from, w1 = p[w] + d[w] * to;
        final uh = (math.max(u0, u1) + r).floor();
        final wh = (math.max(w0, w1) + r).floor();
        final ul = (math.min(u0, u1) - r).floor();
        for (var j = (math.min(w0, w1) - r).floor(); j <= wh; j++) {
          c[w] = j;
          for (var i = ul; i <= uh; i++) {
            c[u] = i;
            final v = at(c[0], c[1], c[2]);
            if ((mask >> (v >> 5)) & 1 == 0) continue;
            final t = _touches(topOf(v), r, best);
            if (t < best) {
              best = t;
              kind = v >> 5;
            }
          }
        }
      }
    }
    out
      ..share = best
      ..x = x + (tx - x) * best
      ..y = y + (ty - y) * best
      ..z = z + (tz - z) * best
      ..kind = kind
      ..nx = 0
      ..ny = 0
      ..nz = 0;
    return best;
  }

  /// The size of [v]. `double.abs` boxes its answer.
  @pragma('vm:prefer-inline')
  static double _size(double v) => v < 0 ? -v : v;

  /// The start, the way and the cell of the [sweep] that runs, in cells.
  static final _p = Float64List(3), _d = Float64List(3), _c = Int32List(3);

  /// The share of the way at which a sphere of [r] touches the cell [_c] filled
  /// up to [top], [before] when it does not come so near by then.
  static double _touches(double top, double r, double before) {
    final p = _p, d = _d;
    final x = _c[0] + 0.0, y = _c[1] + 0.0, z = _c[2] + 0.0;
    var t = 0.0, end = before;
    // The box around the cell that is wider by the radius comes first.
    for (var k = 0; k < 3; k++) {
      final side = _c[k] + 0.0;
      final low = side - r, high = side + (k == 1 ? top : 1.0) + r;
      if (d[k] == 0) {
        if (p[k] <= low || p[k] >= high) return before;
        continue;
      }
      final a = (low - p[k]) / d[k], b = (high - p[k]) / d[k];
      t = math.max(t, math.min(a, b));
      end = math.min(end, math.max(a, b));
    }
    if (t >= end) return before;
    // Its corners are round. The sphere goes on by the room that is left.
    final speed = _root(d[0] * d[0] + d[1] * d[1] + d[2] * d[2]);
    for (var i = 0; i < 24; i++) {
      final ex = _apart(p[0] + d[0] * t, x, x + 1.0);
      final ey = _apart(p[1] + d[1] * t, y, y + top);
      final ez = _apart(p[2] + d[2] * t, z, z + 1.0);
      final left = _root(ex * ex + ey * ey + ez * ez) - r;
      if (left < 0.004) return t;
      t += left / speed;
      if (t >= end) return before;
    }
    return t;
  }

  /// The height that [groundAt] gives without a ground.
  static const none = double.negativeInfinity;

  /// The height of the highest surface of the kinds [mask] at or below [y]
  /// under a body with a half width of [half] at [x], [z]. Returns [none] when
  /// there is none down to [y] less [down], and infinity when a cell is in the
  /// way at [y].
  @pragma('vm:prefer-inline')
  double groundAt(
    double x,
    double y,
    double z, {
    double half = SpaceBody.halfWidth,
    double down = 64,
    int mask = SpaceKind.body,
  }) => _groundAt(x, y, z, half, down, mask);

  double _groundAt(
    double x,
    double y,
    double z,
    double half,
    double down,
    int mask,
  ) {
    final top = (y - y0) * _by + _touch, low = (y - down - y0) * _by - _touch;
    final lx = ((x - half - x0) * _by + _touch).floor();
    final hx = ((x + half - x0) * _by - _touch).floor();
    final lz = ((z - half - z0) * _by + _touch).floor();
    final hz = ((z + half - z0) * _by - _touch).floor();
    final from = math.min(ny - 1, top.floor());
    var best = low;
    for (var cz = lz; cz <= hz; cz++) {
      for (var cx = lx; cx <= hx; cx++) {
        if (cx < 0 || cz < 0 || cx >= nx || cz >= nz) continue;
        final column = (cx >> 3) + bx * by * (cz >> 3);
        final inBrick = (cz & 7) << 6 | (cx & 7);
        for (var cy = from; cy >= 0 && cy + 1 > best; cy--) {
          final b = index[column + bx * (cy >> 3)];
          if (b == 0) {
            cy &= ~7;
            continue;
          }
          final v = bricks[(b - 1) << 9 | inBrick | (cy & 7) << 3];
          if ((mask >> (v >> 5)) & 1 == 0) continue;
          final h = cy + topOf(v);
          if (h > top) return double.infinity;
          if (h > best) best = h;
          break;
        }
      }
    }
    return best == low ? none : y0 + best * cell;
  }

  /// Whether a body of [height] with a half width of [half] has room with its
  /// feet at [x], [y], [z].
  @pragma('vm:prefer-inline')
  bool fits(
    double x,
    double y,
    double z, {
    double half = SpaceBody.halfWidth,
    double height = SpaceBody.tall,
    int mask = SpaceKind.body,
  }) => _fits(x, y, z, half, height, mask);

  bool _fits(
    double x,
    double y,
    double z,
    double half,
    double height,
    int mask,
  ) {
    final feet = (y - y0) * _by + _touch;
    final lx = math.max(0, ((x - half - x0) * _by + _touch).floor());
    final hx = math.min(nx - 1, ((x + half - x0) * _by - _touch).floor());
    final lz = math.max(0, ((z - half - z0) * _by + _touch).floor());
    final hz = math.min(nz - 1, ((z + half - z0) * _by - _touch).floor());
    final ly = math.max(0, feet.floor());
    final hy = math.min(ny - 1, ((y + height - y0) * _by - _touch).floor());
    for (var cz = lz; cz <= hz; cz++) {
      for (var cx = lx; cx <= hx; cx++) {
        final column = (cx >> 3) + bx * by * (cz >> 3);
        final inBrick = (cz & 7) << 6 | (cx & 7);
        for (var cy = ly; cy <= hy; cy++) {
          final b = index[column + bx * (cy >> 3)];
          if (b == 0) {
            cy |= 7;
            continue;
          }
          final v = bricks[(b - 1) << 9 | inBrick | (cy & 7) << 3];
          if ((mask >> (v >> 5)) & 1 != 0 && cy + topOf(v) > feet) return false;
        }
      }
    }
    return true;
  }

  /// The free height over the feet of a body at [x], [y], [z], at most [most].
  @pragma('vm:prefer-inline')
  double headroom(
    double x,
    double y,
    double z,
    double most, {
    double half = SpaceBody.halfWidth,
    int mask = SpaceKind.body,
  }) => _headroom(x, y, z, most, half, mask);

  double _headroom(
    double x,
    double y,
    double z,
    double most,
    double half,
    int mask,
  ) {
    final feet = (y - y0) * _by + _touch;
    final lx = math.max(0, ((x - half - x0) * _by + _touch).floor());
    final hx = math.min(nx - 1, ((x + half - x0) * _by - _touch).floor());
    final lz = math.max(0, ((z - half - z0) * _by + _touch).floor());
    final hz = math.min(nz - 1, ((z + half - z0) * _by - _touch).floor());
    final ly = math.max(0, feet.floor());
    var hy = math.min(ny - 1, ((y + most - y0) * _by).floor());
    var free = y + most;
    for (var cz = lz; cz <= hz; cz++) {
      for (var cx = lx; cx <= hx; cx++) {
        for (var cy = ly; cy <= hy; cy++) {
          final v = at(cx, cy, cz);
          if ((mask >> (v >> 5)) & 1 == 0 || cy + topOf(v) <= feet) continue;
          hy = cy;
          free = math.min(free, y0 + cy * cell);
        }
      }
    }
    return math.max(0, free - y);
  }
}
