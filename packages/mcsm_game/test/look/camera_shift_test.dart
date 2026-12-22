import 'dart:math' as math;

import 'package:mcsm_game/src/look/camera_shift.dart';
import 'package:test/test.dart';

/// The drawn camera's offset and its eased cuts.
void main() {
  CameraPose pose(double x, {double z = 0, double yaw = 0, double fov = 60}) {
    final h = yaw * math.pi / 360;
    return CameraPose.fromList([x, 0, z, 0, math.sin(h), 0, math.cos(h), fov]);
  }

  late CameraMover m;
  setUp(() => m = CameraMover());

  /// The place of a frame of [camera] at [p] after a step of 0.1 seconds.
  CameraPose draw(
    String camera,
    CameraPose p,
    CameraShift s, {
    String scene = 'a',
    double step = 0.1,
  }) {
    m.move(p, s, camera: camera, scene: scene, step: step);
    return p;
  }

  Matcher near(List<double> v) =>
      pairwiseCompare<double, double>(v, (a, b) => (a - b).abs() < 1e-9, 'is');

  const ease = CameraShift(
    easeSeconds: 0.4,
    curve: CameraCurve.linear,
    distance: 5,
    angle: 90,
  );

  test('no offset and no cut leave the pose as it is', () {
    for (final x in [1.0, 2.0]) {
      expect(draw('one', pose(x, yaw: 30), ease), near(pose(x, yaw: 30)));
    }
  });

  test('an offset moves in the frame of the camera', () {
    // The camera looks along +X, thus its right is -Z.
    final p = draw(
      'one',
      pose(1, yaw: 90),
      const CameraShift(right: 2, up: 3, forward: 4, fov: 10),
    );
    expect(p, near(pose(5, z: -2, yaw: 90, fov: 70)..[1] = 3));
  });

  test('yaw turns right, pitch looks up and roll is clockwise', () {
    List<double> turned(CameraShift s, double x, double y, double z) {
      final p = draw('one', pose(0), s);
      m.reset();
      final [qx, qy, qz, qw] = p.sublist(3, 7);
      final tx = 2 * (qy * z - qz * y);
      final ty = 2 * (qz * x - qx * z);
      final tz = 2 * (qx * y - qy * x);
      return [
        x + qw * tx + qy * tz - qz * ty,
        y + qw * ty + qz * tx - qx * tz,
        z + qw * tz + qx * ty - qy * tx,
      ];
    }

    expect(turned(const CameraShift(yaw: 90), 0, 0, 1), near([1, 0, 0]));
    expect(turned(const CameraShift(pitch: 90), 0, 0, 1), near([0, 1, 0]));
    expect(turned(const CameraShift(roll: 90), 0, 1, 0), near([1, 0, 0]));
  });

  test('a cut to a near camera is eased from the frame before', () {
    draw('one', pose(0), ease);
    expect(draw('two', pose(4, yaw: 40), ease), near(pose(0)));
    expect(draw('two', pose(4, yaw: 40), ease), near(pose(1, yaw: 10)));
    // The camera that it goes to can move meanwhile.
    expect(draw('two', pose(4.8, yaw: 40), ease)[0], closeTo(2.4, 1e-9));
    draw('two', pose(4.8, yaw: 40), ease);
    expect(draw('two', pose(4.8, yaw: 40), ease), near(pose(4.8, yaw: 40)));
  });

  test('a cut on the way starts from the frame drawn last', () {
    draw('one', pose(0), ease);
    draw('two', pose(4), ease);
    expect(draw('two', pose(4), ease)[0], closeTo(1, 1e-9));
    expect(draw('three', pose(-3), ease)[0], closeTo(1, 1e-9));
    expect(draw('three', pose(-3), ease)[0], closeTo(0, 1e-9));
  });

  test('far cameras, large turns and other scenes cut hard', () {
    draw('one', pose(0), ease);
    expect(draw('two', pose(5.1), ease)[0], 5.1);
    draw('two', pose(5.1), ease);
    draw('two', pose(5.1), ease);
    expect(draw('one', pose(5.1, yaw: 91), ease), near(pose(5.1, yaw: 91)));
    expect(draw('two', pose(5), ease, scene: 'b')[0], 5);
  });

  test('a jump of the same camera is a cut, its own way is not', () {
    draw('one', pose(0), ease);
    expect(draw('one', pose(0.9), ease)[0], 0.9);
    expect(draw('one', pose(3), ease)[0], closeTo(0.9, 1e-9));
    // A jump on the way starts it again.
    draw('one', pose(3), ease);
    final at = draw('one', pose(3), ease)[0];
    expect(draw('one', pose(-1), ease)[0], closeTo(at, 1e-9));
  });

  test('aiming takes the offset and the easing back', () {
    const s = CameraShift(up: 2, easeSeconds: 1, distance: 9, angle: 90);
    draw('one', pose(0), s);
    draw('two', pose(4), s);
    final a = s.aimed(true);
    expect(draw('two', pose(4), a)[1], closeTo(1, 1e-9));
    expect(draw('two', pose(4), a), near(pose(4)));
    expect(draw('three', pose(0), a), near(pose(0)));
    expect(draw('three', pose(0), s)[1], closeTo(1, 1e-9));
    expect(draw('three', pose(0), s)[1], closeTo(2, 1e-9));
    // A scene that opens while the game aims shows no offset at once.
    expect(draw('one', pose(0), a, scene: 'b'), near(pose(0)));
  });

  test('a standing game keeps its place on the way', () {
    draw('one', pose(0), ease);
    draw('two', pose(4), ease);
    final half = draw('two', pose(4), ease);
    expect(draw('two', pose(4), ease, step: 0), near(half));
  });
}
