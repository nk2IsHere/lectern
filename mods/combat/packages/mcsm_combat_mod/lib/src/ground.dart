// The place of a fight, on which its bodies stand and between whose walls the
// camera goes.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';

/// The ground of a fight. Everything that the fight asks about its place goes
/// through it.
abstract interface class Ground implements CameraRoom {
  /// The place for a body nearest to ([x], [z]) near the height [y], into [out]
  /// as x, y, z. Returns the way to it, 0 on the ground and infinity in a place
  /// without any.
  double nearest(double x, double y, double z, Float64List out);

  /// Sets the place to which [way] leads.
  void lead(double x, double y, double z);

  /// The direction on the ground from ([x], [z]) to the place of [lead], around
  /// what is between them, into [out] as x and z of length 1. Returns the
  /// length of the way.
  double way(double x, double y, double z, Float64List out);
}

/// The ground that the walk boxes of a scene give. The way goes straight, as a
/// body slides along the edge of the boxes.
final class WalkGround implements Ground {
  WalkGround(this.boxes, {double margin = 1})
    : _room = WalkRoom(boxes, margin: margin);
  final WalkBoxes boxes;
  final WalkRoom _room;
  double _x = 0, _z = 0;

  @override
  double nearest(double x, double y, double z, Float64List out) =>
      boxes.nearestFlat(x, y, z, out);

  @override
  void lead(double x, double y, double z) {
    _x = x;
    _z = z;
  }

  @override
  double way(double x, double y, double z, Float64List out) {
    final dx = _x - x, dz = _z - z, d = math.sqrt(dx * dx + dz * dz);
    out
      ..[0] = d > 1e-6 ? dx / d : 0
      ..[1] = d > 1e-6 ? dz / d : 0;
    return d;
  }

  @override
  double free(
    double ax,
    double ay,
    double az,
    double bx,
    double by,
    double bz,
  ) => _room.free(ax, ay, az, bx, by, bz);
}

/// A place without edges, for a scene that has no walk boxes.
final class OpenGround implements Ground {
  double _x = 0, _z = 0;

  @override
  double nearest(double x, double y, double z, Float64List out) {
    out
      ..[0] = x
      ..[1] = y
      ..[2] = z;
    return 0;
  }

  @override
  void lead(double x, double y, double z) {
    _x = x;
    _z = z;
  }

  @override
  double way(double x, double y, double z, Float64List out) {
    final dx = _x - x, dz = _z - z, d = math.sqrt(dx * dx + dz * dz);
    out
      ..[0] = d > 1e-6 ? dx / d : 0
      ..[1] = d > 1e-6 ? dz / d : 0;
    return d;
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
}
