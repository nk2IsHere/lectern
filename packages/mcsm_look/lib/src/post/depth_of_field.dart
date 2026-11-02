// S1's depth of field (the "new" DOF; `Use Legacy DOF` is false, Project.lua):
// the render view's DOF block (GameApp.exe 0x659a28–0x659e84), the BufferPost
// members it fills (0x97e23e–0x97e416) and the post passes 0x66e040 runs
// before FX_PostColor (0x66e29e–0x66e3e9). docs/formats/visual.md "Depth of
// field" has the trace; mcsm_look_scene's TtDepthOfField is the GPU side.
import 'dart:math' as math;
import 'dart:typed_data';

import '../frame/scene_look.dart' show ValueOf;

double _num(Object? v, double fallback) => v is num ? v.toDouble() : fallback;
bool _bool(Object? v, bool fallback) => v is bool ? v : fallback;

final _f = Float32List(1);
double _f32(double x) {
  _f[0] = x;
  return _f[0];
}

/// One source of DOF keys: the render camera (Camera +0x208..+0x228,
/// callbacks 0x5f3b50..0x5f3c40 registered at 0x5fa7ee..) or the scene agent
/// (`FX DOF *`, +0x2e0..+0x304, setters 0x493fa0..0x494180).
class DofKeys {
  const DofKeys({
    required this.enabled,
    required this.near,
    required this.far,
    required this.nearFalloff,
    required this.farFalloff,
    required this.nearMax,
    required this.farMax,
    required this.debug,
    required this.coverageBoost,
  });

  /// The camera's keys. CameraLens.lua / AutoFocuser.lua set the planes,
  /// falloffs and maxima from the lens and focus distance; Camera.lua turns
  /// `Depth Of Field Enabled` on for every cam_lensKit camera in a 3D scene.
  /// Defaults: the camera's registration (0x5fb65e–0x5fb7dc).
  static DofKeys camera(ValueOf v, String camera) {
    Object? k(String key) => v(camera, key);
    return DofKeys(
      enabled: _bool(k('Depth Of Field Enabled'), false),
      near: _num(k('Depth Of Field - Near'), 2),
      far: _num(k('Depth Of Field - Far'), 4),
      nearFalloff: _num(k('Depth Of Field Fall Off - Near'), 1),
      farFalloff: _num(k('Depth Of Field Fall Off - Far'), 4),
      nearMax: _num(k('Depth Of Field Max - Near'), 1),
      farMax: _num(k('Depth Of Field Max - Far'), 1),
      debug: _num(k('Depth Of Field Debug'), 0),
      coverageBoost: _num(k('Depth Of Field Coverage Boost'), 1.5),
    );
  }

  /// The scene agent's keys (module_scene.prop defaults).
  static DofKeys scene(ValueOf v, String scene) {
    Object? k(String key) => v(scene, key);
    return DofKeys(
      enabled: _bool(k('FX DOF Enabled'), false),
      near: _num(k('FX DOF Near'), 2),
      far: _num(k('FX DOF Far'), 8),
      nearFalloff: _num(k('FX DOF Near Falloff'), 1),
      farFalloff: _num(k('FX DOF Far Falloff'), 10),
      nearMax: _num(k('FX DOF Near Max'), 1),
      farMax: _num(k('FX DOF Far Max'), 1),
      debug: _num(k('FX DOF Debug'), 0),
      coverageBoost: _num(k('FX DOF Coverage Boost'), 1.5),
    );
  }

  final bool enabled;
  final double near, far, nearFalloff, farFalloff, nearMax, farMax;
  final double debug, coverageBoost;
}

/// The frame's DOF constants (BufferPost) at PC quality 0. Null from
/// [dofFor] when the passes don't run.
class DofParams {
  DofParams._({
    required this.nearMax,
    required this.farMax,
    required this.vignetteMax,
    required this.nearBlurRadiusPixels,
    required this.invNearBlurRadiusPixels,
    required this.maxCocRadiusPixels,
    required this.farRadiusRescale,
    required this.nearBlurryPlaneZ,
    required this.nearSharpPlaneZ,
    required this.farSharpPlaneZ,
    required this.farBlurryPlaneZ,
    required this.nearScale,
    required this.farScale,
    required this.coverageBoost,
  });

  /// sDepthOfFieldNearMax / FarMax / VignetteMax (BufferPost 48–50).
  final double nearMax, farMax, vignetteMax;

