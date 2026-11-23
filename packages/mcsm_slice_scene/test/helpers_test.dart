import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_slice_scene/mcsm_slice_scene.dart';
import 'package:vector_math/vector_math.dart';

void main() {
  group('telltale camera', () {
    test('identity: looks along local -Z, up +Y', () {
      final c = telltaleCamera(
        Matrix4.identity(),
        fieldOfView: 60,
        fieldOfViewScale: 0.5,
      );
      expect(c.eye, Vector3.zero());
      expect(c.target, Vector3(0, 0, -1));
      expect(c.up, Vector3(0, 1, 0));
      expect(c.fovDegrees, 30);
    });
    test('rotated and moved', () {
      final m = Matrix4.translation(Vector3(1, 2, 3))..rotateY(radians(90));
      final c = telltaleCamera(m, fieldOfView: 45);
      expect(c.eye.x, closeTo(1, 1e-9));
      expect(
        (c.target - c.eye).x,
        closeTo(-1, 1e-6),
      ); // local -Z rotated +90° about Y
      expect((c.target - c.eye).z, closeTo(0, 1e-6));
    });
    test('no Field of View is an error', () {
      expect(() => telltaleCamera(Matrix4.identity()), throwsStateError);
    });
  });
}
