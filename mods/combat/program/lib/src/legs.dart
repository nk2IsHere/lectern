// The legs of a crawling body. Each one has two parts, which bend to the place of
// its foot. The feet stand in two groups, of which one steps while the other one
// carries the body.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:lectern_mod/game.dart' show Agent, Game, Joint;
import 'package:prismarine_math/clamp.dart';
import 'package:prismarine_math/libm.dart' as libm;

import 'climb.dart' show Climb;
import 'crawler.dart' show CrawlValues;
import 'gait.dart' show rootOf, sizeOf;
import 'ground.dart';
import 'turn.dart';

/// The legs, the head and the tail of a skeleton whose root joint has a head, a
/// tail and a group of legs to each side.
final class Legs {
  Legs._(this.values, this.joints, this.count)
    : _hips = Float64List(3 * count),
      _homes = Float64List(3 * count),
      _feet = Float64List(3 * count),
      _from = Float64List(3 * count),
      _to = Float64List(3 * count),
      _own = Float64List(3 * count),
      _hang = Float64List(count),
      _lengths = Float64List(2 * count),
      _groupOf = List.filled(count, 0),
      _rolls = [for (var i = 0; i < 2 * count; i++) Turn()],
      _sides = [for (var i = 0; i < count; i++) Turn()],
      _still = Float64List(4 * joints.length);

  final CrawlValues values;

  /// The joints of the pose: the root, the head, the tail, the two groups, and
  /// the upper part, the lower part and the foot of each leg.
  final List<String> joints;
  final int count;

  /// The first joint of the legs in [joints].
  static const _first = 5;

  /// The hips as seen from the root joint, and the places of the feet under a body
  /// that stands, as seen from the agent.
  final Float64List _hips, _homes;

  /// The lengths of the two parts of each leg.
  final Float64List _lengths;

  /// The group of each leg, 0 or 1, in which it steps.
  final List<int> _groupOf;

  /// The turn of each part of a leg around itself, and of each leg's group of
  /// joints as seen from the root joint.
  final List<Turn> _rolls, _sides;

  /// The rotations of the joints that stand still in their parents.
  final Float64List _still;

  /// The height of the root joint.
  double _high = 0;

  /// The turns of the head and of the tail at rest.
  final _head = Turn(), _tail = Turn();

  /// The places of the feet in the world, those from which and to which they step,
  /// and those that a free one has as seen from the root joint.
  final Float64List _feet, _from, _to, _own;

  /// How far a foot still is over the ground after a landing.
  final Float64List _hang;

  /// The share of the step of each group, or -1 while it stands, the group that
  /// stepped last and whether the feet are free.
  final _steps = Float64List.fromList([-1, -1]);
  int _last = 0;
  bool _free = false;

  /// Whether the feet go up a wall, and whether a group came to the ground.
  bool climbs = false, stepped = false;

  /// The place in the steps on a wall, in cycles.
  double _cycle = 0;

  /// Whether the foot [i] stands on the ground.
  bool stand(int i) => !_free && _steps[_groupOf[i]] < 0;

  /// The speed of the body and that of its turn.
  double speedX = 0, speedZ = 0, spin = 0;

  /// The agent and the root joint in the last pose.
  double _x = 0, _y = 0, _z = 0, _yaw = 0, _size = 1;
  final _root = Turn();

  final _a = Turn(), _b = Turn(), _c = Turn(), _d = Turn();

