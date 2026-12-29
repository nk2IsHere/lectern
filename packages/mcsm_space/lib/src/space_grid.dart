// The cells of a scene and the questions to them. None of the questions
// allocates.
import 'dart:math' as math;
import 'dart:typed_data';

/// The kinds of cells. A cell with surfaces of several kinds has the first one
/// of them.
abstract final class SpaceKind {
  static const free = 0, solid = 1, glass = 2, leaves = 3, lava = 4, water = 5;

  /// The sets of kinds that a question asks for, one bit each. [body] stops a
  /// body, [sight] a look and [any] has liquids too.
  static const body = 1 << solid | 1 << glass | 1 << leaves;
  static const sight = 1 << solid | 1 << leaves;
  static const liquid = 1 << lava | 1 << water;
  static const any = body | liquid;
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

  /// Finds the first cell of the kinds [mask] on the way from [x], [y], [z] to
  /// [tx], [ty], [tz]. Returns false without one. [out] gets the place, or the
  /// end of the way.
  bool ray(
    double x,
    double y,
    double z,
    double tx,
    double ty,
    double tz,
    SpaceHit out, {
    int mask = SpaceKind.sight,
  }) {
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
          if (at < top || onTop <= math.min(leave, end)) {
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
  double room(
    double x,
    double y,
    double z,
    double most, {
    int mask = SpaceKind.body,
  }) {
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
      final ez = _apart(pz, cz.toDouble(), cz + 1.0);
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
          final ex = _apart(px, cx.toDouble(), cx + 1.0);
          final ey = _apart(py, cy.toDouble(), cy + topOf(v));
          final d = ex * ex + ey * ey + ez * ez;
          if (d < best) best = d;
        }
      }
    }
    return math.sqrt(best) * cell;
  }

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
  }) {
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
    final a = d[0].abs() >= d[1].abs()
        ? (d[0].abs() >= d[2].abs() ? 0 : 2)
        : (d[1].abs() >= d[2].abs() ? 1 : 2);
    final u = (a + 1) % 3, w = (a + 2) % 3;
    final length = d[a].abs(), forward = d[a] >= 0;
    var best = 1.0, kind = SpaceKind.free;
    if (length > 0) {
      final low = math.min(p[a], p[a] + d[a]) - r;
      final high = math.max(p[a], p[a] + d[a]) + r;
      final first = low.floor(), last = high.floor();
      for (var k = 0; k <= last - first; k++) {
        final l = forward ? first + k : last - k;
        // The shares of the way at which the sphere can touch the layer.
        final near = forward ? l - r - p[a] : p[a] - (l + 1) - r;
        final far = forward ? l + 1 + r - p[a] : p[a] - l + r;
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

  /// The start, the way and the cell of the [sweep] that runs, in cells.
  static final _p = Float64List(3), _d = Float64List(3), _c = Int32List(3);

  /// The share of the way at which a sphere of [r] touches the cell [_c] filled
  /// up to [top], [before] when it does not come so near by then.
  static double _touches(double top, double r, double before) {
    final p = _p, d = _d;
    final x = _c[0].toDouble(), y = _c[1].toDouble(), z = _c[2].toDouble();
    var t = 0.0, end = before;
    // The box around the cell that is wider by the radius comes first.
    for (var k = 0; k < 3; k++) {
      final low = _c[k] - r, high = _c[k] + (k == 1 ? top : 1.0) + r;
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
    final speed = math.sqrt(d[0] * d[0] + d[1] * d[1] + d[2] * d[2]);
    for (var i = 0; i < 24; i++) {
      final ex = _apart(p[0] + d[0] * t, x, x + 1);
      final ey = _apart(p[1] + d[1] * t, y, y + top);
      final ez = _apart(p[2] + d[2] * t, z, z + 1);
      final left = math.sqrt(ex * ex + ey * ey + ez * ez) - r;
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
  double groundAt(
    double x,
    double y,
    double z, {
    double half = SpaceBody.halfWidth,
    double down = 64,
    int mask = SpaceKind.body,
  }) {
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
  bool fits(
    double x,
    double y,
    double z, {
    double half = SpaceBody.halfWidth,
    double height = SpaceBody.tall,
    int mask = SpaceKind.body,
  }) {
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
  double headroom(
    double x,
    double y,
    double z,
    double most, {
    double half = SpaceBody.halfWidth,
    int mask = SpaceKind.body,
  }) {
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

/// A body that walks through a [SpaceGrid] by steps.
final class SpaceBody {
  /// The half width and the height of a person.
  static const halfWidth = 0.3, tall = 1.8;

  /// The place of the feet.
  double x = 0, y = 0, z = 0;
  double half = halfWidth, height = tall;

  /// The height that the body steps up without a jump. A whole block is 1.
  double up = 0.6;

  /// The deepest step down that the body takes. A deeper one stops it at the
  /// edge like a wall.
  double down = double.infinity;

  /// Whether a wall or an edge stopped the last [walk] on each axis.
  bool stoppedX = false, stoppedZ = false;

  /// Whether an edge was among the things that stopped it.
  bool atEdge = false;

  /// The height of the ground under the body after the last [walk], or
  /// [SpaceGrid.none]. A body in the air stays there. The caller brings it down.
  double ground = SpaceGrid.none;

  /// The longest step on one axis. A longer one could pass a wall.
  static const _step = 0.2;

  /// The height above the ground up to which a body stands on it and goes down
  /// with it.
  static const _stands = 0.02;

  /// Moves the body by [dx] and [dz] along the walls, up steps and down with
  /// the ground. Returns whether nothing stopped it. A body that has no room
  /// where it starts goes through what is around it until it is out.
  bool walk(SpaceGrid g, double dx, double dz) {
    stoppedX = stoppedZ = atEdge = false;
    final n = math.max(1, (math.max(dx.abs(), dz.abs()) / _step).ceil());
    final sx = dx / n, sz = dz / n;
    ground = g.groundAt(x, y, z, half: half);
    for (var i = 0; i < n; i++) {
      if (sx != 0 && !stoppedX) stoppedX = !_to(g, x + sx, z);
      if (sz != 0 && !stoppedZ) stoppedZ = !_to(g, x, z + sz);
    }
    return !stoppedX && !stoppedZ;
  }

  bool _to(SpaceGrid g, double tx, double tz) {
    final stood = y - ground <= _stands || ground == double.infinity;
    var feet = y;
    if (!g.fits(tx, y, tz, half: half, height: height)) {
      final free = g.fits(x, y, z, half: half, height: height);
      if (free) {
        // The least step that has room, as a higher one can be a shelf.
        feet = _stepUp(g, tx, tz);
        if (feet.isInfinite) return false;
      }
    }
    final under = g.groundAt(tx, feet, tz, half: half);
    if (stood && under < feet - _stands && y - under > down) {
      atEdge = true;
      return false;
    }
    x = tx;
    z = tz;
    ground = under;
    // Only a body that stood on the ground goes down a small step with it.
    y = stood && under.isFinite && feet - under <= up ? under : feet;
    return true;
  }

  /// The height of the feet after a step up at [tx], [tz], or infinity.
  double _stepUp(SpaceGrid g, double tx, double tz) {
    // The surfaces of the step end within this many cells.
    final rise = g.cell / 2;
    for (var h = rise; h < up + rise; h += rise) {
      final top = math.min(h, up);
      final under = g.groundAt(tx, y + top, tz, half: half, down: top);
      if (under.isInfinite) continue;
      if (g.fits(tx, under, tz, half: half, height: height) &&
          g.fits(x, under, z, half: half, height: height)) {
        return under;
      }
    }
    return double.infinity;
  }
}
