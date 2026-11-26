// S1's camera (MirroredCamera) is the exe camera maths S2's BufferCamera
// uses, in S1's mirrored frame: a mirrored point's clip position is the
// exe camera's for the point. It also agrees, to float rounding, with the
// old look's camera it replaced: the agent's world mirrored,
// telltaleCamera's eye, target and up, and flutter_scene 0.24.3's
// PerspectiveCamera (camera.dart: _matrix4Perspective × _matrix4LookAt).
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_look/src/render/buffers/camera_buffer.dart';
import 'package:mcsm_look/src/render/builder/mirrored_camera.dart';
import 'package:mcsm_look/src/render/exe_matrix.dart';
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
  final q = Quaternion(0.12, -0.53, 0.07, 0.83)..normalize();
  final p = Vector3(3.25, 1.8, -7.5);
  const fov = 34.3, near = 0.25, far = 600.0;
  final ours = MirroredCamera(
    [q.x, q.y, q.z, q.w],
    [p.x, p.y, p.z],
    fovDegrees: fov,
    near: near,
    far: far,
    width: 1280,
    height: 720,
  );

  test("a mirrored point's clip position is the exe camera's", () {
    final view = Float64List(16), proj = Float64List(16), vp = Float64List(16);
    viewMatrixInto([q.x, q.y, q.z, q.w], [p.x, p.y, p.z], view);
    perspectiveInto(
      fov * math.pi / 240,
      1280 / 720,
      near,
      far,
      proj,
      reversedDepth: false,
    );
    matrixMultiplyInto(view, proj, vp);
    // The entries are the exe's, the z column negated (F on the right).
    for (var i = 0; i < 16; i++) {
      expect(ours.transform.storage[i], i ~/ 4 == 2 ? -vp[i] : vp[i]);
    }
    for (final x in [Vector3(1, 2, 3), Vector3(-4, 0.5, -12), p]) {
      // Row vector × view-projection (memory order).
      final clip = ours.transform.transform(Vector4(x.x, x.y, -x.z, 1));
      for (var c = 0; c < 4; c++) {
        final exe =
            x.x * vp[c] + x.y * vp[4 + c] + x.z * vp[8 + c] + vp[12 + c];
        expect(clip[c], closeTo(exe, 1e-5 * exe.abs()));
      }
    }
  });

  test("the old look camera's view transform and eye, to rounding", () {
    final world = Float32List.fromList(
      Matrix4.compose(p, q, Vector3.all(1)).storage,
    );
    final t = telltaleCamera(MirroredCamera.mirrored(world), fieldOfView: fov);
    final look =
        _perspective(fov * math.pi / 240, 1280 / 720, near, far) *
        _lookAt(t.eye, t.target, t.up);
    final forward = (t.target - t.eye)..normalize();
    final up = t.up.normalized();
    for (var i = 0; i < 3; i++) {
      expect(ours.position[i], closeTo(t.eye[i], 1e-5));
      expect(ours.forward[i], closeTo(forward[i], 1e-5));
      expect(ours.up[i], closeTo(up[i], 1e-5));
    }
    for (var i = 0; i < 16; i++) {
      expect(
        ours.transform.storage[i],
        closeTo((look as Matrix4).storage[i], 1e-5),
      );
    }
  });
}
