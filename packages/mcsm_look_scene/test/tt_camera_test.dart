// S1's camera on the renderer (TtCamera, the renderer merge's M2) is the
// old look's camera bit for bit: the agent's world mirrored, telltaleCamera's
// eye, target and up, and the view transform of flutter_scene 0.24.3's
// PerspectiveCamera (camera.dart: _matrix4Perspective × _matrix4LookAt, the
// tangent from prismarine_math), kept here as the reference.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_look/src/render/builder/tt_camera.dart';
import 'package:mcsm_slice_scene/mcsm_slice_scene.dart' show telltaleCamera;
import 'package:prismarine_math/libm.dart' as libm;
import 'package:vector_math/vector_math.dart';

Matrix4 _lookAt(Vector3 position, Vector3 target, Vector3 up) {
  final forward = (target - position).normalized();
  final right = up.cross(forward).normalized();
  final u = forward.cross(right).normalized();
  return Matrix4(
    right.x,
    u.x,
    forward.x,
    0.0,
    right.y,
    u.y,
    forward.y,
    0.0,
    right.z,
    u.z,
    forward.z,
    0.0,
    -right.dot(position),
    -u.dot(position),
    -forward.dot(position),
    1.0,
  );
}

Matrix4 _perspective(double fovY, double aspect, double near, double far) {
  final height = libm.tan(fovY * 0.5);
  final width = height * aspect;
  return Matrix4(
    1.0 / width,
    0.0,
    0.0,
    0.0,
    0.0,
    1.0 / height,
    0.0,
    0.0,
    0.0,
    0.0,
    far / (far - near),
    1.0,
    0.0,
    0.0,
    -(far * near) / (far - near),
    0.0,
  );
}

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
    final look =
        _perspective(fov * math.pi / 240, 1280 / 720, near, far) *
        _lookAt(t.eye, t.target, t.up);
    expect(ours.position.storage, t.eye.storage);
    expect(ours.transform.storage, (look as Matrix4).storage);
  });
}
