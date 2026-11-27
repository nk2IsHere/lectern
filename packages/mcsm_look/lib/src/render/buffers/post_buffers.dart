import 'dart:typed_data';

import 'package:mcsm_math/ucrt.dart' as ucrt;
import 'package:prismarine_frame/prismarine_frame.dart';

import '../constant_block.dart';
import '../tonemap_curve.dart';

double _f(double x) => ucrt.r32(x);
double _max0(double v) => v >= 0 ? v : 0;

/// Camera keys the game ships without names, by their symbols (their
/// meaning traced from the camera's key handlers, formats/s2/frame.md
/// "Camera keys").
abstract final class CameraKeys {
  static const dofNear = '07a3cf79cb7694b3';
  static const dofFar = '6f816a37d1b2736e';
  static const dofNearFalloff = '0a4fdb1eac5c5993';
  static const dofFarFalloff = 'b616d291fd67899c';
  static const dofNearMax = 'f13008a477ae9814';
  static const dofFarMax = 'e80f2151b587e5a1';
  static const clipNear = 'a78605bf8a5bb6d9';
  static const clipFar = '68af6db96e0722fb';
}

/// What BufferPost (parameter 13) is built from: the scene agent's and the
/// active camera's keys, the camera's clip planes and field of view, the
/// render settings, the back buffer and the view's target size, and the
/// frame's time step.
class PostFrame {
  const PostFrame({
    required this.scene,
    required this.camera,
    required this.near,
    required this.far,
    required this.fovDegrees,
    required this.width,
    required this.height,
    this.screenWidth = 1280,
    this.screenHeight = 720,
    this.frameDelta = 1 / 30,
    this.prefs = const RenderPrefs(),
  });

  final KeyValue scene, camera;
  final double near, far, fovDegrees;

  /// The view's target (the fill runs once per view: the frame's 1280×720
  /// and the half-size view the glow and depth-of-field passes read).
  final int width, height;

  /// The back buffer, which sizes the depth-of-field blur radii.
  final int screenWidth, screenHeight;

  /// The frame's time step in seconds (scaled game time), which turns the
  /// camera's motion blur intensity into a per-frame one.
  final double frameDelta;
  final RenderPrefs prefs;
}

/// The post parameters the view builds before the fill, in the exe's
/// defaults where a key does not reach them (formats/s2/frame.md
/// "BufferPost"). One object, refilled by each gather ([reset] first).
class _PostParams {
  double levelWhite = 0, levelBlack = 0, levelIntensity = 0, tonemap = 0;

  /// The near and far curves' keys: black, white, pivot, shoulder, toe and
  /// 1 for a negative sign; per channel (r, g, b) the RGB curves', six each.
  final near = Float64List(6), far = Float64List(6);
  final rgbNear = Float64List(18), rgbFar = Float64List(18);

  /// The fill's tonemap solves (solveTonemapInto), nine values each.
  final solved = Float64List(27);
  double bloomThreshold = 0, bloomIntensity = 0;
  double dofNear = 0, dofFar = 0, focusNear = 0, focusFar = 0;
  double nearFalloff = 0, farFalloff = 0, nearMax = 0, farMax = 0;
  double nearBlur = 0, invNearBlur = 0, maxCoc = 0, farRescale = 0;
  double debug = 0, zRange = 0, zNear = 0;
  double nearBlurryZ = 0, nearSharpZ = 0, farSharpZ = 0, farBlurryZ = 0;
  double nearScale = 0, farScale = 0;
  double bokehBrightness = 0.25, bokehDelta = 0.075, bokehBlur = 0.25;
  double bokehMin = 0.005, bokehMax = 0.025;
  double vignetteMax = 0, resolution = 0, farResolution = 0;
  final vignetteTint = Float64List(4);
  double vignetteFalloff = 0, vignetteCenter = 0, vignetteCorners = 0;
  final radialTint = Float64List(4);
  double radialIn = 0, radialOut = 0, radialIntensity = 0, radialScale = 0;
  double far188 = 0, focal = 0, motion = 0, coverage = 0, farBlur = 0;
  bool fovAdjust = false;
  double linearDepthOffset = 0;

