import 'dart:math' as math;

import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

/// S1's toon outline maths against reference vectors
/// (formats/telltale/visual/post.md "Toon outline").
void main() {
  // PerspectiveFovRH(40°, 16:9, 0.1, 100); view = identity.
  final p11 = 1 / math.tan(20 * math.pi / 180), p00 = p11 / (16 / 9);
  const zn = 0.1, zf = 100.0;
  final a = OutlineMaterial(
    color: Vector4(0.5, 0.5, 0.5, 1),
    invertColor: Vector4(0, 0, 0, 1),
    size: 0.8,
    minZ: 2,
    maxZ: 5,
  );
  final b = OutlineMaterial(
    color: Vector4(0, 0, 0, 1),
    invertColor: Vector4(0, 0, 0, 1),
    size: 0.4,
    minZ: 2,
    maxZ: 5,
  );

  test('T1 band px at 1080p', () {
    for (final (d, px) in [
      (1.0, 8.9007),
      (2.0, 8.9007),
      (3.0, 5.9338),
      (3.5, 5.0861),
      (5.0, 3.5603),
      (10.0, 3.5603),
    ]) {
      expect(outlineBandPx(a, d, 1080), closeTo(px, 1e-4), reason: 'd $d');
    }
    expect(outlineBandPx(b, 2, 1080), closeTo(4.4504, 1e-4));
    expect(outlineBandPx(b, 5, 1080), closeTo(1.7801, 1e-4));
    expect(outlineBandPx(a, 10, 2160), closeTo(7.1206, 1e-4));
  });

  test('T2 BufferOutline: the agent override, else the material colour; '
      'params (MinZ, MaxZ, size·0.5)', () {
    final m = outlineBuffer(a);
    expect(m.silColor.storage, [0.5, 0.5, 0.5, 1]);
    expect(m.invertColor.storage, [0, 0, 0, 1]);
    expect(m.params.x, 2);
    expect(m.params.y, 5);
    expect(m.params.z, closeTo(0.4, 1e-6));
    expect(
      outlineBuffer(
        a,
        override: true,
        color: Vector4(1, 0, 0, 1),
      ).silColor.storage,
      [1, 0, 0, 1],
    );
    expect(
      outlineBuffer(
        a,
        override: false,
        color: Vector4(1, 0, 0, 1),
      ).silColor.storage,
      [0.5, 0.5, 0.5, 1],
    );
  });

  group('T3 VS 4002 NDC offsets (view space RH, d = −z)', () {
    (Vector2, double) off(OutlineMaterial m, Vector3 p, Vector3 n) =>
        outlineNdcOffset(
          outlineBuffer(m).params,
          p,
          n,
          p00: p00,
          p11: p11,
          zn: zn,
          zf: zf,
        );
    void check(
      String name,
      OutlineMaterial m,
      Vector3 p,
      Vector3 n,
      double x,
      double y,
      double dz,
    ) => test(name, () {
      final (o, z) = off(m, p, n);
      expect(o.x, closeTo(x, 1e-7), reason: 'x');
      expect(o.y, closeTo(y, 1e-7), reason: 'y');
      expect(z, closeTo(dz, 1e-7), reason: 'dz');
    });

    check('V1', a, Vector3(0.5, 0, -10), Vector3(1, 0, 0), 0.0037086, 0, 0);
    check('V2', a, Vector3(0, 0.4, -3), Vector3(0, 1, 0), 0, 0.0109885, 0);
    check(
      'V3',
      a,
      Vector3(0.2, 0, -1),
      Vector3(0.6, 0, 0.8),
      0.0092716,
      0,
      0.0008008,
    );
    check(
      'V4',
      b,
      Vector3(2, 1, -8),
      Vector3(0.70710678, 0.70710678, 0),
      0.0009091,
      0.0028732,
      0,
    );
    test('V5 (px at 1920×1080)', () {
      final (o, z) = off(
        a,
        Vector3(-0.5, -0.5, -6),
        Vector3(-0.667, -0.667, 0.333),
      );
      expect(o.x * 960, closeTo(-1.7455, 1e-3));
      expect(o.y * 540, closeTo(-3.1031, 1e-3));
      expect(z, closeTo(0.0003332, 1e-7));
    });
  });

  group('T4 PS (V6: red override, fog 0.3625)', () {
    final red = outlineBuffer(a, override: true, color: Vector4(1, 0, 0, 1));
    final Vector3 fog = Vector3(0.1, 0.1, 0.3);
    void near(Vector4 got, List<double> want) {
      for (var i = 0; i < 4; i++) {
        expect(got[i], closeTo(want[i], 1e-5), reason: 'channel $i');
      }
    }

    test('fog', () {
      near(outlinePixel(red, exposure: 1, fogColor: fog, fogAmount: 0.3625), [
        0.67375,
        0.03625,
        0.10875,
        1,
      ]);
    });
    test('VAR_SHADOW (shadow.a 0.6, intensity 1), then fog', () {
      near(
        outlinePixel(
          red,
          exposure: 1,
          fogColor: fog,
          fogAmount: 0.3625,
          shadow: 0.6,
        ),
        [0.29125, 0.03625, 0.10875, 1],
      );
    });
    test('exposure 2 (before the output saturation)', () {
      near(outlinePixel(red, exposure: 2), [2, 0, 0, 1]);
    });
    test('colour correction plane (1, 1, 1, 0.5)', () {
      near(outlinePixel(red, exposure: 1, plane: Vector4(1, 1, 1, 0.5)), [
        0.65,
        0.15,
        0.15,
        1,
      ]);
    });
  });

  test(
    'the agent keys (module_renderable.prop defaults): Render Toon '
    'Outline true, override false, colour black, colour and depth write on',
    () {
      final d = AgentLook.read('x', (_, _) => null);
      expect(d.toonOutline, isTrue);
      expect(d.overrideToonOutlineColor, isFalse);
      expect(d.toonOutlineColor.storage, [0, 0, 0, 1]);
      expect((d.renderColorWrite, d.renderDepthWrite), (true, true));
      final keyed = AgentLook.read(
        'x',
        (_, k) => switch (k) {
          'Render Toon Outline' => false,
          'Override Toon Outline Color' => true,
          'Toon Outline Color' => [0.8, 0.0, 0.0, 1.0],
          'Render Color Write' => false,
          'Render Depth Write' => false,
          _ => null,
        },
      );
      expect(keyed.toonOutline, isFalse);
      expect(keyed.overrideToonOutlineColor, isTrue);
      expect(keyed.toonOutlineColor.x, closeTo(0.8, 1e-6));
      expect((keyed.renderColorWrite, keyed.renderDepthWrite), (false, false));
    },
  );

  test('T5 gating: Render Color Write and Render Toon Outline and bit 21', () {
    expect(outlineDrawn(0x3001c0, colorWrite: true, toonOutline: true), isTrue);
    expect(
      outlineDrawn(0x3001c0, colorWrite: true, toonOutline: false),
      isFalse,
    );
    expect(
      outlineDrawn(0x3001c0, colorWrite: false, toonOutline: true),
      isFalse,
    );
    expect(
      outlineDrawn(0x10001c0, colorWrite: true, toonOutline: true),
      isFalse,
    );
    expect(outlineDrawn(0x1c0, colorWrite: true, toonOutline: true), isFalse);
  });
}