  // alloc-cold: once per fight and restore
  /// The legs of [agent] as it stands in the first frame of the clip of [v], or
  /// null for another skeleton.
  static Legs? of(Game game, Agent agent, CrawlValues v) {
    final all = agent.skeleton;
    if (all.isEmpty) return null;
    List<int> under(int i) => [
      for (final (n, j) in all.indexed)
        if (j.parent == i) n,
    ];
    final ends = <int>[], groups = <int>[];
    for (final i in under(0)) {
      (under(i).length > 1 ? groups : ends).add(i);
    }
    if (ends.length != 2 || groups.length != 2) return null;
    ends.sort((a, b) => _z0(all[b]).compareTo(_z0(all[a])));
    final parts = <int>[0, ...ends, ...groups];
    final sides = <int>[];
    for (final (side, g) in groups.indexed) {
      for (final upper in under(g)) {
        final lower = under(upper);
        final foot = lower.length == 1 ? under(lower[0]) : const <int>[];
        if (foot.length != 1) return null;
        parts.addAll([upper, lower[0], foot[0]]);
        sides.add(side);
      }
    }
    return Legs._(v, [for (final i in parts) all[i].name], sides.length)
      .._measure(all, parts, sides, game.clipPose(agent, v.clip));
  }

  static double _z0(Joint j) => j.z;

  // alloc-cold: once per fight and restore
  void _measure(
    List<Joint> all,
    List<int> at,
    List<int> sides,
    Float64List? pose,
  ) {
    final n = at.length;
    final turns = [for (var i = 0; i < n; i++) Turn()];
    final px = Float64List(n), py = Float64List(n), pz = Float64List(n);
    for (var i = 0; i < n; i++) {
      final j = all[at[i]], o = 7 * at[i] + 3;
      final own = pose == null
          ? Turn(j.qx, j.qy, j.qz, j.qw)
          : Turn(pose[o], pose[o + 1], pose[o + 2], pose[o + 3]);
      if (i == 0) {
        // The body itself stands level.
        _high = j.y;
        continue;
      }
      _still
        ..[4 * i] = own.x
        ..[4 * i + 1] = own.y
        ..[4 * i + 2] = own.z
        ..[4 * i + 3] = own.w;
      final k = at.indexOf(j.parent), up = turns[k]..rotate(j.x, j.y, j.z);
      px[i] = px[k] + up.vx;
      py[i] = py[k] + up.vy;
      pz[i] = pz[k] + up.vz;
      turns[i].setProduct(up, own);
    }
    _head.setFrom(turns[1]);
    _tail.setFrom(turns[2]);
    for (var i = 0; i < count; i++) {
      final u = _first + 3 * i, o = 3 * i;
      _hips
        ..[o] = px[u]
        ..[o + 1] = py[u]
        ..[o + 2] = pz[u];
      _homes
        ..[o] = px[u + 2]
        ..[o + 2] = pz[u + 2];
      _sides[i].setFrom(turns[3 + sides[i]]);
      for (var k = 0; k < 2; k++) {
        final dx = px[u + k + 1] - px[u + k], dy = py[u + k + 1] - py[u + k];
        final dz = pz[u + k + 1] - pz[u + k];
        final l = _lengths[2 * i + k] = rootOf(dx * dx + dy * dy + dz * dz);
        _a.setFacing(dx / l, dy / l, dz / l);
        _rolls[2 * i + k].setWithin(_a, turns[u + k]);
      }
    }
    // Neighbours and the two legs of a pair step in turns.
    for (final side in const [0, 1]) {
      final own = [
        for (var i = 0; i < count; i++)
          if (sides[i] == side) i,
      ]..sort((a, b) => _homes[3 * b + 2].compareTo(_homes[3 * a + 2]));
      for (final (row, i) in own.indexed) {
        _groupOf[i] = (row + side) & 1;
      }
    }
    _foot = _high + py[_first + 2];
  }

  /// The height of the end of a leg over the ground.
  double _foot = 0;

  /// The place under the body at which the foot [i] stands, [left] seconds from
  /// now, into [_tx] and [_tz].
  void _spot(int i, double left, double wide) {
    final to = _yaw + clampDouble(spin * left, -0.6, 0.6);
    final sn = libm.sin(to), cs = libm.cos(to), k = wide * _size;
    final hx = _homes[3 * i] * k, hz = _homes[3 * i + 2] * k;
    _tx = _x + speedX * left + hx * cs + hz * sn;
    _tz = _z + speedZ * left - hx * sn + hz * cs;
  }