  /// sDofNearBlurRadiusPixels, sDofInvNearBlurRadiusPixels,
  /// sDofMaxCocRadiusPixels, sDofFarRadiusRescale (52, 53, 55, 56).
  final double nearBlurRadiusPixels, invNearBlurRadiusPixels;
  final double maxCocRadiusPixels, farRadiusRescale;

  /// The four planes as camera-space z (negative in front) and the scales
  /// (58–63).
  final double nearBlurryPlaneZ, nearSharpPlaneZ, farSharpPlaneZ;
  final double farBlurryPlaneZ, nearScale, farScale;

  /// sDofCoverageBoost (163).
  final double coverageBoost;

  /// sDofResolutionFraction (51): 1 at quality 0 (0x659c2a).
  static const resolutionFraction = 1.0;

  /// sDofFarResolutionFraction (162): 0.5 at quality 0.
  static const farResolutionFraction = 0.5;

  /// The far 2× blur's radius in taps (view +0x188): 4 at quality 0, so the
  /// DOF_FAR_BLUR_4x programs (effects 62/63, post passes 46/47) run.
  static const farBlurRadius = 4;

  /// The three per quality level (0x46d100 ≠ 0: 0.5, 1 and radius 2 with
  /// the DOF_FAR_BLUR_2x programs, effects 60/61, post passes 44/45).
  static double resolutionFractionAt(int quality) => quality == 0 ? 1 : 0.5;
  static double farResolutionFractionAt(int quality) => quality == 0 ? 0.5 : 1;
  static int farBlurRadiusAt(int quality) => quality == 0 ? 4 : 2;

  /// The chain's target sizes as fractions of the back buffer (width,
  /// height), rebuilt by the quality change 0x66c930 → 0x983230: the
  /// prepare target is full size and the half copy 1/2 at every level; the
  /// blurs are 1/2 at level 0 and a quarter wide at the lower one (the
  /// 0.25 from 0x983d97 replaces 0.5 at 0x98456b), so with the half step
  /// they reach as far on screen at lower resolution. Checked in the exe at
  /// both levels (2026-10-18, the record table at 0xe1fce8).
  static ({double nearH, double nearV, double farH, double farV}) blurWidthsAt(
    int quality,
  ) => quality == 0
      ? (nearH: 0.5, nearV: 0.5, farH: 0.5, farV: 0.5)
      : (nearH: 0.25, nearV: 0.25, farH: 0.25, farV: 0.25);

  /// The blur targets' heights (same order as [blurWidthsAt]); the H passes
  /// keep 1/2 at the lower level.
  static ({double nearH, double nearV, double farH, double farV}) blurHeightsAt(
    int quality,
  ) => quality == 0
      ? (nearH: 0.5, nearV: 0.5, farH: 0.5, farV: 0.5)
      : (nearH: 0.5, nearV: 0.25, farH: 0.5, farV: 0.25);

  /// The far 2× targets (eRenderTargetID_NewDofFarH2x / V2x) as (width,
  /// height) fractions: H 1/4 × 1/2 and V 1/4 × 1/4 at level 0; both
  /// 1/4 × 1/4 at the lower level.
  static ({double hw, double hh, double vw, double vh}) far2At(int quality) =>
      quality == 0
      ? (hw: 0.25, hh: 0.5, vw: 0.25, vh: 0.25)
      : (hw: 0.25, hh: 0.25, vw: 0.25, vh: 0.25);

  /// Whether the far 2× passes run: `Depth Of Field Max - Far` > 0.5
  /// (0x66e367); FX_PostColor then mixes them in by 2·(FarMax − 0.5).
  bool get farTwice => farMax > 0.5;

  /// The uniform block the passes share (`DofInfo`, 4 vec4):
  /// planes (nearBlurry, nearSharp, farSharp, farBlurry),
  /// scales (nearScale, farScale, maxCoc, invNearBlurRadius),
  /// mix (nearMax, farMax, farRadiusRescale, coverageBoost),
  /// steps (resolutionFraction, farResolutionFraction, 0, 0).
  Float32List uniforms() => Float32List.fromList([
    nearBlurryPlaneZ, nearSharpPlaneZ, farSharpPlaneZ, farBlurryPlaneZ, //
    nearScale, farScale, maxCocRadiusPixels, invNearBlurRadiusPixels, //
    nearMax, farMax, farRadiusRescale, coverageBoost, //
    resolutionFraction, farResolutionFraction, 0, 0,
  ]);
}

