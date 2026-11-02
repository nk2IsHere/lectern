import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

/// The glow chain's stages against reference vectors
/// (formats/telltale/visual/post.md "Glow").
void main() {
  test('CreateBufferRGBM E(√C·0.25) (ps 5549)', () {
    expect(createBufferRgbm(Vector3(1, 1, 1)), [254, 254, 254, 64]);
    expect(createBufferRgbm(Vector3(1, .843, .29)), [254, 233, 137, 64]);
    expect(createBufferRgbm(Vector3(4, 2, .5)), [254, 180, 90, 128]);
    expect(createBufferRgbm(Vector3(16, 16, 16)), [255, 255, 255, 255]);
    expect(createBufferRgbm(Vector3.zero()), [0, 0, 0, 1]);
  });

  test('the RGBM decode (rgb·a·4)² gives C back to the 8-bit step', () {
    final d = rgbmDecode([254, 233, 137, 64]);
    expect(d.x, closeTo(0.99997, 1e-5));
    expect(d.y, closeTo(0.84146, 1e-5));
    expect(d.z, closeTo(0.29091, 1e-5));
  });

  test('GlowPrepare E(c·m·0.5), m = max(sat(lum − thr)·inten, G) over the '
      '8-bit mask (ps 4054)', () {
    final rt2 = createBufferRgbm(Vector3(1, .843, .29));
    expect(glowPrepare(rt2, .25), [255, 215, 74, 32]);
    expect(glowPrepare(createBufferRgbm(Vector3(1, 1, 1)), .25), [
      255,
      255,
      255,
      32,
    ]);
    expect(glowPrepare(createBufferRgbm(Vector3(4, 2, .5)), 1), [
      255,
      255,
      64,
      255,
    ]);
    expect(glowPrepare(rt2, 0), [0, 0, 0, 1]);
    // The bloom term: lum 1.32 over threshold 1 at intensity 1 → m 0.32.
    expect(
      glowPrepare(createBufferRgbm(Vector3(4, 0, 0)), 0, intensity: 1)[3],
      greaterThan(1),
    );
  });

  group('the glow runs when (§3.1, §3.6)', () {
    test('After Effects Enabled and a glow material', () {
      expect(glowEnabled(true, [0, .25]), isTrue);
    });
    test('not without After Effects', () {
      expect(glowEnabled(false, [.25]), isFalse);
    });
    test('not without a glow material', () {
      expect(glowEnabled(true, [0]), isFalse);
      expect(glowEnabled(true, const []), isFalse);
    });
    test('a bloom intensity without a glow material', () {
      expect(glowEnabled(true, const [], bloomIntensity: .5), isTrue);
      expect(glowEnabled(false, const [], bloomIntensity: .5), isFalse);
    });
  });
}
