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

  test('Render Quality levels: constants and target sizes as the exe\'s RT '
      'records (0x983230, read at both levels with the oracle)', () {
    expect(DofParams.resolutionFractionAt(0), 1);
    expect(DofParams.resolutionFractionAt(1), 0.5);
    expect(DofParams.farResolutionFractionAt(1), 1);
    expect(DofParams.farBlurRadiusAt(1), 2);
    final w0 = DofParams.blurWidthsAt(0), h0 = DofParams.blurHeightsAt(0);
    final w1 = DofParams.blurWidthsAt(1), h1 = DofParams.blurHeightsAt(1);
    expect([w0.nearH, h0.nearH, w0.nearV, h0.nearV], [0.5, 0.5, 0.5, 0.5]);
    expect([w1.nearH, h1.nearH, w1.nearV, h1.nearV], [0.25, 0.5, 0.25, 0.25]);
    expect([w1.farH, h1.farH, w1.farV, h1.farV], [0.25, 0.5, 0.25, 0.25]);
    expect(DofParams.far2At(0), (hw: 0.25, hh: 0.5, vw: 0.25, vh: 0.25));
    expect(DofParams.far2At(1), (hw: 0.25, hh: 0.25, vw: 0.25, vh: 0.25));
    // The H blur's step on screen: step × 1/target fraction back-buffer
    // pixels, the same at both levels (2 px; the far 2× pass 2 × 4 = 4 × 2).
    expect(
      DofParams.resolutionFractionAt(0) / w0.nearH,
      DofParams.resolutionFractionAt(1) / w1.nearH,
    );
    expect(
      DofParams.resolutionFractionAt(0) / h0.nearV,
      DofParams.resolutionFractionAt(1) / h1.nearV,
    );
    expect(
      DofParams.farResolutionFractionAt(0) /
          DofParams.far2At(0).hw *
          DofParams.farBlurRadiusAt(0),
      DofParams.farResolutionFractionAt(1) /
          DofParams.far2At(1).hw *
          DofParams.farBlurRadiusAt(1),
    );
  });
}