  /// Back to a new object's values.
  void reset() {
    levelWhite = levelBlack = levelIntensity = tonemap = 0;
    bloomThreshold = bloomIntensity = 0;
    dofNear = dofFar = focusNear = focusFar = 0;
    nearFalloff = farFalloff = nearMax = farMax = 0;
    nearBlur = invNearBlur = maxCoc = farRescale = 0;
    debug = zRange = zNear = 0;
    nearBlurryZ = nearSharpZ = farSharpZ = farBlurryZ = 0;
    nearScale = farScale = 0;
    bokehBrightness = 0.25;
    bokehDelta = 0.075;
    bokehBlur = 0.25;
    bokehMin = 0.005;
    bokehMax = 0.025;
    vignetteMax = resolution = farResolution = 0;
    vignetteFalloff = vignetteCenter = vignetteCorners = 0;
    radialIn = radialOut = radialIntensity = radialScale = 0;
    far188 = focal = motion = coverage = farBlur = 0;
    fovAdjust = false;
    linearDepthOffset = 0;
  }
}

/// The one gather's parameters (a frame's post fills use them at once).
final _params = _PostParams();

/// The curves' key names: near then far (the black and white points,
/// pivot, shoulder and toe intensities, sign), made once.
const _curveKeys = [
  [
    'FX Tonemap Black Point',
    'FX Tonemap White Point',
    'FX Tonemap Filmic Pivot',
    'FX Tonemap Filmic Shoulder Intensity',
    'FX Tonemap Filmic Toe Intensity',
    'FX Tonemap Filmic Sign',
  ],
  [
    'FX Tonemap Far Black Point',
    'FX Tonemap Far White Point',
    'FX Tonemap Far Filmic Pivot',
    'FX Tonemap Far Filmic Shoulder Intensity',
    'FX Tonemap Far Filmic Toe Intensity',
    'FX Tonemap Far Filmic Sign',
  ],
];

/// The RGB curves' key names, near then far, and each key's default.
const _rgbKeys = [
  [
    'FX Tonemap RGB Black Points',
    'FX Tonemap RGB White Points',
    'FX Tonemap RGB Pivots',
    'FX Tonemap RGB Shoulder Intensities',
    'FX Tonemap RGB Toe Intensities',
    'FX Tonemap RGB Signs',
  ],
  [
    'FX Tonemap RGB Far Black Points',
    'FX Tonemap RGB Far White Points',
    'FX Tonemap RGB Far Pivots',
    'FX Tonemap RGB Far Shoulder Intensities',
    'FX Tonemap RGB Far Toe Intensities',
    'FX Tonemap RGB Far Signs',
  ],
];
const _rgbDefaults = [0.0, 1.0, 0.5, 0.0, 0.0, 1.0];

/// One curve's keys into [out] (black 0, white 1, pivot 0.5, shoulder and
/// toe 0 by default).
void _curveInto(KeyValue s, List<String> n, Float64List out) {
  out
    ..[0] = _max0(_f(keyFloat(s, n[0], 0)))
    ..[1] = _max1e6(_f(keyFloat(s, n[1], 1)))
    ..[2] = _f(keyFloat(s, n[2], 0.5))
    ..[3] = _f(keyFloat(s, n[3], 0))
    ..[4] = _f(keyFloat(s, n[4], 0))
    ..[5] = keyFloat(s, n[5], 1) < 0 ? 1 : 0;
}

double _max1e6(double v) => _f(v - _f(1e-6)) >= 0 ? v : _f(1e-6);

/// Element [i] of key value [v] as keyVector reads it, else [d].
double _at(Object? v, int i, double d) =>
    v is List && i < v.length && v[i] is num ? (v[i] as num).toDouble() : d;

/// The three RGB curves' keys into [out], six per channel.
void _rgbInto(KeyValue s, List<String> n, Float64List out) {
  for (var k = 0; k < 6; k++) {
    final v = s(n[k]), d = _rgbDefaults[k];
    for (var i = 0; i < 3; i++) {
      final x = _f(_at(v, i, d));
      out[i * 6 + k] = k == 5 ? (x < 0 ? 1 : 0) : _max0(x);
    }
  }
}

/// A tint key (four values, [d] by default) into [out], each to float32.
void _tintInto(KeyValue keys, String key, List<double> d, Float64List out) {
  final v = keys(key);
  for (var i = 0; i < 4; i++) {
    out[i] = _f(_at(v, i, d[i]));
  }
}

