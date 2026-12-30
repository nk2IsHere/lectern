// The place of a fight, on which its bodies stand and between whose walls the
// camera goes.
import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:prismarine_math/clamp.dart';

import 'gait.dart' show rootOf;

/// The ground of a fight. Everything that the fight asks about its place goes
/// through it.
abstract interface class Ground implements CameraRoom {
  /// Moves a body with its feet at [x], [y], [z] by [dx] and [dz], along what
  /// is in its way. Writes the place of the feet as x, y, z and the height of
  /// the ground under them into [out]. A body in the air keeps its height, and
  /// one on the ground goes up and down small steps with it. Returns whether
  /// nothing stopped it.
  bool step(
    double x,
    double y,
    double z,
    double dx,
    double dz,
    Float64List out,
  );

  /// The height of the ground for a foot at [x], [z] near the height [y], up to
  /// that of a block over it.
  double under(double x, double y, double z);

  /// The height of the first surface over [y] at [x], [z] on which a low body can
  /// stand, up to [up] higher, on a block that the player put there. Infinity
  /// without one, as the walls of the scene are the edge of the fight.
  double edge(double x, double y, double z, double up);

  /// The share of the way from a to b that is free for a small thing, 1 without
  /// anything in the way.
  double flight(
    double ax,
    double ay,
    double az,
    double bx,
    double by,
    double bz,
  );

  /// The free height over the feet of a body at [x], [y], [z], as far as it
  /// matters for a jump.
  double headroom(double x, double y, double z);

  /// The place to stand nearest to [x], [z] near the height [y], from which a
  /// way leads to the place of [lead], into [out] as x, y, z. Returns how far
  /// away it is, infinity without one.
  double nearest(double x, double y, double z, Float64List out);

  /// Sets the place to which [way] leads. The fight calls it in each frame.
  void lead(double x, double y, double z);

  /// The direction on the ground from [x], [y], [z] to the place of [lead],
  /// around what is between them, into [out] as x and z of length 1 and the
  /// height of a block to jump on, or 0. Returns the length of the way.
  double way(double x, double y, double z, Float64List out);

  /// The same ground with a [lead] of its own.
  Ground twin();
}

/// The height above the ground up to which a body stands on it.
const standing = 0.05;

/// The share of a way that ends on the height [floor].
double _over(double ay, double by, double floor) =>
    by >= floor || ay <= by ? 1 : clampDouble((ay - floor) / (ay - by), 0, 1);

/// The straight way to a goal, for a ground without one of its own.
base mixin StraightWay {
  double _x = 0, _z = 0;

  void lead(double x, double y, double z) {
    _x = x;
    _z = z;
  }

  double way(double x, double y, double z, Float64List out) {
    final dx = _x - x, dz = _z - z, d = rootOf(dx * dx + dz * dz);
    out
      ..[0] = d > 1e-6 ? dx / d : 0
      ..[1] = d > 1e-6 ? dz / d : 0
      ..[2] = 0;
    return d;
  }
}

/// The ground that the walk boxes of a scene give. The way goes straight, as a
/// body slides along the edge of the boxes.
final class WalkGround with StraightWay implements Ground {
  WalkGround(this.boxes, {this.margin = 1})
    : _room = WalkRoom(boxes, margin: margin);
  final double margin;
  final WalkBoxes boxes;
  final WalkRoom _room;

  // alloc-cold: once per target
  @override
  Ground twin() => WalkGround(boxes, margin: margin);

  @override
  bool step(
    double x,
    double y,
    double z,
    double dx,
    double dz,
    Float64List out,
  ) {
    final off = boxes.nearestFlat(x + dx, y, z + dz, out);
    if (!off.isFinite) {
      out
        ..[0] = x
        ..[1] = y
        ..[2] = z;
    }
    out[3] = out[1];
    if (y > out[3] + standing) out[1] = y;
    return off == 0;
  }

  final _under = Float64List(4);

  @override
  double edge(double x, double y, double z, double up) => double.infinity;

  @override
  double under(double x, double y, double z) =>
      boxes.nearestFlat(x, y, z, _under) < 1 ? _under[1] : y;

  @override
  double flight(
    double ax,
    double ay,
    double az,
    double bx,
    double by,
    double bz,
  ) {
    final off = boxes.nearestFlat(bx, by, bz, _under);
    return off.isFinite ? _over(ay, by, _under[1]) : 1;
  }

  @override
  double headroom(double x, double y, double z) => double.infinity;

  @override
  double nearest(double x, double y, double z, Float64List out) =>
      boxes.nearestFlat(x, y, z, out);

  @override
  double free(
    double ax,
    double ay,
    double az,
    double bx,
    double by,
    double bz,
  ) => _room.free(ax, ay, az, bx, by, bz);

  @override
  double clear(
    double ax,
    double ay,
    double az,
    double bx,
    double by,
    double bz,
  ) => 1;

  @override
  bool veiled(
    double ax,
    double ay,
    double az,
    double bx,
    double by,
    double bz,
  ) => false;
}

/// A flat place without edges, for a scene that has no walk boxes.
final class OpenGround with StraightWay implements Ground {
  OpenGround([this.height = 0]);
  final double height;

  // alloc-cold: once per target
  @override
  Ground twin() => OpenGround(height);

  @override
  bool step(
    double x,
    double y,
    double z,
    double dx,
    double dz,
    Float64List out,
  ) {
    out
      ..[0] = x + dx
      ..[1] = y > height + standing ? y : height
      ..[2] = z + dz
      ..[3] = height;
    return true;
  }

  @override
  double under(double x, double y, double z) => height;

  @override
  double edge(double x, double y, double z, double up) => double.infinity;

  @override
  double flight(
    double ax,
    double ay,
    double az,
    double bx,
    double by,
    double bz,
  ) => _over(ay, by, height);

  @override
  double headroom(double x, double y, double z) => double.infinity;

  @override
  double nearest(double x, double y, double z, Float64List out) {
    out
      ..[0] = x
      ..[1] = height
      ..[2] = z;
    return 0;
  }

  @override
  double free(
    double ax,
    double ay,
    double az,
    double bx,
    double by,
    double bz,
  ) => 1;

  @override
  double clear(
    double ax,
    double ay,
    double az,
    double bx,
    double by,
    double bz,
  ) => 1;

  @override
  bool veiled(
    double ax,
    double ay,
    double az,
    double bx,
    double by,
    double bz,
  ) => false;
}
