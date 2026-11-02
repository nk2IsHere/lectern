import 'dart:math' as math;

import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

// A perspective view-projection as the 3D hosts build it (depth 0..1, not
// reversed; flutter_scene's _matrix4Perspective) looking down −Z from [eye].
Matrix4 viewProj(Vector3 eye, double near, double far) {
  const fovY = 60 * math.pi / 180, aspect = 16 / 9;
  final h = math.tan(fovY / 2), w = h * aspect;
  final p = Matrix4(
    1 / w,
    0,
    0,
    0, //
    0,
    1 / h,
    0,
    0,
    0,
    0,
    far / (far - near),
    1,
    0,
    0,
    -(far * near) / (far - near),
    0,
  );
  // flutter_scene's view looks down +Z in clip space (w = view z): a camera
  // at [eye] looking along +Z.
  final v = Matrix4.translation(-eye);
  return p * v;
}

void main() {
  test('cascade splits (0x681250): practical split with λ = 0.4, the next '
      'cascade overlapping by 0.5 %, ending at min(far, Max Distance)', () {
    final s = cascadeSplits(0.1, 600, 100, 2);
    expect(s, hasLength(2));
    final a1 = 0.6 * (0.1 + (100 - 0.1) * 0.5) + 0.4 * 0.1 * math.sqrt(1000);
    expect(s[0].$1, 0.1);
    expect(s[0].$2, closeTo(a1 * 1.005, 1e-9));
    expect(s[1].$1, closeTo(a1, 1e-9));
    expect(s[1].$2, 100);
    // far nearer than Max Distance: the cascades end at far.
    expect(cascadeSplits(0.1, 50, 100, 1).single, (0.1, 50.0));
    final four = cascadeSplits(0.05, 200, 100, 4);
    for (var i = 1; i < 4; i++) {
      expect(four[i].$1, greaterThan(four[i - 1].$1));
      expect(four[i - 1].$2, closeTo(four[i].$1 * 1.005, 1e-9));
    }
  });

  test('cascadeNearFar: the depth range of the part of a box inside the x, y '
      'window (0x9882a0, ComputeNearAndFar)', () {
    List<Vector3> box(Vector3 mn, Vector3 mx) => [
      for (var i = 0; i < 8; i++)
        Vector3(
          i & 4 == 0 ? mn.x : mx.x,
          i & 2 == 0 ? mn.y : mx.y,
          i & 1 == 0 ? mn.z : mx.z,
        ),
    ];
    // Axis-aligned: the window clips x, y only; z is the box's.
    expect(
      cascadeNearFar(box(Vector3(-1, -1, -9), Vector3(1, 1, -2)), 0, 5, 0, 5),
      (2.0, 9.0),
    );
    // Missing the window: none.
    expect(
      cascadeNearFar(box(Vector3(-1, -1, -9), Vector3(1, 1, -2)), 3, 5, 3, 5),
      isNull,
    );
    // A slanted box: only the part inside the window counts.
    final r = Matrix4.rotationY(math.pi / 4);
    final slanted = [
      for (final c in box(Vector3(-4, -1, -1), Vector3(4, 1, 1)))
        r.transformed3(c) + Vector3(0, 0, -10),
    ];
    final (near, far) = cascadeNearFar(slanted, -0.5, 0.5, -5, 5)!;
    // The slab |x·cos − z·sin| … within x ∈ [−0.5, 0.5]: z spans ±(1/sin
    // 45° + 0.5) around −10.
    final half = math.sqrt2 + 0.5;
    expect(near, closeTo(10 - half, 1e-5)); // float32 vectors
    expect(far, closeTo(10 + half, 1e-5));
  });

  test('ScreenCamera.sliceCorners: the frustum between two view depths', () {
    final vp = viewProj(Vector3(1, 2, 3), 0.1, 600);
    final cam = ScreenCamera.fromViewProjection(vp);
    expect(cam.near, closeTo(0.1, 1e-5)); // float32 matrices
    expect(cam.far, closeTo(600, 0.5));
    final c = cam.sliceCorners(5, 20);
    expect(c, hasLength(8));
    for (var i = 0; i < 8; i++) {
      expect(cam.depthOf(c[i]), closeTo(i < 4 ? 5 : 20, 1e-4));
      final p = vp.transformed(Vector4(c[i].x, c[i].y, c[i].z, 1));
      expect((p.x / p.w).abs(), closeTo(1, 1e-4));
      expect((p.y / p.w).abs(), closeTo(1, 1e-4));
    }
  });

  test('fitCascade: the map covers the frustum slice in x, y and the caster '
      'box along the light inside it; bias in world units', () {
    final slice = [
      for (var i = 0; i < 8; i++)
        Vector3(
          (i & 1 == 0 ? -1.0 : 1.0) * (i < 4 ? 2 : 8),
          (i & 2 == 0 ? -1.0 : 1.0) * (i < 4 ? 1 : 4),
          i < 4 ? -5.0 : -20.0,
        ),
    ];
    final travel = Vector3(0.2, -1, 0.3).normalized();
    final f = fitCascade(
      slice,
      Vector3(-30, -3, -40),
      Vector3(30, 6, 10),
      travel,
      0.065,
    )!;
    for (final c in slice) {
      final p = f.viewProj.transformed3(c);
      expect(p.x.abs(), lessThanOrEqualTo(1 + 2 / 1022));
      expect(p.y.abs(), lessThanOrEqualTo(1 + 2 / 1022));
    }
    expect(f.biasDepth, closeTo(0.065 / (f.far - f.near), 1e-12));
    // A caster box wholly beside the slice's window: no cascade.
    expect(
      fitCascade(
        slice,
        Vector3(500, -3, -40),
        Vector3(520, 6, 10),
        Vector3(0, -1, 0),
        0.065,
      ),
      isNull,
    );
  });
}
