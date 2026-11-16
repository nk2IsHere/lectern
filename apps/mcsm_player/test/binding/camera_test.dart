import 'dart:math' as math;

import 'package:flutter_scene/scene.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/binding/camera.dart';
import 'package:mcsm_player/src/binding/scene_binding.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:vector_math/vector_math.dart';

void main() {
  test('the camera sits at the agent node and looks along its local −Z', () {
    final cam = Node(
      name: 'cam_A',
      localTransform: Matrix4.translation(Vector3(1, 2, 3)),
    );
    final root = Node(name: 'scene')..add(cam);
    final b = SceneBinding(root, agents: {'cam_A'}, log: (_) {});
    final c = sceneCamera(b, const CameraView('cam_a', 30))!;
    expect(c.position.storage, [1.0, 2.0, 3.0]);
    expect((c.target - c.position).z, closeTo(-1, 1e-6));
    expect(c.fovRadiansY, closeTo(30 * math.pi / 240, 1e-9));
    expect((c.fovNear, c.fovFar), (cameraNear, cameraFar));
    expect(sceneCamera(b, const CameraView('cam_none', 30)), isNull);
  });

  test('the projection takes the camera\'s own clip planes (TownFair\'s '
      'cameras: far 750, its skydome\'s radius)', () {
    final cam = Node(name: 'cam_A');
    final b = SceneBinding(
      Node(name: 's')..add(cam),
      agents: {'cam_A'},
      log: (_) {},
    );
    final c = sceneCamera(
      b,
      const CameraView('cam_A', 30, near: 0.5, far: 750),
    )!;
    expect((c.fovNear, c.fovFar), (0.5, 750.0));
  });

  test('vertical FoV = Field of View × π/240: the 70 mm lens '
      '(34.3472°) renders 25.7604° vertical, 85 mm 21.4187°', () {
    final cam = Node(name: 'cam_A');
    final b = SceneBinding(
      Node(name: 's')..add(cam),
      agents: {'cam_A'},
      log: (_) {},
    );
    for (final (fov, v) in [
      (34.3472, 25.7604),
      (28.5583, 21.4187),
      (50.0, 37.5),
    ]) {
      final c = sceneCamera(b, CameraView('cam_A', fov))!;
      expect(c.fovRadiansY * 180 / math.pi, closeTo(v, 1e-3));
    }
  });

  test(
    'mirrorWorld is the matrix of the mirrored translation and rotation',
    () {
      final r = math.Random(3);
      for (var k = 0; k < 50; k++) {
        double n() => r.nextDouble() * 2 - 1;
        final t = Vector3(n() * 30, n() * 30, n() * 30);
        final q = Quaternion(n(), n(), n(), n())..normalize();
        final got = Matrix4.compose(t, q, Vector3.all(1));
        mirrorWorld(got);
        final want = Matrix4.compose(
          Vector3(t.x, t.y, -t.z),
          Quaternion(-q.x, -q.y, q.z, q.w),
          Vector3.all(1),
        );
        for (var i = 0; i < 16; i++) {
          expect(got.storage[i], closeTo(want.storage[i], 1e-5), reason: '$i');
        }
      }
    },
  );
}
