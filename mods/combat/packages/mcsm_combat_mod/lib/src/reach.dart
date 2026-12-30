// What a blade or an arm touches on its way.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart' show SkeletonData, symbolOf;
import 'package:prismarine_math/clamp.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'gait.dart' show rootOf, wrapAngle;

// alloc-cold: once per body
/// The hips of [sk] and the first and the last joint of [arm], as the skeleton
/// names them.
List<String> armJoints(SkeletonData sk, List<String> arm) {
  String? named(String n) {
    for (final j in sk.joints) {
      if (j.name == n || j.name == symbolOf(n)) return j.name;
    }
    return null;
  }

  return [
    sk.joints.first.name,
    if (arm.isNotEmpty) ...[?named(arm.first), ?named(arm.last)],
  ];
}

/// A straight line between two ends.
base class Line {
  double ax = 0, ay = 0, az = 0, bx = 0, by = 0, bz = 0;

  /// The share of the line at which it was nearest to the last body.
  double share = 0;

  void set(
    double fromX,
    double fromY,
    double fromZ,
    double toX,
    double toY,
    double toZ,
  ) {
    ax = fromX;
    ay = fromY;
    az = fromZ;
    bx = toX;
    by = toY;
    bz = toZ;
  }

  /// Whether it touches an upright body at [x], [y], [z] that is [radius] wide
  /// to each side and [height] high.
  bool touches(double x, double y, double z, double radius, double height) =>
      _between(x, y + radius, z, math.max(0.0, height - 2 * radius)) <=
      radius * radius;

  /// The square of the distance to an upright line of [length] from [x], [y],
  /// [z].
  double _between(double x, double y, double z, double length) {
    final dx = bx - ax, dy = by - ay, dz = bz - az;
    final rx = ax - x, ry = ay - y, rz = az - z;
    final a = dx * dx + dy * dy + dz * dz, e = length * length;
    final c = dx * rx + dy * ry + dz * rz;
    double s = 0, t = 0;
    if (e < 1e-9) {
      if (a > 1e-9) s = clampDouble(-c / a, 0, 1);
    } else if (a < 1e-9) {
      t = clampDouble(ry / length, 0, 1);
    } else {
      final b = dy * length, f = length * ry, denom = a * e - b * b;
      if (denom > 1e-9) s = clampDouble((b * f - c * e) / denom, 0, 1);
      t = (b * s + f) / e;
      if (t < 0 || t > 1) {
        t = clampDouble(t, 0, 1);
        s = clampDouble((b * t - c) / a, 0, 1);
      }
    }
    share = s;
    final ox = rx + dx * s, oy = ry + dy * s - length * t, oz = rz + dz * s;
    return ox * ox + oy * oy + oz * oz;
  }
}

/// A straight edge that a body moves, such as a blade. It is known once in each
/// frame, and between two frames it turns around the body, so that what it
/// touches does not depend on their number.
final class MovingEdge extends Line {
  /// The last two places. Each has the middle of the body as x and z, the two
  /// ends as the angle around it, the distance from it and the height, and the
  /// time.
  final _was = Float64List(9), _is = Float64List(9);
  int _known = 0;

  int _step = 0, _steps = -1;
  double _from = 0, _to = 0;

  void forget() {
    _known = 0;
    _steps = -1;
  }

  /// Notes the ends at [time] for a body at [x], [z].
  void move(
    double time,
    double x,
    double z,
    double ax,
    double ay,
    double az,
    double bx,
    double by,
    double bz,
  ) {
    _was.setAll(0, _is);
    final ux = ax - x, uz = az - z, vx = bx - x, vz = bz - z;
    _is
      ..[0] = x
      ..[1] = z
      ..[2] = libm.atan2(ux, uz)
      ..[3] = rootOf(ux * ux + uz * uz)
      ..[4] = ay
      ..[5] = libm.atan2(vx, vz)
      ..[6] = rootOf(vx * vx + vz * vz)
      ..[7] = by
      ..[8] = time;
    if (_known < 2) _known++;
  }

  /// The turn of the far end around the body since the last frame.
  double get turned => _known < 2 ? 0 : wrapAngle(_is[5] - _was[5]);

  /// The most that an end moves in one step.
  static const _stride = 0.1;

  /// Begins the way since the last frame between the times [from] and [to].
  /// False when it has no part in them.
  bool begin(double from, double to) {
    _steps = -1;
    if (_known < 2) return false;
    final t0 = _was[8], t1 = _is[8];
    if (t1 <= t0 || t1 < from || t0 >= to) return false;
    _from = clampDouble((from - t0) / (t1 - t0), 0, 1);
    _to = clampDouble((to - t0) / (t1 - t0), 0, 1);
    final turn =
        wrapAngle(_is[5] - _was[5]) * math.max<double>(_is[6], _was[6]);
    final out = _is[6] - _was[6], up = _is[7] - _was[7];
    final gx = _is[0] - _was[0], gz = _is[1] - _was[1];
    final way =
        rootOf(turn * turn + out * out + up * up) + rootOf(gx * gx + gz * gz);
    _steps = math.min(60, 1 + (way * (_to - _from) / _stride).ceil());
    _step = 0;
    return true;
  }

  double _at(int i, double k) => _was[i] + (_is[i] - _was[i]) * k;
  double _turned(int i, double k) => _was[i] + wrapAngle(_is[i] - _was[i]) * k;

  /// Sets the line to the next step. False after the last one.
  bool next() {
    if (_step > _steps) return false;
    final k = _from + (_to - _from) * _step / _steps;
    _step++;
    final x = _at(0, k), z = _at(1, k), a = _turned(2, k), b = _turned(5, k);
    final ra = _at(3, k), rb = _at(6, k);
    ax = x + libm.sin(a) * ra;
    az = z + libm.cos(a) * ra;
    ay = _at(4, k);
    bx = x + libm.sin(b) * rb;
    bz = z + libm.cos(b) * rb;
    by = _at(7, k);
    return true;
  }

  void snapWrite(SnapWriter w) => w
    ..doubles([..._was, ..._is])
    ..uint(_known);

  void snapRead(SnapReader r) {
    final d = r.doubles();
    _was.setRange(0, 9, d);
    _is.setRange(0, 9, d, 9);
    _known = r.uint();
    _steps = -1;
  }
}
