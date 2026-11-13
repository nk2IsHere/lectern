// S1's camera on the renderer (TtCamera, the renderer merge's M2) is the
// look's flutter_scene camera bit for bit: the agent's world mirrored,
// telltaleCamera's eye, target and up, PerspectiveCamera's view transform.
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_scene/scene.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_look/src/render/builder/tt_camera.dart';
import 'package:mcsm_slice_scene/mcsm_slice_scene.dart' show telltaleCamera;
import 'package:vector_math/vector_math.dart';

void main() {
  test('the view transform and eye equal the look camera\'s', () {
    final world = Float32List.fromList(
      Matrix4.compose(
        Vector3(3.25, 1.8, -7.5),
        Quaternion(0.12, -0.53, 0.07, 0.83)..normalize(),
        Vector3.all(1),
      ).storage,
    );
    const fov = 34.3, near = 0.25, far = 600.0;
    final ours = TtCamera(
      world,
      fovDegrees: fov,
      near: near,
      far: far,
      width: 1280,
      height: 720,
    );
    final t = telltaleCamera(TtCamera.mirrored(world), fieldOfView: fov);
    final look = PerspectiveCamera(
      position: t.eye,
      target: t.target,
      up: t.up,
      fovRadiansY: fov * math.pi / 240,
      fovNear: near,
      fovFar: far,
    );
    expect(ours.position.storage, look.position.storage);
    expect(
      ours.transform.storage,
      look.getViewTransform(const ui.Size(1280, 720)).storage,
    );
  });
}