  double _tx = 0, _tz = 0;

  /// Puts all feet under the body at once.
  void stands(Ground on, double y) {
    for (var i = 0; i < count; i++) {
      _spot(i, 0, 1);
      _feet
        ..[3 * i] = _tx
        ..[3 * i + 1] = on.under(_tx, y, _tz)
        ..[3 * i + 2] = _tz;
      _hang[i] = 0;
    }
    _steps[0] = _steps[1] = -1;
    _free = false;
  }

  /// Goes on by [dt] seconds over [on]. The feet of the body are at the height
  /// [y] and rise by [rises]. The legs are [free] in the air and [onBack], where
  /// they tremble by [time].
  void update(
    double dt,
    Ground on,
    double y,
    double rises,
    double time,
    bool free,
    bool onBack,
  ) {
    if (free) {
      if (!_free) _steps[0] = _steps[1] = -1;
      _free = true;
      climbs ? _goesUp(dt) : _hangs(dt, onBack, rises, time);
      return;
    }
    if (_free) _lands(on, y);
    final v = rootOf(speedX * speedX + speedZ * speedZ) / _size, k = values;
    final fast = math.max(math.max(v, sizeOf(spin) * 0.8), 0.1);
    final step = clampDouble(k.stride / fast, k.quick, k.slow);
    final wide = 1 - (1 - k.narrow) * math.min<double>(1.0, v / 2.5);
    // The seconds by which a step ends ahead of its place, for the way that the
    // foot falls back until the next one.
    final ahead = v < 0.15 ? 0.0 : math.min(step / 2, 0.32 / v);
    for (var g = 0; g < 2; g++) {
      if (_steps[g] < 0) continue;
      final s = _steps[g] = _steps[g] + dt / step * _hurry(1 - g);
      final left = (1 - s) * step;
      for (var i = 0; i < count; i++) {
        if (_groupOf[i] == g) _swings(i, s, left, ahead, wide, on, y);
      }
      if (s < 1) continue;
      _steps[g] = -1;
      _last = g;
      stepped = true;
    }
    final fade = libm.exp(-dt / 0.03);
    for (var i = 0; i < count; i++) {
      _hang[i] *= fade;
    }
    if (_steps[0] >= 0 || _steps[1] >= 0) return;
    final next = 1 - _last;
    if (_wants(next, ahead, wide)) {
      _begins(next);
    } else if (_wants(_last, ahead, wide)) {
      _begins(_last);
    }
  }

  /// How much faster a step ends for the feet of the group [g], which stand as
  /// far away as the legs reach.
  double _hurry(int g) {
    var most = 0.0;
    for (var i = 0; i < count; i++) {
      if (_groupOf[i] != g) continue;
      final o = 3 * i, dx = _own[o] - _hips[o], dy = _own[o + 1] - _hips[o + 1];
      final dz = _own[o + 2] - _hips[o + 2];
      final long = _lengths[2 * i] + _lengths[2 * i + 1];
      most = math.max(most, rootOf(dx * dx + dy * dy + dz * dz) / long);
    }
    return 1 + 1.6 * clampDouble((most - 0.88) / 0.1, 0, 1);
  }

  void _begins(int g) {
    _steps[g] = 0;
    for (var i = 0; i < 3 * count; i++) {
      _from[i] = _feet[i];
    }
  }