/// [gammaToLinear] in place.
void _toLinear(Float64List c) {
  for (var i = 0; i < 3; i++) {
    c[i] = ucrt.powf(_f(c[i]), _f(2.2));
  }
  c[3] = _f(c[3]);
}

/// "Render - … DoF Blur Radius" clamp of a blur radius in pixels.
double _clampBlur(double r, RenderPrefs prefs) {
  final q = prefs.dofQuality;
  final high = _f(prefs.dofMaxBlur[2]);
  double clampTo(double x, double m) {
    final v = x >= 0 ? x : 0.0;
    return _f(v - m) >= 0 ? m : v;
  }

  if (prefs.dofClampRescale) {
    var t = _f(r / high);
    if (!(t >= 0)) t = 0;
    final u = _f(t - 1) >= 0 ? 1.0 : t;
    if (q == 0) return 0;
    if (q == 3) return clampTo(r, high);
    if (q != 1 && q != 2) return r;
    final m = _f(prefs.dofMaxBlur[q - 1]);
    return clampTo(_f(m * u), m);
  }
  if (q < 1 || q > 3) return r;
  return clampTo(r, _f(prefs.dofMaxBlur[q - 1]));
}

_PostParams _gather(PostFrame f) {
  final s = f.scene, c = f.camera;
  final p = _params..reset();
  p.levelWhite = _f(keyFloat(s, 'FX Levels White Point', 1));
  p.levelBlack = _f(keyFloat(s, 'FX Levels Black Point', 0));
  p.levelIntensity = _f(keyFloat(s, 'FX Levels Intensity', 1));
  final tonemap = _f(keyFloat(s, 'FX Tonemap Intensity', 0));
  p.tonemap = -tonemap >= 0 ? 0.0 : tonemap;
  _curveInto(s, _curveKeys[0], p.near);
  _curveInto(s, _curveKeys[1], p.far);
  _rgbInto(s, _rgbKeys[0], p.rgbNear);
  _rgbInto(s, _rgbKeys[1], p.rgbFar);
  p.bloomThreshold = _f(keyFloat(s, 'FX Bloom Threshold', 1));
  p.bloomIntensity = _f(keyFloat(s, 'FX Bloom Intensity', 0));
  _tintInto(c, 'FX Radial Blur Tint', const [1, 1, 1, 1], p.radialTint);
  p.radialTint[3] = _clampTo(
    _f(keyFloat(c, 'FX Radial Blur Tint Intensity', 1)),
    2,
  );
  p.radialIn = _clampTo(_f(keyFloat(c, 'FX Radial Blur In Radius', 0)), 1);
  p.radialOut = _clampTo(_f(keyFloat(c, 'FX Radial Blur Out Radius', 1)), 1);
  p.radialIntensity = _clampTo(
    _f(keyFloat(c, 'FX Radial Blur Intensity', 1)),
    2,
  );
  p.radialScale = _max0(_f(keyFloat(c, 'FX Radial Blur Scale', 0)));
  p.motion = _f(keyFloat(c, 'FX Motion Blur Intensity', 1));
  p.far188 = _f(f.far);
  final fov = _f(
    _f(_f(f.fovDegrees) * _f(keyFloat(c, 'Field of View Scale', 1))) *
        _f(0.01745329238474369),
  );
  p.focal = _f(1 / _f(ucrt.tanf(_f(fov * 0.5)) * 2));
  p.linearDepthOffset = _f(keyFloat(s, 'FX Force Linear Depth Offset', 0));
  _dof(f, p);
  _tintInto(s, 'FX Vignette Tint', const [0, 0, 0, 1], p.vignetteTint);
  p.vignetteFalloff = _f(keyFloat(s, 'FX Vignette Falloff', 0));
  p.vignetteCenter = _f(keyFloat(s, 'FX Vignette Center', 0));
  p.vignetteCorners = _f(keyFloat(s, 'FX Vignette Corners', 0));
  _toLinear(p.radialTint);
  _toLinear(p.vignetteTint);
  return p;
}

/// [v] from 0 up to [hi].
double _clampTo(double v, double hi) {
  final x = v >= 0 ? v : 0.0;
  return _f(x - hi) >= 0 ? hi : x;
}

