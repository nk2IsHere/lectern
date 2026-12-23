import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_game/mcsm_game.dart' show CameraPose;
import 'package:mcsm_player/src/app/debug/free_cam.dart';
import 'package:mcsm_player/src/binding/camera.dart';
import 'package:vector_math/vector_math.dart';

/// The direction in which a camera with [p] looks, in the game's frame.
/// vector_math turns a vector by the inverse of its quaternion.
Vector3 _looks(CameraPose p) =>
    Quaternion(p[3], p[4], p[5], p[6]).conjugated().rotated(Vector3(0, 0, 1));

void _near(Vector3 a, Vector3 b) =>
    expect((a - b).length, lessThan(1e-4), reason: '$a is not $b');

/// A drawn camera at [at] that looks to [to], both in the game's frame.
ViewCamera _camera(Vector3 at, Vector3 to) => ViewCamera(
  position: Vector3(at.x, at.y, -at.z),
  target: Vector3(to.x, to.y, -to.z),
  up: Vector3(0, 1, 0),
  fovRadiansY: 1,
  near: 0.25,
  far: 600,
);

void main() {
  test('it starts at the drawn camera', () {
    final at = Vector3(3, 2, -7), to = Vector3(5, 1, 4);
    final p = (FreeCam()..startAt(_camera(at, to))).pose;
    _near(Vector3(p[0], p[1], p[2]), at);
    _near(_looks(p), (to - at).normalized());
  });

  test('it moves where it looks and to its right', () {
    final cam = FreeCam()
      ..startAt(_camera(Vector3.zero(), Vector3(0, 0, 1)))
      ..speed = 2
      ..move((right: 0, up: 0, forward: 1), 0.5);
    _near(Vector3(cam.pose[0], cam.pose[1], cam.pose[2]), Vector3(0, 0, 1));
    // +X is to the left of a camera that looks along +Z, as
    // camera_shift_test.dart of mcsm_game measures on the screen.
    cam.move((right: 1, up: 0, forward: 0), 0.5);
    _near(Vector3(cam.pose[0], cam.pose[1], cam.pose[2]), Vector3(-1, 0, 1));
    cam.drag(90 / 0.18, 0);
    _near(_looks(cam.pose), Vector3(-1, 0, 0));
    cam.move((right: 0, up: 1, forward: 1), 0.5);
    _near(Vector3(cam.pose[0], cam.pose[1], cam.pose[2]), Vector3(-2, 1, 1));
  });

  test('a drag up looks up and stops short of the pole', () {
    final cam = FreeCam()
      ..startAt(_camera(Vector3.zero(), Vector3(0, 0, 1)))
      ..drag(0, -100);
    expect(_looks(cam.pose).y, closeTo(math.sin(18 * math.pi / 180), 1e-4));
    cam.drag(0, -10000);
    expect(_looks(cam.pose).y, lessThan(1));
    expect(_looks(cam.pose).z, greaterThan(0));
  });

  test('the wheel keeps the speed within its range', () {
    final cam = FreeCam()..wheel(100);
    final most = cam.speed;
    cam.wheel(-200);
    expect(cam.speed, lessThan(1));
    expect(most, greaterThan(20));
  });
}
