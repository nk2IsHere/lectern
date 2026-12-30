import 'dart:math' as math;
import 'dart:typed_data';

import '../camera/follow_camera.dart' show CameraRoom;
import 'walk_triangles.dart';

/// The room that the walk boxes of a place give a camera. A camera can go
/// [margin] units past the boxes, as the walls and the things of a place stand
/// behind their edge.
final class WalkRoom implements CameraRoom {
  WalkRoom(this.boxes, {this.margin = 1});
  final FlatPlaces boxes;
  final double margin;

  final _at = Float64List(3);

  /// The step along the way in units.
  static const _step = 0.35;

  @override
  double free(
    double ax,
    double ay,
    double az,
    double bx,
    double by,
    double bz,
  ) {
    final dx = bx - ax, dy = by - ay, dz = bz - az;
    // alloc: one instruction in the compiled code, no box
    final way = math.sqrt(dx * dx + dz * dz);
    if (way < 1e-3) return 1;
    var ok = 0.0, at = 0.0;
    while (at < way) {
      at = math.min(way, at + _step);
      final k = at / way;
      final off = boxes.nearestFlat(ax + dx * k, ay + dy * k, az + dz * k, _at);
      if (off > margin) {
        // Between the last free place and this one.
        var lo = ok, hi = k;
        for (var i = 0; i < 6; i++) {
          final mid = (lo + hi) / 2;
          boxes.nearestFlat(ax + dx * mid, ay, az + dz * mid, _at) > margin
              ? hi = mid
              : lo = mid;
        }
        return lo;
      }
      ok = k;
      // The way over the rest of the margin is free in each direction.
      at += math.max<double>(0, margin - off - _step);
    }
    return 1;
  }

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