/// The depth-of-field block: the camera's keys when its "Depth Of Field
/// Enabled" is set, else the scene's FX DOF keys when theirs is; with
/// neither, or the DOF quality setting off, the block keeps its defaults.
void _dof(PostFrame f, _PostParams p) {
  final s = f.scene, c = f.camera, prefs = f.prefs;
  if (keyBool(c, 'Depth Of Field Enabled', false)) {
    p.dofNear = _f(keyFloat(c, CameraKeys.dofNear, 2));
    p.dofFar = _f(keyFloat(c, CameraKeys.dofFar, 4));
    p.nearFalloff = _f(keyFloat(c, CameraKeys.dofNearFalloff, 1));
    p.farFalloff = _f(keyFloat(c, CameraKeys.dofFarFalloff, 4));
    p.nearMax = _f(keyFloat(c, CameraKeys.dofNearMax, 1));
    p.farMax = _f(keyFloat(c, CameraKeys.dofFarMax, 1));
    p.debug = _f(keyFloat(c, 'Depth Of Field Debug', 0));
    p.coverage = _f(keyFloat(c, 'Depth Of Field Coverage Boost', 1.5));
  } else if (keyBool(s, 'FX DOF Enabled', false)) {
    p.dofNear = _f(keyFloat(s, 'FX DOF Near', 2));
    p.dofFar = _f(keyFloat(s, 'FX DOF Far', 8));
    p.nearFalloff = _f(keyFloat(s, 'FX DOF Near Falloff', 1));
    p.farFalloff = _f(keyFloat(s, 'FX DOF Far Falloff', 10));
    p.nearMax = _f(keyFloat(s, 'FX DOF Near Max', 1));
    p.farMax = _f(keyFloat(s, 'FX DOF Far Max', 1));
    p.debug = _f(keyFloat(s, 'FX DOF Debug', 0));
    p.coverage = _f(keyFloat(s, 'FX DOF Coverage Boost', 1.5));
  } else {
    return;
  }
  final q = prefs.dofQuality;
  if (q == 0) return;
  p.bokehBlur = _f(keyFloat(c, 'Bokeh Blur Threshold', 0.25));
  p.bokehBrightness = _f(keyFloat(c, 'Bokeh Brightness Threshold', 0.25));
  p.bokehMin = _f(keyFloat(c, 'Bokeh Min Size', 0.005));
  p.bokehMax = _f(keyFloat(c, 'Bokeh Max Size', 0.025));
  final one = 1.0, small = _f(0.01), tiny = _f(1e-6);
  var cov = _f(p.coverage - one) >= 0 ? one : p.coverage;
  if (!(_f(cov - p.coverage) >= 0)) cov = p.coverage;
  p.coverage = -cov >= 0 ? 0 : cov;
  if (_f(small - p.nearFalloff) >= 0) p.nearFalloff = small;
  if (_f(small - p.farFalloff) >= 0) p.farFalloff = small;
  final farMaxIn = p.farMax;
  double unit(double v) {
    final x = _f(one - v) >= 0 ? v : one;
    return _f(x - small) >= 0 ? x : small;
  }

  p.farMax = unit(p.farMax);
  p.nearMax = unit(p.nearMax);
  if (!(p.dofFar > 0)) p.dofFar = p.far188;
  var nearWidth = _f(0.025), farWidth = _f(0.05);
  if (q >= 1 && q <= 3) {
    p.resolution = p.farResolution = _f(0.25 * q);
    nearWidth = _f(prefs.dofNearGauss[q - 1]);
    farWidth = _f(prefs.dofFarGauss[q - 1]);
  }
  final a = _f(_f(f.screenWidth.toDouble()) * p.resolution);
  final b = _f(_f(f.screenHeight.toDouble()) * p.resolution);
  final px = _f(a - b) >= 0 ? a : b;
  if (keyBool(c, 'Use High Quality DOF', false)) {
    var m = _f(p.farMax - 0.5) >= 0 ? 0.5 : p.farMax;
    m = _f(m * 2);
    if (!(m >= 0)) m = 0;
    final r = _f(m * _f(px * farWidth));
    p.farBlur = -r >= 0 ? 0 : r;
    var n = p.nearMax >= 0 ? p.nearMax : 0.0;
    n = _f(n * _f(_f(nearWidth * 0.5) * px));
    p.nearBlur = -n >= 0 ? 0 : n;
  }
  p.farBlur = _clampBlur(p.farBlur, prefs);
  p.nearBlur = _clampBlur(p.nearBlur, prefs);
  final inv = _f(1 / px);
  final nearPx = _f(inv * p.nearBlur), farPx = _f(inv * p.farBlur);
  final maxCoc = _f(p.farBlur - p.nearBlur) >= 0 ? p.farBlur : p.nearBlur;
  p.maxCoc = maxCoc;
  final r = _f(0.1) - farMaxIn >= 0 ? farMaxIn : _f(0.1);
  p.farRescale = _f(r * 10);
  p.zNear = _f(f.near);
  p.zRange = _f(p.far188 - p.zNear);
  final negNear = -p.dofNear;
  p.nearSharpZ = negNear;
  var nearSpan = -_f(p.dofNear - p.nearFalloff);
  p.nearBlurryZ = nearSpan;
  final farBlurry = -_f(p.farFalloff + p.dofFar);
  p.farSharpZ = -p.dofFar;
  p.farBlurryZ = farBlurry;
  nearSpan = _f(nearSpan - negNear);
  if (!(_f(nearSpan - tiny) >= 0)) nearSpan = tiny;
  final coc = _f(maxCoc - tiny) >= 0 ? maxCoc : tiny;
  p.nearScale = _f(_f(nearPx / nearSpan) * _f(px / coc));
  var farSpan = _f(-p.dofFar - farBlurry);
  if (!(_f(farSpan - tiny) >= 0)) farSpan = tiny;
  p.farScale = _f(_f(farPx / farSpan) * _f(px / coc));
  p.invNearBlur = _f(1 / (_f(p.nearBlur - tiny) >= 0 ? p.nearBlur : tiny));
  p.fovAdjust = keyBool(s, 'FX DOF FOV Adjust Enabled', false);
  // "FX DOF Auto Focus Enabled" would set the focus planes from the scene's
  // focus query, which is not ported (formats/s2/frame.md open items).
  p.vignetteMax = _f(keyFloat(s, 'FX DOF Vignette Max', 1));
}