  /// Whether a foot of the group [g] is so far behind that it has to step.
  bool _wants(int g, double ahead, double wide) {
    final v = rootOf(speedX * speedX + speedZ * speedZ);
    final ux = v < 1e-3 ? 0.0 : speedX / v, uz = v < 1e-3 ? 0.0 : speedZ / v;
    // The way behind its place at which a foot of a steady run steps, and the one
    // to any side.
    final back = v * ahead,
        off = (0.07 + 0.05 * math.min<double>(1.0, v)) * _size;
    for (var i = 0; i < count; i++) {
      if (_groupOf[i] != g) continue;
      _spot(i, 0, wide);
      final dx = _tx - _feet[3 * i], dz = _tz - _feet[3 * i + 2];
      final behind = dx * ux + dz * uz, aside = sizeOf(dx * uz - dz * ux);
      if (v < 0.15) {
        if (dx * dx + dz * dz > off * off) return true;
      } else if (aside > off || behind > back * 0.92 || behind < -back - off) {
        return true;
      }
    }
    return false;
  }

  /// The share of a step until which its end moves with the body. Later a change
  /// of the way would pull the foot over the ground.
  static const _aims = 0.6;

  /// The foot [i] is at the share [s] of its step, [left] seconds before its end.
  void _swings(
    int i,
    double s,
    double left,
    double ahead,
    double wide,
    Ground on,
    double y,
  ) {
    final o = 3 * i;
    if (s < _aims) {
      _spot(i, math.max(0.0, left) + ahead, wide);
      _to
        ..[o] = _tx
        ..[o + 1] = on.under(_tx, y, _tz)
        ..[o + 2] = _tz;
    }
    final tx = _to[o], ty = _to[o + 1], tz = _to[o + 2];
    if (s >= 1) {
      _feet
        ..[o] = tx
        ..[o + 1] = ty
        ..[o + 2] = tz;
      return;
    }
    final e = s * s * (3 - 2 * s);
    final up = math.max(ty, _from[o + 1]) - _from[o + 1];
    // Up at first, thus the foot gets over an edge.
    final h = ty >= _from[o + 1] ? 1 - (1 - s) * (1 - s) : s * s;
    _feet
      ..[o] = _from[o] + (tx - _from[o]) * e
      ..[o + 1] =
          _from[o + 1] +
          (ty - _from[o + 1]) * h +
          (values.lift * _size + up * 0.3) * libm.sin(math.pi * s)
      ..[o + 2] = _from[o + 2] + (tz - _from[o + 2]) * e;
  }

  /// The feet in the air, as seen from the root joint. They reach ahead in a leap
  /// and down before its end. On the back they are drawn in and tremble.
  void _hangs(double dt, bool onBack, double rises, double time) {
    final share = 1 - libm.exp(-dt / (onBack ? 0.09 : 0.07));
    final down = clampDouble(0.5 - rises * 0.18, 0, 1);
    for (var i = 0; i < count; i++) {
      final o = 3 * i, hx = _homes[o], hz = _homes[o + 2];
      double x, y, z;
      if (onBack) {
        final t = time * 13 + i * 1.9;
        x = hx * 0.58 + 0.05 * libm.sin(t);
        y = -0.42 + 0.06 * libm.sin(t * 1.3 + 1);
        z = hz * 0.62 + 0.05 * libm.cos(t);
      } else {
        final front = hz > 0;
        // The first two reach for their goal, and the last ones trail.
        x = hx * (front ? 0.95 - 0.2 * down : 0.62);
        y = front ? 0.12 - 0.5 * down : -0.46 + 0.06 * down;
        z = front ? hz * 0.9 + 0.1 : hz * (1.15 - 0.15 * down);
      }
      _own
        ..[o] += (x - _own[o]) * share
        ..[o + 1] += (y - _own[o + 1]) * share
        ..[o + 2] += (z - _own[o + 2]) * share;
    }
  }

