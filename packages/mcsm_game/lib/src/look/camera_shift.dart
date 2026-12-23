// The drawn camera moved away from the game's by a mod: an offset in the
// camera's own frame and an eased way over a cut (docs/areas/player.md,
// "Player scripts"). The sim keeps the game's camera.
import 'dart:math' as math;
import 'dart:typed_data';

/// The course of an eased cut from 0 to 1.
enum CameraCurve {
  /// Even.
  linear,

  /// Slow at both ends.
  smooth,

  /// Fast at the start and slow at the end.
  out;

  double at(double t) => switch (this) {
    linear => t,
    smooth => t * t * (3 - 2 * t),
    out => 1 - (1 - t) * (1 - t) * (1 - t),
  };
}

/// The offset and the easing that a mod asks for, with [aiming] while the
/// game aims with its camera and none of it may show.
final class CameraShift {
  const CameraShift({
    this.right = 0,
    this.up = 0,
    this.forward = 0,
    this.yaw = 0,
    this.pitch = 0,
    this.roll = 0,
    this.fov = 0,
    this.easeSeconds = 0,
    this.curve = CameraCurve.smooth,
    this.distance = 0,
    this.angle = 0,
    this.aiming = false,
    this.free,
  });

  /// The offset in the game's units.
  final double right, up, forward;

  /// Degrees to the right, upwards and clockwise.
  final double yaw, pitch, roll;

  /// Degrees added to the camera's field of view.
  final double fov;

  /// The length of an eased cut, 0 for none.
  final double easeSeconds;
  final CameraCurve curve;

  /// The largest distance in the game's units and the largest turn in
  /// degrees of a cut that is eased.
  final double distance, angle;
  final bool aiming;

  /// The place and the rotation of a camera that a developer flies, in the
  /// place of the game's and of everything above. The field of view stays the
  /// game's.
  final CameraPose? free;

  /// The drawn camera is the game's own.
  bool get isNone =>
      free == null &&
      easeSeconds <= 0 &&
      right == 0 &&
      up == 0 &&
      forward == 0 &&
      yaw == 0 &&
      pitch == 0 &&
      roll == 0 &&
      fov == 0;

  CameraShift aimed(bool on) => CameraShift(
    right: right,
    up: up,
    forward: forward,
    yaw: yaw,
    pitch: pitch,
    roll: roll,
    fov: fov,
    easeSeconds: easeSeconds,
    curve: curve,
    distance: distance,
    angle: angle,
    aiming: on,
    free: free,
  );
}

/// A camera's place as `x y z`, its rotation as `x y z w` and its field of
/// view in the game's degrees, in one list.
typedef CameraPose = Float64List;

/// Moves the camera of each built frame as a [CameraShift] asks. It runs on
/// the isolate that builds the frames, whose last frame an eased cut starts
/// from.
final class CameraMover {
  /// The seconds in which the offset goes back as the game starts to aim, and
  /// comes again after it.
  static const _back = 0.2;

  /// The distance and the turn within a frame that are a cut of the camera of
  /// a cutscene, which one chore moves from shot to shot.
  static const _jump = 1.0, _jumpAngle = 15.0;

  String? _camera, _scene;

  /// The pose drawn last without the offset, and the one from which the way
  /// goes on.
  // alloc: once per frame source
  final _drawn = CameraPose(8), _from = CameraPose(8);

  /// The game's own pose of the last frame.
  // alloc: once per frame source
  final _game = CameraPose(8);

  /// The time on the way, or null without one.
  double? _time;
  double _length = 0;

  /// The share of the offset that shows.
  double _share = 1;

  /// Forgets the last frame, such as while no shift is asked for.
  void reset() {
    _camera = null;
    _time = null;
    _share = 1;
  }

  /// Moves [pose], the game's [camera] in [scene], for a frame that is [step]
  /// seconds after the last one.
  void move(
    CameraPose pose,
    CameraShift s, {
    required String camera,
    required String? scene,
    required double step,
  }) {
    if (s.free case final own?) {
      for (var i = 0; i < 7; i++) {
        pose[i] = own[i];
      }
      return reset();
    }
    if (_camera == null || scene != _scene) {
      _time = null;
      // A new scene starts where the offset belongs.
      _share = s.aiming ? 0 : 1;
    } else {
      final to = s.aiming ? 0.0 : 1.0, by = step / _back;
      _share = _share < to
          ? math.min(to, _share + by)
          : math.max(to, _share - by);
      if (_time case final t?) _time = t + step;
      if (camera != _camera || !_within(_game, pose, _jump, _jumpAngle)) {
        _cut(pose, s);
      }
    }
    _camera = camera;
    _scene = scene;
    _game.setAll(0, pose);
    if (_time case final t?) {
      final left = t >= _length ? 0.0 : 1 - s.curve.at(t / _length);
      if (left == 0 || s.easeSeconds <= 0) {
        _time = null;
      } else {
        _blend(_from, pose, 1 - left * _share, pose);
      }
    }
    _drawn.setAll(0, pose);
    if (_share > 0) _offset(pose, s, _share);
  }

