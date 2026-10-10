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
    expect(c.fovRadiansY, closeTo(30 * degrees2Radians, 1e-9));
    expect((c.fovNear, c.fovFar), (cameraNear, cameraFar));
    expect(sceneCamera(b, const CameraView('cam_none', 30)), isNull);
  });
}
