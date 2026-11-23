import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/binding/camera.dart';
import 'package:vector_math/vector_math.dart';

void main() {
  test('the view camera looks from its eye to its target', () {
    final c = ViewCamera(
      position: Vector3(1, 2, 3),
      target: Vector3(1, 2, 1),
      up: Vector3(0, 1, 0),
      fovRadiansY: 30 * fovRadiansPerDegree,
      near: cameraNear,
      far: cameraFar,
    );
    expect(c.forward.storage, [0.0, 0.0, -1.0]);
    expect(c.fovRadiansY, closeTo(30 * math.pi / 240, 1e-9));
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