  void _cut(CameraPose to, CameraShift s) {
    if (s.aiming ||
        s.easeSeconds <= 0 ||
        !_within(_drawn, to, s.distance, s.angle)) {
      _time = null;
      return;
    }
    _from.setAll(0, _drawn);
    _time = 0;
    _length = s.easeSeconds;
  }

  /// [a] and [b] are at most [distance] and [angle] degrees apart.
  static bool _within(
    CameraPose a,
    CameraPose b,
    double distance,
    double angle,
  ) {
    final x = a[0] - b[0], y = a[1] - b[1], z = a[2] - b[2];
    if (x * x + y * y + z * z > distance * distance) return false;
    final d = (a[3] * b[3] + a[4] * b[4] + a[5] * b[5] + a[6] * b[6]).abs();
    return 2 * math.acos(math.min(1.0, d)) * 180 / math.pi <= angle;
  }

  /// The pose at the share [t] of the way from [a] to [b] into [out].
  static void _blend(CameraPose a, CameraPose b, double t, CameraPose out) {
    // The rotations go the short way at an even speed.
    var d = a[3] * b[3] + a[4] * b[4] + a[5] * b[5] + a[6] * b[6];
    final sign = d < 0 ? -1.0 : 1.0;
    d = math.min(1.0, d.abs());
    var u = 1 - t, v = t;
    final angle = math.acos(d), sin = math.sin(angle);
    if (sin > 1e-4) {
      u = math.sin((1 - t) * angle) / sin;
      v = math.sin(t * angle) / sin;
    }
    var n = 0.0;
    for (var i = 3; i < 7; i++) {
      out[i] = sign * u * a[i] + v * b[i];
      n += out[i] * out[i];
    }
    n = 1 / math.sqrt(n);
    for (var i = 3; i < 7; i++) {
      out[i] *= n;
    }
    for (var i = 0; i < 8; i++) {
      if (i < 3 || i == 7) out[i] = a[i] + (b[i] - a[i]) * t;
    }
  }

  /// Adds the share [k] of the offset of [s] in the frame of [p]. A camera
  /// looks along its +Z with +Y up and +X to the left of the screen.
  static void _offset(CameraPose p, CameraShift s, double k) {
    final x = p[3], y = p[4], z = p[5], w = p[6];
    final vx = -s.right * k, vy = s.up * k, vz = s.forward * k;
    final tx = 2 * (y * vz - z * vy);
    final ty = 2 * (z * vx - x * vz);
    final tz = 2 * (x * vy - y * vx);
    p[0] += vx + w * tx + y * tz - z * ty;
    p[1] += vy + w * ty + z * tx - x * tz;
    p[2] += vz + w * tz + x * ty - y * tx;
    _turn(p, 1, -s.yaw * k);
    _turn(p, 0, -s.pitch * k);
    _turn(p, 2, s.roll * k);
    p[7] = (p[7] + s.fov * k).clamp(_minFov, _maxFov);
  }

  /// The field of view that an offset can reach, in the game's degrees. The
  /// drawn vertical angle is three quarters of it.
  static const _minFov = 5.0, _maxFov = 170.0;

  /// Turns [p] by [degrees] about its own [axis], 0 for X to 2 for Z.
  static void _turn(CameraPose p, int axis, double degrees) {
    if (degrees == 0) return;
    final half = degrees * math.pi / 360;
    final c = math.cos(half), s = math.sin(half);
    final x = p[3], y = p[4], z = p[5], w = p[6];
    switch (axis) {
      case 0:
        p[3] = x * c + w * s;
        p[4] = y * c + z * s;
        p[5] = z * c - y * s;
        p[6] = w * c - x * s;
      case 1:
        p[3] = x * c - z * s;
        p[4] = y * c + w * s;
        p[5] = z * c + x * s;
        p[6] = w * c - y * s;
      default:
        p[3] = x * c + y * s;
        p[4] = y * c - x * s;
        p[5] = z * c + w * s;
        p[6] = w * c - z * s;
    }
  }
}