/// BufferPost for one view, as the exe's post fill writes it
/// (formats/s2/frame.md "BufferPost"); [members] is the buffer's member
/// table (ShaderIndex.members[13]). sDofStrength is not written by the
/// fill and stays zero.
///
/// [gathered]: [postGather] of a frame with the same keys, clip range,
/// field of view and prefs (the full and half size blocks read the keys
/// once). The block is filled in scratch and kept per member table and size
/// while its bytes hold (perf: two gathers and two blocks a frame).
Uint8List buildBufferPost(
  PostFrame frame,
  Map<String, BufferMember> members, {
  Object? gathered,
  int? ring,
}) {
  final p = gathered as _PostParams? ?? _gather(frame);
  final b = ConstantBlock.scratch(members);
  final tiny = _f(1e-6), small = _f(0.01);
  final rw = _f(1 / _f(frame.width.toDouble()));
  final rh = _f(1 / _f(frame.height.toDouble()));
  final farClip = _f(p.far188 - tiny) >= 0 ? p.far188 : tiny;
  final invFar = _f(1 / farClip);
  final levelScalar = _f(1 / _f(p.levelWhite - p.levelBlack));
  final levelAdder = -_f(levelScalar * p.levelBlack);
  final black = p.near[0], white = p.near[1];
  if (p.tonemap > small) {
    final t = _f(1 / (_f(p.tonemap - small) >= 0 ? p.tonemap : small));
    final x = _f(t + white);
    final a = _f(x / _f(white - black));
    b.put4('sTonemapParams', a, _f(x - _f(a * white)), 0, t);
  } else {
    final t = _f(1 / _f(white - black));
    final o = -_f(t * black);
    b.put4('sTonemapParams', o, o, o, t);
  }
  final c = p.solved;
  _solve(p.near, 0, c);
  b
    ..put4('sTonemapToeCoeff', c[0], c[1], c[2], c[3])
    ..put('sTonemapCutoff', c[8])
    ..put4(
      'sTonemapShoulderCoeff',
      _f(c[4] - c[0]),
      _f(c[5] - c[1]),
      _f(c[6] - c[2]),
      _f(c[7] - c[3]),
    );
  _solve(p.far, 0, c);
  b
    ..put4('sTonemapFarToeCoeff', c[0], c[1], c[2], c[3])
    ..put('sTonemapFarCutoff', c[8])
    ..put4(
      'sTonemapFarShoulderCoeff',
      _f(c[4] - c[0]),
      _f(c[5] - c[1]),
      _f(c[6] - c[2]),
      _f(c[7] - c[3]),
    );
  b
    ..put3('sTonemapRGBWhitePoint', white, white, white)
    ..put('sTonemapWhitePoint', white);
  final farWhite = p.far[1];
  b
    ..put3('sTonemapRGBFarWhitePoint', farWhite, farWhite, farWhite)
    ..put('sTonemapFarWhitePoint', farWhite);
  _rgbCurves(b, p.rgbNear, c, _rgbNames[0]);
  _rgbCurves(b, p.rgbFar, c, _rgbNames[1]);
  b.put('sLevelScalar', levelScalar);
  b.put('sLevelAdder', levelAdder);
  final intensity = _f(p.levelIntensity - small) >= 0
      ? p.levelIntensity
      : small;
  b.put('sLevelIntensity', _f(1 / intensity));
  b.put('sScreenSpaceDepthScale', 1);
  b.put('sScreenSpaceDepthOffset', 0);
  var nearRamp = _f(
    p.far188 / (_f(p.nearFalloff - tiny) >= 0 ? p.nearFalloff : tiny),
  );
  var farRamp = _f(
    p.far188 / (_f(p.farFalloff - tiny) >= 0 ? p.farFalloff : tiny),
  );
  if (p.fovAdjust) {
    final milli = _f(0.001);
    final k = _f(1 / (_f(p.focal - milli) >= 0 ? p.focal : milli));
    nearRamp = _f(nearRamp * k);
    farRamp = _f(farRamp * k);
  }
  b.put('sDepthOfFieldNear', _f(_f(p.dofNear + p.focusNear) * invFar));
  b.put('sDepthOfFieldNearRamp', nearRamp);
  b.put('sDepthOfFieldFarRamp', farRamp);
  b.put('sDepthOfFieldFar', _f(_f(p.dofFar + p.focusFar) * invFar));
  b.put('sDepthOfFieldNearMax', p.nearMax);
  b.put('sDepthOfFieldFarMax', p.farMax);
  b.put('sDepthOfFieldVignetteMax', p.vignetteMax);
  b.put('sDofResolutionFraction', p.resolution);
  b.put('sDofFarResolutionFraction', p.farResolution);
  b.put('sDofNearBlurRadiusPixels', p.nearBlur);
  b.put('sDofInvNearBlurRadiusPixels', p.invNearBlur);
  b.put('sDofMaxCocRadiusPixels', p.maxCoc);
  b.put('sBokehBrightnessDeltaThreshold', p.bokehDelta);
  b.put('sBokehBrightnessThreshold', p.bokehBrightness);
  b.put('sBokehBlurThreshold', p.bokehBlur);
  b.put('sBokehMinSize', p.bokehMin);
  b.put('sBokehMaxSize', p.bokehMax);
  b.put('sForceLinearDepthOffset', p.linearDepthOffset);
  b.put('sZNearClip', p.zNear);
  b.put('sDofFarRadiusRescale', p.farRescale);
  b.put('sDofDebug', p.debug);
  b.put('sZRange', p.zRange);
  b.put('sDofNearBlurryPlaneZ', p.nearBlurryZ);
  b.put('sDofNearSharpPlaneZ', p.nearSharpZ);
  b.put('sDofFarSharpPlaneZ', p.farSharpZ);
  b.put('sDofFarBlurryPlaneZ', p.farBlurryZ);
  b.put('sDofNearScale', p.nearScale);
  b.put('sDofFarScale', p.farScale);
  b.put('sDofCoverageBoost', p.coverage);
  b.put('sDofFarBlurRadius', p.farBlur);
  b.put('sVignetteFalloff', p.vignetteFalloff);
  b.put('sVignetteStart', p.vignetteCenter);
  b.put('sVignetteRange', _max0(_f(p.vignetteCorners - p.vignetteCenter)));
  final vt = p.vignetteTint, rt = p.radialTint;
  b
    ..put4('sVignetteTint', vt[0], vt[1], vt[2], vt[3])
    ..put4('sRadialBlurTint', rt[0], rt[1], rt[2], rt[3]);
  b.put('sRadialBlurInRadius', p.radialIn);
  final delta = _f(p.radialOut - p.radialIn);
  b.put(
    'sRadialBlurInvDeltaRadius',
    _f(1 / (_f(delta - tiny) >= 0 ? delta : tiny)),
  );
  b.put('sRadialBlurScale', p.radialScale);
  b.put('sRadialBlurIntensity', p.radialIntensity);
  b.put('sBloomThreshold', p.bloomThreshold);
  b.put('sBloomIntensity', p.bloomIntensity);
  var step = _f(_f(frame.frameDelta) * 60);
  if (!(_f(step - tiny) >= 0)) step = tiny;
  var motion = _f(p.motion / step);
  if (!(motion >= 0)) motion = 0;
  b.put('sMotionBlurIntensity', _f(motion - 1) >= 0 ? 1 : motion);
  b
    ..put4(
      'sFxaaConsoleRcpFrameOpt',
      _f(rw * -0.5),
      _f(rh * -0.5),
      _f(rw * 0.5),
      _f(rh * 0.5),
    )
    ..put4(
      'sFxaaConsoleRcpFrameOpt2',
      _f(rw * -2),
      _f(rh * -2),
      _f(rw * 2),
      _f(rh * 2),
    )
    ..put4(
      'sFxaaConsole360RcpFrameOpt2',
      _f(rw * 8),
      _f(rh * 8),
      _f(rw * -4),
      _f(rh * -4),
    )
    ..put4('sFxaaConsole360ConstDir', 1, -1, 0.25, -0.25);
  final key = frame.width << 16 | frame.height;
  // In a ring per member table and size for the frame [ring] (its blocks
  // are bound by the full-screen keep, which compares and copies them).
  if (ring != null) {
    final r = (_rings[members] ??= {})[key] ??= BlockRing();
    if (r.give(b.bytes, ring, overwrite: false) case final bytes?) {
      return bytes;
    }
  }
  final kept = _keptPost[members] ??= {};
  final had = kept[key];
  if (had != null && had.sameAs(b)) return had.bytes;
  return (kept[key] = ConstantBlock(
    members,
  )..scalars.setAll(0, b.scalars)).bytes;
}

