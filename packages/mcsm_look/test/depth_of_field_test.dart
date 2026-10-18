import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';

DofKeys _keys({bool enabled = true, double far = 4.0, double nearMax = 0.5}) =>
    DofKeys(
      enabled: enabled,
      near: 3.0,
      far: far,
      nearFalloff: 2.0,
      farFalloff: 8.0,
      nearMax: nearMax,
      farMax: 0.75,
      debug: 0,
      coverageBoost: 1.5,
    );

void main() {
  final off = _keys(enabled: false);

  test('runs only with After Effects and a camera or scene DOF on', () {
    DofParams? f({required bool ae, DofKeys? cam, DofKeys? scene}) => dofFor(
      afterEffects: ae,
      camera: cam,
      scene: scene ?? off,
      vignetteMax: 1,
      clipFar: 600,
      width: 1920,
      height: 1080,
    );
    expect(f(ae: false, cam: _keys()), isNull);
    expect(f(ae: true, cam: off), isNull);
    expect(f(ae: true, cam: _keys()), isNotNull);
    expect(f(ae: true, cam: off, scene: _keys()), isNotNull);
  });

  test('planes, scales and radii as 0x659af9–0x659e04 compute them', () {
    final p = dofFor(
      afterEffects: true,
      camera: _keys(nearMax: 1.5),
      scene: off,
      vignetteMax: 1,
      clipFar: 600,
      width: 1920,
      height: 1080,
    )!;
    expect(p.nearBlurryPlaneZ, -1.0);
    expect(p.nearSharpPlaneZ, -3.0);
    expect(p.farSharpPlaneZ, -4.0);
    expect(p.farBlurryPlaneZ, -12.0);
    expect(p.nearScale, closeTo(0.5, 1e-6));
    expect(p.farScale, closeTo(0.125, 1e-6));
    expect(p.nearMax, 1.0);
    expect(p.maxCocRadiusPixels, 5);
    expect(p.nearBlurRadiusPixels, closeTo(5, 1e-5));
    expect(p.farRadiusRescale, closeTo(1, 1e-6));
    expect(p.farTwice, isTrue);
    // A pixel at the near blurry plane: coc 1; in focus: 0; past the far
    // blurry plane: −1.
    expect(dofCoc(p, 0.5), closeTo(1, 1e-6));
    expect(dofCoc(p, 3.5), 0);
    expect(dofCoc(p, 100), closeTo(-1, 1e-6));
    expect(dofCoc(p, 8), closeTo(-0.5, 1e-6));
  });

  test('a far plane ≤ 0 takes the clip plane', () {
    final p = dofFor(
      afterEffects: true,
      camera: _keys(far: 0),
      scene: off,
      vignetteMax: 1,
      clipFar: 300,
      width: 1280,
      height: 720,
    )!;
    expect(p.farSharpPlaneZ, -300);
  });

  test('Gaussian taps: exp(−i²/18)/√(18π)', () {
    final w = dofGaussianWeights(5);
    expect(w.length, 6);
    expect(w[0], closeTo(0.1329808, 1e-6));
    expect(w[3] / w[0], closeTo(0.6065307, 1e-6));
  });
}
