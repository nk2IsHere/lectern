// The camera that a developer flies through a scene. It holds the place and
// the direction. The player feeds it the keys, the mouse and the pad.
import 'dart:math' as math;

import 'package:mcsm_game/mcsm_game.dart' show CameraPose;

import '../../binding/camera.dart' show ViewCamera;
import '../launch/args.dart' show UsageError;

/// The way to go in a frame, each from -1 to 1.
typedef FreeMove = ({double right, double up, double forward});

/// A flying camera in the game's frame, where a camera looks along its +Z
/// with +Y up and +X to the left of the screen.
class FreeCam {
  double _x = 0, _y = 0, _z = 0;

  /// The direction in radians, from +Z to +X, which is to the left, and
  /// upwards.
  double _yaw = 0, _pitch = 0;

  /// Units of the game per second, about a block each.
  double speed = 6;
  static const _slowest = 0.5, _fastest = 80.0;

  /// The degrees that a logical pixel of the mouse turns.
  static const _degrees = 0.18;

  /// Degrees per second of a stick at its end.
  static const _stick = 110.0;

  /// Starts at the drawn camera [c] without its roll.
  void startAt(ViewCamera c) {
    // The view's camera is mirrored in z.
    final p = c.position, f = c.forward;
    _x = p.x;
    _y = p.y;
    _z = -p.z;
    _yaw = math.atan2(f.x, -f.z);
    _pitch = math.asin(f.y.clamp(-1.0, 1.0));
  }

  /// Turns by the way [dx], [dy] of the mouse.
  void drag(double dx, double dy) => _turn(dx * _degrees, -dy * _degrees);

  /// Turns by the stick at [x], [y] for [dt] seconds.
  void stick(double x, double y, double dt) =>
      _turn(x * _stick * dt, y * _stick * dt);

  /// Turns by degrees to the right and upwards.
  void _turn(double right, double pitch) {
    const radians = math.pi / 180, most = 89 * radians;
    _yaw = (_yaw - right * radians) % (2 * math.pi);
    _pitch = (_pitch + pitch * radians).clamp(-most, most);
  }

  /// Makes the camera faster for each step up of the wheel.
  void wheel(double steps) =>
      speed = (speed * math.pow(1.25, steps)).clamp(_slowest, _fastest);

  /// Moves by [way] for [dt] seconds, [fast] times as fast. Up is the
  /// world's.
  void move(FreeMove way, double dt, {double fast = 1}) {
    final d = speed * fast * dt;
    final flat = math.cos(_pitch);
    final sy = math.sin(_yaw), cy = math.cos(_yaw);
    _x += d * (way.forward * flat * sy - way.right * cy);
    _y += d * (way.forward * math.sin(_pitch) + way.up);
    _z += d * (way.forward * flat * cy + way.right * sy);
  }

  /// The place as `x y z` and the rotation as `x y z w`. The last number, the
  /// field of view, stays the game's.
  CameraPose get pose {
    final a = _yaw / 2, b = -_pitch / 2;
    final sa = math.sin(a), ca = math.cos(a);
    final sb = math.sin(b), cb = math.cos(b);
    // The turn about the world's Y after the one about the own X.
    return CameraPose.fromList([
      _x,
      _y,
      _z,
      ca * sb,
      sa * cb,
      -sa * sb,
      ca * cb,
      0,
    ]);
  }
}

/// Reads the value of `--free-camera`, the place `x,y,z` and the rotation
/// `x,y,z,w` in the game's frame as a report of the free camera has them.
List<double>? freeCameraOf(String? value) {
  if (value == null) return null;
  final n = [for (final v in value.split(',')) ?double.tryParse(v.trim())];
  if (n.length != 7) {
    throw UsageError('--free-camera wants x,y,z,qx,qy,qz,qw');
  }
  return [...n, 0];
}