/// The Gaussian taps the blurs read: w_i = exp(−i²/18)/√(18π) for i = 0..n
/// (0x97e2af–0x97e301 for sGaussianWeights with n = MaxCoc, 0x97e327 for
/// sDofFarGaussianWeights with n = 4; σ = 3).
List<double> dofGaussianWeights(int n) {
  final norm = _f32(math.sqrt(56.5486693382));
  return [
    for (var i = 0; i <= n; i++)
      _f32(_f32(math.exp(_f32(-(i * i) * _f32(0.055555556)))) / norm),
  ];
}

/// The frame's DOF for the render camera's keys [camera] and the scene's
/// [scene] keys, or null when the passes don't run: no After Effects (the
/// post path is skipped, 0x4854ee), or neither the camera nor the scene has
/// DOF on (0x66e176–0x66e1df). The camera's keys win when it has DOF on
/// (0x659a28). [clipNear]/[clipFar] are the camera's clip planes (+0x174,
/// +0x178); [width]/[height] the back buffer (0x4897b0).
DofParams? dofFor({
  required bool afterEffects,
  required DofKeys? camera,
  required DofKeys scene,
  required double vignetteMax,
  required double clipFar,
  required int width,
  required int height,
}) {
  if (!afterEffects) return null;
  final k = camera != null && camera.enabled
      ? camera
      : scene.enabled
      ? scene
      : null;
  if (k == null) return null;
  // 0x659af9–0x659bfd: the clamps.
  final coverage = math.max(k.coverageBoost, 0.0);
  final nf = math.max(k.nearFalloff, 0.01), ff = math.max(k.farFalloff, 0.01);
  final nearMax = k.nearMax.clamp(0.0, 1.0).toDouble();
  final farMax = k.farMax.clamp(0.0, 1.0).toDouble();
  final near = k.near;
  final far = k.far <= 0 ? clipFar : k.far;
  // 0x659c70–0x659e04: radii from the back buffer's larger side.
  // Before the first paint the size is unknown; the radii don't depend on
  // it (5/m·m).
  final m = width > 0 && height > 0
      ? math.max(width, height).toDouble()
      : 1920.0;
  final frac = _f32(5 / m);
  final denom = math.max(frac, 1e-4);
  final nearBlurry = _f32(-(near - nf)), nearSharp = _f32(-near);
  final farSharp = _f32(-far), farBlurry = _f32(-(far + ff));
  final m02 = _f32(m * 0.2);
  final nearScale = _f32(_f32(frac / _f32(nearBlurry - nearSharp)) * m02);
  final farScale = _f32(_f32(frac / _f32(farSharp - farBlurry)) * m02);
  var nearRadius = _f32(m * frac);
  if (2 > nearRadius) nearRadius = 0;
  return DofParams._(
    nearMax: nearMax,
    farMax: farMax,
    vignetteMax: vignetteMax,
    nearBlurRadiusPixels: nearRadius,
    invNearBlurRadiusPixels: _f32(1 / math.max(nearRadius, 1e-6)),
    maxCocRadiusPixels: 5,
    farRadiusRescale: _f32(frac / denom),
    nearBlurryPlaneZ: nearBlurry,
    nearSharpPlaneZ: nearSharp,
    farSharpPlaneZ: farSharp,
    farBlurryPlaneZ: farBlurry,
    nearScale: nearScale,
    farScale: farScale,
    coverageBoost: coverage,
  );
}

/// The prepare pass's signed circle of confusion for a pixel at planar view
/// depth [z] (ps 5639): > 0 in front of the near sharp plane (up to 1 at the
/// near blurry plane), < 0 behind the far sharp plane (down to −1), 0
/// between. Stored as coc·0.5 + 0.5.
double dofCoc(DofParams p, double z) {
  final n = z - (-p.nearSharpPlaneZ) >= 0
      ? 0.0
      : (math.min(p.nearBlurryPlaneZ, -z) - p.nearSharpPlaneZ) * p.nearScale;
  if (-z - p.farSharpPlaneZ >= 0) return n;
  return (math.max(-z, p.farBlurryPlaneZ) - p.farSharpPlaneZ) * p.farScale;
}