final _keptPost = Expando<Map<int, ConstantBlock>>('kept post blocks');
final _rings = Expando<Map<int, BlockRing>>('post block rings');

/// Curve keys [k] (from [at]) solved into [out].
void _solve(Float64List k, int at, Float64List out) => solveTonemapInto(
  k[at],
  k[at + 1],
  k[at + 2],
  k[at + 3],
  k[at + 4],
  k[at + 5] != 0,
  out,
);

/// The RGB curves of [keys] (three, six keys each) into their members
/// [names] (toe coefficients, shoulder coefficients, cutoffs), solved in
/// [c] (27 values).
void _rgbCurves(
  ConstantBlock b,
  Float64List keys,
  Float64List c,
  List<String> names,
) {
  for (var i = 0; i < 3; i++) {
    solveTonemapInto(
      keys[i * 6],
      keys[i * 6 + 1],
      keys[i * 6 + 2],
      keys[i * 6 + 3],
      keys[i * 6 + 4],
      keys[i * 6 + 5] != 0,
      _rgbSolved[i],
    );
  }
  final r = _rgbSolved[0], g = _rgbSolved[1], bl = _rgbSolved[2];
  for (var j = 0; j < 4; j++) {
    b
      ..put3(names[0], r[j], g[j], bl[j], element: j)
      ..put3(
        names[1],
        _f(r[4 + j] - r[j]),
        _f(g[4 + j] - g[j]),
        _f(bl[4 + j] - bl[j]),
        element: j,
      );
  }
  b.put3(names[2], r[8], g[8], bl[8]);
}

final _rgbSolved = [Float64List(9), Float64List(9), Float64List(9)];

const _rgbNames = [
  ['sTonemapRGBToeCoeffs', 'sTonemapRGBShoulderCoeffs', 'sTonemapRGBCutoffs'],
  [
    'sTonemapRGBFarToeCoeffs',
    'sTonemapRGBFarShoulderCoeffs',
    'sTonemapRGBFarCutoffs',
  ],
];

/// The keys' part of BufferPost for [f] (buildBufferPost's `gathered`).
Object postGather(PostFrame f) => _gather(f);