  /// The feet go up a wall that is under the belly. Those of one group hold it
  /// while the others reach on.
  void _goesUp(double dt) {
    const reach = 0.2;
    final was = _cycle;
    // The feet on the wall fall back as fast as the body rises.
    _cycle += dt * Climb.speed / (4 * reach * _size);
    if ((was * 2).floorToDouble() != (_cycle * 2).floorToDouble()) {
      stepped = true;
    }
    _cycle -= _cycle.floorToDouble();
    final share = 1 - libm.exp(-dt / 0.04);
    for (var i = 0; i < count; i++) {
      final o = 3 * i, at = _cycle + 0.5 * _groupOf[i];
      final part = at - at.floorToDouble(), holds = part < 0.5;
      final u = holds ? part * 2 : part * 2 - 1;
      final along = holds ? 1 - 2 * u : 2 * u - 1;
      final x = _homes[o] * 0.8, z = _homes[o + 2] * 0.75 + reach * along;
      final y = -0.3 + (holds ? 0.0 : values.lift * libm.sin(math.pi * u));
      _own
        ..[o] += (x - _own[o]) * share
        ..[o + 1] += (y - _own[o + 1]) * share
        ..[o + 2] += (z - _own[o + 2]) * share;
    }
  }

  /// The free feet come to the ground under them.
  void _lands(Ground on, double y) {
    _free = false;
    _steps[0] = _steps[1] = -1;
    final sn = libm.sin(_yaw), cs = libm.cos(_yaw);
    for (var i = 0; i < count; i++) {
      final o = 3 * i;
      _root.rotate(_own[o], _own[o + 1], _own[o + 2]);
      final wx = _x + (_root.vx * cs + _root.vz * sn) * _size;
      final wz = _z + (_root.vz * cs - _root.vx * sn) * _size;
      final wy = _y + (_high - _foot + _root.vy) * _size,
          under = on.under(wx, y, wz);
      _feet
        ..[o] = wx
        ..[o + 1] = under
        ..[o + 2] = wz;
      _hang[i] = math.max(0.0, wy - under);
    }
  }

  /// Writes the rotations of [joints] into [out] for an agent at [x], [y], [z]
  /// that stands along [yaw], is [size] times as large as its model and has its
  /// root joint turned by [root], over a ground at the height [ground]. The head and the tail turn beside that.
  void solve(
    Float64List out,
    double x,
    double y,
    double z,
    double ground,
    double yaw,
    double size,
    Turn root,
    double headYaw,
    double headPitch,
    double tailYaw,
    double tailPitch,
  ) {
    out.setAll(0, _still);
    _x = x;
    _y = y;
    _z = z;
    _yaw = yaw;
    _size = size;
    _root.setFrom(root);
    _give(out, 0, root);
    _bends(headYaw, headPitch);
    _give(out, 1, _a..setProduct(_a, _head));
    _bends(tailYaw, tailPitch);
    _give(out, 2, _a..setProduct(_a, _tail));
    final sn = libm.sin(yaw), cs = libm.cos(yaw);
    for (var i = 0; i < count; i++) {
      final o = 3 * i;
      if (!_free) {
        final wx = (_feet[o] - x) / size, wz = (_feet[o + 2] - z) / size;
        final wy = (_feet[o + 1] + _hang[i] - y) / size - _high + _foot;
        // From the root joint.
        _c
          ..put(-root.x, -root.y, -root.z, root.w)
          ..rotate(wx * cs - wz * sn, wy, wx * sn + wz * cs);
        _own
          ..[o] = _c.vx
          ..[o + 1] = _c.vy
          ..[o + 2] = _c.vz;
      } else {
        _stopsAt(o, (ground - y) / size - _high + _foot);
      }
      _leg(out, i);
    }
  }

  /// Keeps the free foot at [o] over the height [least] from the root joint.
  void _stopsAt(int o, double least) {
    _root.rotate(_own[o], _own[o + 1], _own[o + 2]);
    if (_root.vy >= least) return;
    _c
      ..put(-_root.x, -_root.y, -_root.z, _root.w)
      ..rotate(_root.vx, least, _root.vz);
    _own
      ..[o] = _c.vx
      ..[o + 1] = _c.vy
      ..[o + 2] = _c.vz;
  }

