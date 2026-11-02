import 'dart:math' as math;

import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

TtLight gobo({int type = 5, bool on = true, String? texture = 'g.d3dtx'}) =>
    TtLight(
      name: 'g',
      type: type,
      groups: {'x'},
      color: Vector4(1, 1, 1, 1),
      colorDark: Vector4(0, 0, 0, 1),
      intensity: 0.5,
      dimmer: 1,
      colorCorrection: 0,
      diffuseIntensity: 1,
      specularIntensity: 1,
      minDistance: 0,
      maxDistance: 2,
      wrap: 0,
      on: on,
      dynamicOnLightmap: false,
      keyLight: false,
      spotTexture: texture,
      spotOuterRadius: 90,
    );

/// The shaders' inside test and projected UV (ps 5630/5633).
(bool, Vector2?) project(TtLight l, Vector3 fsWorld) {
  final r = goboClipRows(l);
  final p = Vector4(fsWorld.x, fsWorld.y, fsWorld.z, 1);
  final x = r[0].dot(p), y = r[1].dot(p), w = r[2].dot(p);
  final inside = x - w >= 0 && y - w >= 0 && -x - w >= 0 && -y - w >= 0;
  final m = goboTextureMatrix(l.spotTextureKeys);
  return (
    inside,
    inside
        ? Vector2(
            (x * m[0] + y * m[2] + m[4] * w) / w,
            (x * m[1] + y * m[3] + m[5] * w) / w,
          )
        : null,
  );
}

void main() {
  goboColorTests();
  test('a projector pass needs a type 5/6 light that is on with a texture '
      '(0x682f50, 0x6827f1)', () {
    expect(goboDrawn(gobo()), isTrue);
    expect(goboDrawn(gobo(type: 6)), isTrue);
    expect(goboDrawn(gobo(on: false)), isFalse);
    expect(goboDrawn(gobo(texture: null)), isFalse);
    expect(goboDrawn(gobo(type: 3)), isFalse);
  });

  test('the default texture matrix is the NDC → UV map, no flip', () {
    expect(goboTextureMatrix(GoboTextureKeys()), [0.5, 0, 0, 0.5, 0.5, 0.5]);
  });

  test('translate and scale apply in NDC before the UV map (0x67c620)', () {
    final m = goboTextureMatrix(
      GoboTextureKeys(translate: Vector2(0.2, -0.4), scale: Vector2(2, 3)),
    );
    // u = (x·2 + 0.2)/2 + 1/2, v = (y·3 − 0.4)/2 + 1/2.
    expect(m[0], closeTo(1, 1e-6));
    expect(m[3], closeTo(1.5, 1e-6));
    expect(m[4], closeTo(0.6, 1e-6));
    expect(m[5], closeTo(0.3, 1e-6));
  });

  test('the light projects along its local +Z through a square frustum of '
      'fovY = Outer Radius', () {
    final l = gobo()..position = Vector3(1, 2, 3);
    // Telltale (1, 2, 3 + 5) is 5 in front; flutter_scene mirrors z.
    final (centre, uv) = project(l, Vector3(1, 2, -8));
    expect(centre, isTrue);
    expect(uv!.x, closeTo(0.5, 1e-6));
    expect(uv.y, closeTo(0.5, 1e-6));
    // 90°: the frustum edge is at |x| = z.
    expect(project(l, Vector3(1 + 4.9, 2, -8)).$1, isTrue);
    expect(project(l, Vector3(1 + 5.1, 2, -8)).$1, isFalse);
    // Behind the light: outside.
    expect(project(l, Vector3(1, 2, 2)).$1, isFalse);
  });

  test(
    'the light rotation turns the projection (exe quaternion convention)',
    () {
      // A quarter turn about Y: local +Z travels along Telltale +X
      // (exeRotate(q, +Z) = direction).
      final q = Quaternion.axisAngle(Vector3(0, 1, 0), math.pi / 2);
      final l = gobo()..rotation = q;
      final dir = exeRotate(q, Vector3(0, 0, 1));
      final p = dir * 5;
      expect(project(l, Vector3(p.x, p.y, -p.z)).$1, isTrue);
      expect(project(l, Vector3(-p.x, -p.y, p.z)).$1, isFalse);
    },
  );
}

// Gobo Color (type 6, ps 5633): the colour, gutter and blend of the pass.
void goboColorTests() {
  test('Gobo Color: colour = final colour with Light Spot Alpha, gutter 1 '
      'only for the multiply modes, blends from Light Spot Alpha Mode', () {
    final l = gobo(type: 6)
      ..color = Vector4(1, 0.5, 0.25, 1)
      ..colorDark = Vector4(0.2, 0.2, 0.2, 1)
      ..dimmer = 0.5
      ..intensity = 2
      ..spotAlpha = 0.75;
    final c = goboColor(l);
    // (dark + (colour − dark)·dimmer)·intensity, no ×0.5 for projectors.
    expect(c.x, closeTo((0.2 + 0.8 * 0.5) * 2, 1e-6));
    expect(c.y, closeTo((0.2 + 0.3 * 0.5) * 2, 1e-6));
    expect(c.z, closeTo((0.2 + 0.05 * 0.5) * 2, 1e-6));
    expect(c.w, 0.75);
    for (final m in [6, 13, 14]) {
      expect(goboColorGutter(m), 1);
      expect(goboColorBlend(m), GoboBlend.multiply);
    }
    for (final m in [5, 8, 11, 12]) {
      expect(goboColorGutter(m), 0);
      expect(goboColorBlend(m), GoboBlend.add);
    }
    expect(goboColorBlend(1), GoboBlend.alpha);
    expect(goboColorBlend(7), GoboBlend.invSrcColor);
    expect(goboColorBlend(0), GoboBlend.none);
    // The gutter leaves the colour as it is under every blend that has one.
    final d = Vector3(0.3, 0.6, 0.9);
    final mul = goboColorComposite(d, Vector4.all(1), GoboBlend.multiply);
    final add = goboColorComposite(d, Vector4.zero(), GoboBlend.add);
    for (var i = 0; i < 3; i++) {
      expect(mul[i], closeTo(d[i], 1e-6));
      expect(add[i], closeTo(d[i], 1e-6));
    }
    final a = goboColorComposite(d, Vector4(1, 0, 0, 0.5), GoboBlend.alpha);
    expect(a.x, closeTo(0.65, 1e-6));
    expect(a.z, closeTo(0.45, 1e-6));
  });

  test(
    'Gobo Color uniforms: rows, texture matrix, colour, (gutter, blend)',
    () {
      final l = gobo(type: 6)..spotAlphaMode = 6;
      final u = goboColorUniforms(l);
      expect(u, hasLength(28));
      final rows = goboClipRows(l);
      expect(u.sublist(0, 4), [
        for (final v in [rows[0].x, rows[0].y, rows[0].z, rows[0].w])
          closeTo(v, 1e-6),
      ]);
      expect(u[24], 1);
      expect(u[25], GoboBlend.multiply.index);
    },
  );
}
