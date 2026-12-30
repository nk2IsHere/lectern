import 'dart:typed_data';

/// Finds the cuts of the shown camera from frame to frame. A cut is a change
/// of the camera's agent, a move of more than [farthest] or a turn of more
/// than 60 degrees within one frame.
final class CameraCut {
  static const farthest = 4.0;
  static const _leastDot = 0.5;

  String? _agent;

  /// The place of the last camera and the direction in which it looks.
  // alloc: once per view
  final place = Float64List(6);
  String? get agent => _agent;

  /// Returns true when the view of the camera [agent] at [p], turned by the
  /// quaternion [r], does not continue the one of the last call.
  bool nextTurned(String agent, List<double> p, List<double> r) {
    final x = r[0], y = r[1], z = r[2], w = r[3];
    // The forward axis, the rotation of (0, 0, 1).
    final fx = 2 * (x * z + w * y);
    final fy = 2 * (y * z - w * x);
    final fz = 1 - 2 * (x * x + y * y);
    return nextAt(agent, p[0], p[1], p[2], fx, fy, fz);
  }

  /// The same for a camera [agent] at `x y z` that looks along `fx fy fz`.
  bool nextAt(
    String agent,
    double x,
    double y,
    double z,
    double fx,
    double fy,
    double fz,
  ) {
    final was = place;
    final dx = x - was[0], dy = y - was[1], dz = z - was[2];
    final cut =
        agent != _agent ||
        dx * dx + dy * dy + dz * dz > farthest * farthest ||
        fx * was[3] + fy * was[4] + fz * was[5] < _leastDot;
    _agent = agent;
    was
      ..[0] = x
      ..[1] = y
      ..[2] = z
      ..[3] = fx
      ..[4] = fy
      ..[5] = fz;
    return cut;
  }
}