  void _bends(double yaw, double pitch) {
    _b.put(libm.sin(pitch / 2), 0, 0, libm.cos(pitch / 2));
    _a
      ..setYaw(yaw)
      ..setProduct(_a, _b);
  }

  /// Bends the leg [i] to its foot. The knee is over the line to it.
  void _leg(Float64List out, int i) {
    final o = 3 * i, a = _lengths[2 * i], b = _lengths[2 * i + 1];
    final dx = _own[o] - _hips[o], dy = _own[o + 1] - _hips[o + 1];
    final dz = _own[o + 2] - _hips[o + 2];
    final flat = rootOf(dx * dx + dz * dz);
    final d = clampDouble(
      rootOf(flat * flat + dy * dy),
      sizeOf(a - b) + 0.05,
      (a + b) * 0.998,
    );
    final ux = flat < 1e-4 ? 0.0 : dx / flat,
        uz = flat < 1e-4 ? 1.0 : dz / flat;
    final to = libm.atan2(dy, flat);
    // The angles at the hip and to the lower part.
    final hip = libm.acos(
      clampDouble((a * a + d * d - b * b) / (2 * a * d), -1, 1),
    );
    final up = to + hip, h = libm.cos(up), kx = a * h, ky = a * libm.sin(up);
    final fx = d * libm.cos(to) - kx, fy = d * libm.sin(to) - ky;
    final f = 1 / rootOf(fx * fx + fy * fy);
    _part(_a, h, libm.sin(up), ux, uz, _rolls[2 * i]);
    _part(_b, fx * f, fy * f, ux, uz, _rolls[2 * i + 1]);
    final at = _first + 3 * i;
    _give(out, at, _d..setWithin(_sides[i], _a));
    _give(out, at + 1, _d..setWithin(_a, _b));
  }

  /// Sets [to] to the turn of a part that goes by [h] along [ux], [uz] and by [y]
  /// up, with its own [roll]. It keeps its side as it goes over the height.
  void _part(Turn to, double h, double y, double ux, double uz, Turn roll) {
    final yaw = libm.atan2(ux, uz) / 2, pitch = libm.atan2(-y, h) / 2;
    final sy = libm.sin(yaw), cy = libm.cos(yaw);
    final sp = libm.sin(pitch), cp = libm.cos(pitch);
    to
      ..put(sp * cy, cp * sy, -sp * sy, cp * cy)
      ..setProduct(to, roll);
  }

  static void _give(Float64List out, int i, Turn q) => out
    ..[4 * i] = q.x
    ..[4 * i + 1] = q.y
    ..[4 * i + 2] = q.z
    ..[4 * i + 3] = q.w;

  // alloc-cold: a snapshot
  /// The state of the feet, for [takeState].
  List<double> get state => [
    ..._feet,
    ..._from,
    ..._to,
    ..._own,
    ..._hang,
    ..._steps,
    _last + 0.0,
    _free ? 1 : 0,
    _cycle,
    // The next step goes by the last pose, and its sound is one frame late.
    stepped ? 1 : 0,
    ...[_x, _y, _z, _yaw, _size],
    ...[_root.x, _root.y, _root.z, _root.w],
  ];

  // alloc-cold: a restore
  void takeState(List<double> s) {
    if (s.length != 13 * count + 15) return;
    var at = 0;
    void take(Float64List to) {
      to.setRange(0, to.length, s, at);
      at += to.length;
    }

    [_feet, _from, _to, _own, _hang, _steps].forEach(take);
    _last = s[at].toInt();
    _free = s[at + 1] != 0;
    _cycle = s[at + 2];
    stepped = s[at + 3] != 0;
    _x = s[at + 4];
    _y = s[at + 5];
    _z = s[at + 6];
    _yaw = s[at + 7];
    _size = s[at + 8];
    _root.put(s[at + 9], s[at + 10], s[at + 11], s[at + 12]);
  }
}
