// The ways over the places of a scene, and the field of distances to a goal
// that moves.
import 'dart:math' as math;
import 'dart:typed_data';

import 'space_body.dart';
import 'space_floors.dart';
import 'space_grid.dart';

/// The way that [SpaceWays.next] gives, filled in place.
final class SpaceWay {
  /// The place to go to in a straight line. A program that never reads [y] would
  /// lose the field, and its setter would then box each number.
  double x = 0;
  @pragma('vm:entry-point')
  double y = 0;
  double z = 0;

  /// The length of the whole way to the goal in units.
  double distance = 0;

  /// Whether the line ends at the goal itself.
  bool atGoal = false;

  /// The height of the next step up that is higher than a stair, 0 without one.
  double jump = 0;
}

/// The steps that a walker takes. It steps or jumps [up] by that much at most
/// and goes [down] by that much at most.
typedef SpaceWalker = ({double up, double down});

/// A walker by the rules of blocks. It jumps up one and falls three without
/// harm.
const spaceWalker = (up: 1.0, down: 3.0);

/// The ways over the places of [floors] for one kind of walker, and a field with
/// the distance of each place to a goal.
///
/// The field is computed again in parts by [work], thus its cost in a frame is
/// what the caller allows. Questions use the last whole field until then.
/// Nothing here allocates after the constructor.
final class SpaceWays {
  // alloc-cold: once per place that a mod sets up.
  /// The ways over the steps in [links] ([linksOf]). They stay out of the places
  /// with a mark of [never] and on those that have all marks of [only].
  SpaceWays(
    this.floors,
    this.links, {
    this.never = PlaceMark.lava,
    this.only = 0,
  }) : assert(links.length == floors.count * 8);

  final SpaceFloors floors;
  final int never, only;

  /// The place that a step from each place leads to, -1 for none, by the place
  /// and the direction 0 to 7.
  final Int32List links;

  /// The directions along x and z. The first four are straight.
  static const dirX = [1, -1, 0, 0, 1, -1, 1, -1];
  static const dirZ = [0, 0, 1, -1, 1, 1, -1, -1];

  /// The cost of a straight and of a diagonal step, and what a step into water,
  /// along an edge or up a block costs more. All are smaller than the buckets.
  static const _straight = 5, _diagonal = 7, _buckets = 32;
  static const _wet = 5, _edge = 6, _climb = 6;

  /// The highest step that needs no jump.
  static const _stair = 0.6;

  /// The distance of a place from which no way leads to the goal.
  static const far = 0x3fffffff;

  // alloc-cold: once per scene, off the frame.
  /// Finds the steps of [walker] between the places of [f] and sets
  /// [PlaceMark.edge] on those beside a deeper drop.
  static Int32List linksOf(
    SpaceFloors f,
    SpaceGrid grid,
    SpaceWalker walker, {
    double height = SpaceBody.tall,
  }) {
    final links = Int32List(f.count * 8)..fillRange(0, f.count * 8, -1);
    for (var c = 0; c < f.nx * f.nz; c++) {
      for (var p = f.first[c]; p < f.last[c]; p++) {
        link(links, f, grid, walker, height, c, p);
      }
    }
    return links;
  }

  /// Finds the steps of [walker] from the place [p] of the column [c] into
  /// [links] and sets [PlaceMark.edge] where it has a deeper drop beside it.
  static void link(
    Int32List links,
    SpaceFloors f,
    SpaceGrid grid,
    SpaceWalker walker,
    double height,
    int c,
    int p,
  ) {
    final i = c % f.nx, k = c ~/ f.nx;
    final h = f.heights[p], own = h + f.rooms[p] - height + 0.01;
    for (var d = 0; d < 8; d++) {
      links[p * 8 + d] = -1;
      final ni = i + dirX[d], nk = k + dirZ[d];
      if (ni < 0 || nk < 0 || ni >= f.nx || nk >= f.nz) continue;
      // A diagonal step needs both of its sides, else it cuts a corner.
      if (d >= 4 &&
          (links[p * 8 + (dirX[d] > 0 ? 0 : 1)] < 0 ||
              links[p * 8 + (dirZ[d] > 0 ? 2 : 3)] < 0)) {
        continue;
      }
      final q = _stepTo(f, ni + f.nx * nk, h, own, height, walker.up);
      if (q >= 0 && h - f.heights[q] <= walker.down) {
        links[p * 8 + d] = q;
      } else if (q >= 0 ||
          grid.fits(
            f.x0 + (ni + 0.0) * f.spacing,
            h,
            f.z0 + (nk + 0.0) * f.spacing,
            height: height,
          )) {
        f.marks[p] |= PlaceMark.edge;
      }
    }
  }

  /// The place of the column [c] that a body reaches from the height [h], or
  /// -1. Its head has room up to a place at [own].
  static int _stepTo(
    SpaceFloors f,
    int c,
    double h,
    double own,
    double height,
    double up,
  ) {
    var step = -1;
    for (var p = f.first[c]; p < f.last[c]; p++) {
      final to = f.heights[p];
      if (to > h + up + 0.01) continue;
      if (to > h + 0.01) {
        if (to <= own) step = p;
        continue;
      }
      // Level or down. The body goes in at its own height.
      if (to + f.rooms[p] + 0.01 >= h + height) return p;
      break;
    }
    return step;
  }

