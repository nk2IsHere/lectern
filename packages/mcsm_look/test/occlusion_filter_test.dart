import 'dart:math' as math;

import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

void main() {
  group('RGBA8 store (q8) and the apply pass\'s depth packing (ps 5610)', () {
    test('q8 rounds to the nearest 1/255 and saturates', () {
      expect(q8(0), 0);
      expect(q8(1), 1);
      expect(q8(-0.3), 0);
      expect(q8(1.7), 1);
      expect(q8(0.5), 128 / 255);
      expect(q8(0.5 / 255), 1 / 255);
    });

    test('x + y/255 recovers the depth to 1/(2·255²)', () {
      final r = math.Random(3);
      for (var i = 0; i < 2000; i++) {
        final d = r.nextDouble() * 0.2;
        expect(
          (packedDepth(d) - d).abs(),
          lessThanOrEqualTo(0.5 / 65025 + 1e-9),
        );
      }
    });
  });

  group('FX_OcclusionFilter (effect 33, ps 5556/5557)', () {
    test('weight: max(1 − 2|Δn| − 8000|Δd|, 0)', () {
      expect(occlusionFilterWeight(0.01, 0.01, 0.5, 0.5), 1);
      expect(occlusionFilterWeight(0.01, 0.01, 0.5, 0.25), closeTo(0.5, 1e-12));
      expect(
        occlusionFilterWeight(0.01, 0.01 + 1 / 16000, 0.5, 0.5),
        closeTo(0.5, 1e-9),
      );
      // A tap on another surface (or the clear value) does not count.
      expect(occlusionFilterWeight(0.01, 0, 0.5, 0), 0);
    });

    test('tap step: min(1 pixel, 1/800 world unit at the pixel\'s depth)', () {
      // FilterSize = 1/(800·CameraParams·far), CameraParams = 2/P00
      // (BufferCamera floats 38/39); the step in pixels is
      // min(1, W·P00/(1600·z)).
      const w = 1920.0, p00 = 1.5, far = 600.0;
      final k = occlusionFilterScale(w, p00, far);
      expect(occlusionFilterStepPixels(k, 1.0 / far), 1);
      expect(
        occlusionFilterStepPixels(k, 4.0 / far),
        closeTo(w * p00 / (1600 * 4), 1e-9),
      );
    });

    test('one pass: the centre plus taps at ±3 and ±6 steps, bilinear', () {
      // A flat receiver: same depth and normal everywhere, occlusion noise.
      const n = 64;
      final r = math.Random(7);
      const d = 2.0 / 600;
      final occ = [for (var i = 0; i < n; i++) q8(r.nextDouble() * 0.6)];
      final row = [
        for (var i = 0; i < n; i++)
          OcclusionTexel(d, packedDepth(d), q8(0.3), occ[i]),
      ];
      final out = occlusionFilterRow(row, stepPixels: 1);
      // Every weight is 1 (to the packing's error): the mean of 5.
      for (var i = 6; i < n - 6; i++) {
        final mean =
            (occ[i] + occ[i - 3] + occ[i + 3] + occ[i - 6] + occ[i + 6]) / 5;
        expect(out[i].occlusion, closeTo(q8(mean), 2 / 255));
        expect(out[i].depth, row[i].depth);
        expect(out[i].packed, row[i].packed);
        expect(out[i].normalX, row[i].normalX);
      }
    });

    test('a depth edge keeps its sides apart', () {
      const n = 40;
      final row = [
        for (var i = 0; i < n; i++)
          i < n ~/ 2
              ? OcclusionTexel(2 / 600, packedDepth(2 / 600), 0.5, q8(0.6))
              : OcclusionTexel(5 / 600, packedDepth(5 / 600), 0.5, 0),
      ];
      final out = occlusionFilterRow(row, stepPixels: 1);
      for (var i = 0; i < n; i++) {
        expect(out[i].occlusion, row[i].occlusion);
      }
    });

    test('two passes (H then V) cut per-pixel noise on a flat receiver', () {
      const n = 48;
      final r = math.Random(11);
      const d = 2.0 / 600;
      final img = [
        for (var y = 0; y < n; y++)
          [
            for (var x = 0; x < n; x++)
              OcclusionTexel(
                d,
                packedDepth(d),
                q8(0.4),
                q8(r.nextDouble() * 0.6),
              ),
          ],
      ];
      final out = occlusionFilterImage(img, stepX: 1, stepY: 1);
      double sd(List<double> v) {
        final m = v.reduce((a, b) => a + b) / v.length;
        return math.sqrt(
          v.fold(0.0, (a, b) => a + (b - m) * (b - m)) / v.length,
        );
      }

      final inner = [
        for (var y = 12; y < n - 12; y++)
          for (var x = 12; x < n - 12; x++)
            (img[y][x].occlusion, out[y][x].occlusion),
      ];
      final before = sd([for (final (a, _) in inner) a]);
      final after = sd([for (final (_, b) in inner) b]);
      expect(after, lessThan(before / 3.5));
    });
  });

  group('the render camera from its view-projection', () {
    test('eye, planar depth row, P00/P11 and far', () {
      final eye = Vector3(1.5, 2.0, -3.0);
      final view = makeViewMatrix(eye, Vector3(0.2, 1.1, 4), Vector3(0, 1, 0));
      final proj = makePerspectiveMatrix(0.7, 16 / 9, 0.25, 600);
      // flutter_scene maps depth to [0, 1] (DepthRaster.standard).
      final zo = Matrix4.identity()
        ..setEntry(2, 2, 0.5)
        ..setEntry(2, 3, 0.5);
      final vp = zo * proj * view;
      final c = ScreenCamera.fromViewProjection(vp);
      expect(c.eye.distanceTo(eye), lessThan(1e-4));
      // Float32 matrices (vector_math): far is ill-conditioned to ~0.05%.
      expect(c.far, closeTo(600, 1));
      expect(c.p00, closeTo(proj.entry(0, 0), 1e-5));
      expect(c.p11, closeTo(proj.entry(1, 1), 1e-5));
      final p = Vector3(0.7, 1.4, 2.5);
      final fwd = (Vector3(0.2, 1.1, 4) - eye)..normalize();
      expect(c.depthOf(p), closeTo((p - eye).dot(fwd), 1e-5));
      // Screen right: +x in NDC.
      final q = vp.transform(
        Vector4(eye.x + c.right.x, eye.y + c.right.y, eye.z + c.right.z, 1) +
            Vector4(fwd.x, fwd.y, fwd.z, 0) * 2,
      );
      expect(q.x / q.w, greaterThan(0));
      expect(c.right.length, closeTo(1, 1e-6));
    });
  });
}