  bool _isOpen(int p) =>
      floors.marks[p] & never == 0 && floors.marks[p] & only == only;

  late Int32List _field = _empty(), _next = _empty();
  // alloc-cold: once per place that a mod sets up.
  Int32List _empty() =>
      Int32List(floors.count)..fillRange(0, floors.count, far);

  /// The places that wait, by their distance, in lists of both directions.
  final _heads = Int32List(_buckets)..fillRange(0, _buckets, -1);
  late final _after = Int32List(floors.count),
      _before = Int32List(floors.count);
  int _reach = 0, _waiting = 0, _worked = 0;
  int _goal = -1, _asked = -1;
  double _gx = 0, _gy = 0, _gz = 0, _wx = 0, _wy = 0, _wz = 0;

  /// The place of the goal in the field that [next] uses, -1 before the first.
  int get goal => _goal;

  /// The distances of the places to the goal in the field that [next] uses, in
  /// [stepCost] for each straight step, [far] without a way.
  Int32List get field => _field;
  static const stepCost = _straight;

  /// Whether a new field is on its way.
  bool get busy => _asked >= 0;

  /// Whether the floors changed since the field that [next] uses.
  bool _isOld = false;

  /// Goes on with floors that changed. [moved] has [n] pairs of a new place and
  /// the one that it was before, or -1. The last whole field stays in use with
  /// the distances of the places that are still there, and one on its way
  /// begins anew.
  void follow(Int32List moved, int n) {
    _asked = -1;
    if (_goal < 0) return;
    _isOld = true;
    var goal = _goal;
    for (var i = 0; i < n; i++) {
      final p = moved[2 * i], was = moved[2 * i + 1];
      _field[p] = was < 0 ? far : _field[was];
      if (was == _goal) goal = p;
    }
    _goal = goal;
  }

  /// Starts a new field for the goal at [x], [y], [z], unless one is on its
  /// way. Returns whether it started. A goal that stands nowhere starts none.
  bool aim(double x, double y, double z) {
    if (_asked >= 0) return false;
    final p = floors.at(x, y, z);
    if (p < 0) return false;
    _asked = p;
    _wx = x;
    _wy = y;
    _wz = z;
    _next.fillRange(0, _next.length, far);
    _heads.fillRange(0, _buckets, -1);
    _reach = _waiting = _worked = 0;
    _put(p, 0);
    return true;
  }

  /// Goes on with the field over [places] places at most. Returns whether it
  /// was finished by that.
  bool work(int places) {
    if (_asked < 0) return false;
    final f = floors;
    _worked += places;
    for (var n = 0; n < places && _waiting > 0; n++) {
      while (_heads[_reach & (_buckets - 1)] < 0) {
        _reach++;
      }
      final p = _heads[_reach & (_buckets - 1)];
      _take(p);
      final c = f.columns[p], i = c % f.nx, k = c ~/ f.nx;
      final own = _next[p], marks = f.marks[p], h = f.heights[p];
      // What it costs to come to this place from any side.
      var here = 0;
      if (marks & PlaceMark.water != 0) here += _wet;
      if (marks & PlaceMark.edge != 0) here += _edge;
      for (var d = 0; d < 8; d++) {
        final fi = i - dirX[d], fk = k - dirZ[d];
        if (fi < 0 || fk < 0 || fi >= f.nx || fk >= f.nz) continue;
        final from = fi + f.nx * fk;
        for (var q = f.first[from]; q < f.last[from]; q++) {
          if (links[q * 8 + d] != p || !_isOpen(q)) continue;
          final cost =
              own +
              here +
              (d < 4 ? _straight : _diagonal) +
              (h - f.heights[q] > _stair ? _climb : 0);
          if (cost >= _next[q]) continue;
          if (_next[q] != far) _take(q);
          _put(q, cost);
        }
      }
    }
    if (_waiting > 0) return false;
    final done = _next;
    _next = _field;
    _field = done;
    _goal = _asked;
    _gx = _wx;
    _gy = _wy;
    _gz = _wz;
    _asked = -1;
    _isOld = false;
    return true;
  }

  void _put(int p, int distance) {
    _next[p] = distance;
    final b = distance & (_buckets - 1), head = _heads[b];
    _after[p] = head;
    _before[p] = -1 - b;
    if (head >= 0) _before[head] = p;
    _heads[b] = p;
    _waiting++;
  }

  void _take(int p) {
    final a = _after[p], b = _before[p];
    if (b < 0) {
      _heads[-1 - b] = a;
    } else {
      _after[b] = a;
    }
    if (a >= 0) _before[a] = b;
    _waiting--;
  }

  /// The steps ahead that [next] looks for a straight line.
  static const _ahead = 12;
  final _path = Int32List(_ahead + 1);

  /// Fills [out] with the way of a body at [x], [y], [z] to the goal. Returns
  /// false when no way leads there or no field is ready.
  bool next(double x, double y, double z, SpaceWay out) {
    if (_goal < 0) return false;
    final f = floors, from = f.at(x, y, z);
    if (from < 0 || _field[from] >= far) return false;
    out
      ..distance = _field[from] * f.spacing / _straight
      ..jump = 0
      ..atGoal = false;
    var n = 0, p = from;
    _path[0] = from;
    while (n < _ahead && p != _goal) {
      var best = -1, least = _field[p];
      for (var d = 0; d < 8; d++) {
        final q = links[p * 8 + d];
        if (q < 0 || _field[q] >= least) continue;
        least = _field[q];
        best = q;
      }
      if (best < 0) break;
      if (out.jump == 0 && f.heights[best] - f.heights[p] > _stair) {
        out.jump = f.heights[best] - f.heights[p];
      }
      _path[++n] = p = best;
    }
    if (p == _goal && isStraight(from, p)) {
      out
        ..x = _gx
        ..y = _gy
        ..z = _gz
        ..atGoal = true;
      return true;
    }
    var to = n;
    while (to > 1 && !isStraight(from, _path[to])) {
      to--;
    }
    final c = f.columns[_path[to]];
    out
      ..x = f.xOf(c)
      ..y = f.heights[_path[to]]
      ..z = f.zOf(c);
    return true;
  }

  /// Whether a straight line of steps leads from the place [a] to the place
  /// [b] without a jump or an edge beside it.
  bool isStraight(int a, int b) {
    final f = floors, ca = f.columns[a], cb = f.columns[b];
    final di = cb % f.nx - ca % f.nx, dk = cb ~/ f.nx - ca ~/ f.nx;
    final n = math.max(di.abs(), dk.abs());
    var p = a, i = 0, k = 0;
    for (var s = 1; s <= n; s++) {
      final ti = (di * s / n).round(), tk = (dk * s / n).round();
      final q = links[p * 8 + _direction(ti - i, tk - k)];
      if (q < 0 || !_isOpen(q)) return false;
      if ((f.heights[q] - f.heights[p]).abs() > _stair) return false;
      if (s < n && f.marks[q] & PlaceMark.edge != 0) return false;
      p = q;
      i = ti;
      k = tk;
    }
    return p == b;
  }

  static int _direction(int i, int k) => k == 0
      ? (i > 0 ? 0 : 1)
      : i == 0
      ? (k > 0 ? 2 : 3)
      : (i > 0 ? 4 : 5) + (k > 0 ? 0 : 2);

  // alloc-cold: once per snapshot.
  /// What a snapshot keeps of the field, the goal of the last whole one and the
  /// goal and the progress of the one on its way. A field from before the last
  /// change of the floors comes whole, for the fraction of a second in which it
  /// is in use.
  List<double> get state => [
    if (_goal < 0) ...[0, 0, 0, 0] else ...[1, _gx, _gy, _gz],
    if (_asked < 0) ...[0, 0, 0, 0] else ...[1, _wx, _wy, _wz],
    _asked < 0 ? 0 : _worked.toDouble(),
    if (_isOld) ..._whole(),
  ];

  // alloc-cold: once per snapshot.
  /// The number of the goal and the distances in the order of the columns, as
  /// the numbers of the places depend on the order of the changes.
  List<double> _whole() {
    final out = <double>[0], f = floors;
    for (var c = 0; c < f.nx * f.nz; c++) {
      for (var p = f.first[c]; p < f.last[c]; p++) {
        if (p == _goal) out[0] = out.length.toDouble();
        out.add(_field[p].toDouble());
      }
    }
    return out;
  }

  // alloc-cold: once per restore.
  /// Computes the field of [state] again, on the same space and marks.
  void restore(List<double> state) {
    final [had, gx, gy, gz, busy, wx, wy, wz, worked, ...whole] = state;
    _goal = _asked = -1;
    _isOld = whole.isNotEmpty;
    if (_isOld) {
      var n = 1;
      final f = floors;
      for (var c = 0; c < f.nx * f.nz; c++) {
        for (var p = f.first[c]; p < f.last[c]; p++) {
          if (n == whole[0]) _goal = p;
          _field[p] = whole[n++].toInt();
        }
      }
      _gx = gx;
      _gy = gy;
      _gz = gz;
    } else if (had != 0) {
      aim(gx, gy, gz);
      work(floors.count + 1);
    }
    if (busy != 0) {
      aim(wx, wy, wz);
      work(worked.toInt());
    }
  }

  // alloc-cold: once per place that a mod sets up.
  /// Returns the places that steps lead to from the place [start], a byte of 1
  /// for each.
  Uint8List reachedFrom(int start) {
    final out = Uint8List(floors.count);
    if (start < 0) return out;
    final queue = Int32List(floors.count);
    out[start] = 1;
    queue[0] = start;
    for (var head = 0, tail = 1; head < tail; head++) {
      for (var d = 0; d < 8; d++) {
        final q = links[queue[head] * 8 + d];
        if (q < 0 || out[q] != 0 || !_isOpen(q)) continue;
        out[q] = 1;
        queue[tail++] = q;
      }
    }
    return out;
  }
}
