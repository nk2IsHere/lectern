import 'package:mcsm_math/ucrt.dart' as ucrt;

import '../constant_block.dart';
import '../tonemap_curve.dart';
import 'scene_buffers.dart' show gammaToLinear;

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
/// "BufferPost").
class _PostParams {
  double levelWhite = 0, levelBlack = 0, levelIntensity = 0, tonemap = 0;
  late TonemapKeys near, far;
  late List<TonemapKeys> rgbNear, rgbFar;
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
  List<double> vignetteTint = [0, 0, 0, 1];
  double vignetteFalloff = 0, vignetteCenter = 0, vignetteCorners = 0;
  List<double> radialTint = [0, 0, 0, 1];
  double radialIn = 0, radialOut = 0, radialIntensity = 0, radialScale = 0;
  double far188 = 0, focal = 0, motion = 0, coverage = 0, farBlur = 0;
  bool fovAdjust = false;
  double linearDepthOffset = 0;
}

TonemapKeys _curve(KeyValue s, String pre, List<double> d) => TonemapKeys(
  _max0(_f(keyFloat(s, 'FX Tonemap ${pre}Black Point', d[0]))),
  _max1e6(_f(keyFloat(s, 'FX Tonemap ${pre}White Point', d[1]))),
  _f(keyFloat(s, 'FX Tonemap ${pre}Filmic Pivot', d[2])),
  _f(keyFloat(s, 'FX Tonemap ${pre}Filmic Shoulder Intensity', d[3])),
  _f(keyFloat(s, 'FX Tonemap ${pre}Filmic Toe Intensity', d[4])),
  negative: keyFloat(s, 'FX Tonemap ${pre}Filmic Sign', 1) < 0,
);

double _max1e6(double v) => _f(v - _f(1e-6)) >= 0 ? v : _f(1e-6);

List<TonemapKeys> _rgb(KeyValue s, String pre) {
  List<double> v(String k, double d) => [
    for (final x in keyVector(s, 'FX Tonemap RGB $pre$k', [d, d, d])) _f(x),
  ];
  final b = v('Black Points', 0), w = v('White Points', 1);
  final p = v('Pivots', 0.5), sh = v('Shoulder Intensities', 0);
  final t = v('Toe Intensities', 0), sg = v('Signs', 1);
  return [
    for (var i = 0; i < 3; i++)
      TonemapKeys(
        _max0(b[i]),
        _max0(w[i]),
        _max0(p[i]),
        _max0(sh[i]),
        _max0(t[i]),
        negative: sg[i] < 0,
      ),
  ];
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
  final p = _PostParams();
  p.levelWhite = _f(keyFloat(s, 'FX Levels White Point', 1));
  p.levelBlack = _f(keyFloat(s, 'FX Levels Black Point', 0));
  p.levelIntensity = _f(keyFloat(s, 'FX Levels Intensity', 1));
  final tonemap = _f(keyFloat(s, 'FX Tonemap Intensity', 0));
  p.tonemap = -tonemap >= 0 ? 0.0 : tonemap;
  p.near = _curve(s, '', const [0, 1, 0.5, 0, 0]);
  p.far = _curve(s, 'Far ', const [0, 1, 0.5, 0, 0]);
  p.rgbNear = _rgb(s, '');
  p.rgbFar = _rgb(s, 'Far ');
  p.bloomThreshold = _f(keyFloat(s, 'FX Bloom Threshold', 1));
  p.bloomIntensity = _f(keyFloat(s, 'FX Bloom Intensity', 0));
  p.radialTint = [
    for (final v in keyVector(c, 'FX Radial Blur Tint', const [1, 1, 1, 1]))
      _f(v),
  ];
  double clamp(double v, double hi) {
    final x = v >= 0 ? v : 0.0;
    return _f(x - hi) >= 0 ? hi : x;
  }

  p.radialTint[3] = clamp(
    _f(keyFloat(c, 'FX Radial Blur Tint Intensity', 1)),
    2,
  );
  p.radialIn = clamp(_f(keyFloat(c, 'FX Radial Blur In Radius', 0)), 1);
  p.radialOut = clamp(_f(keyFloat(c, 'FX Radial Blur Out Radius', 1)), 1);
  p.radialIntensity = clamp(_f(keyFloat(c, 'FX Radial Blur Intensity', 1)), 2);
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
  p.vignetteTint = [
    for (final v in keyVector(s, 'FX Vignette Tint', const [0, 0, 0, 1])) _f(v),
  ];
  p.vignetteFalloff = _f(keyFloat(s, 'FX Vignette Falloff', 0));
  p.vignetteCenter = _f(keyFloat(s, 'FX Vignette Center', 0));
  p.vignetteCorners = _f(keyFloat(s, 'FX Vignette Corners', 0));
  p.radialTint = gammaToLinear(p.radialTint);
  p.vignetteTint = gammaToLinear(p.vignetteTint);
  return p;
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
ConstantBlock buildBufferPost(
  PostFrame frame,
  Map<String, BufferMember> members, {
  Object? gathered,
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
  final black = p.near.black, white = p.near.white;
  if (p.tonemap > small) {
    final t = _f(1 / (_f(p.tonemap - small) >= 0 ? p.tonemap : small));
    final x = _f(t + white);
    final a = _f(x / _f(white - black));
    b.set('sTonemapParams', [a, _f(x - _f(a * white)), 0, t]);
  } else {
    final t = _f(1 / _f(white - black));
    final o = -_f(t * black);
    b.set('sTonemapParams', [o, o, o, t]);
  }
  final near = solveTonemap(p.near), far = solveTonemap(p.far);
  List<double> less(List<double> x, List<double> y) => [
    for (var i = 0; i < 4; i++) _f(x[i] - y[i]),
  ];
  b.set('sTonemapToeCoeff', near.toe);
  b.put('sTonemapCutoff', near.cutoff);
  b.set('sTonemapShoulderCoeff', less(near.shoulder, near.toe));
  b.set('sTonemapFarToeCoeff', far.toe);
  b.put('sTonemapFarCutoff', far.cutoff);
  b.set('sTonemapFarShoulderCoeff', less(far.shoulder, far.toe));
  b.set('sTonemapRGBWhitePoint', [white, white, white]);
  b.put('sTonemapWhitePoint', white);
  final farWhite = p.far.white;
  b.set('sTonemapRGBFarWhitePoint', [farWhite, farWhite, farWhite]);
  b.put('sTonemapFarWhitePoint', farWhite);
  for (final (keys, pre) in [(p.rgbNear, ''), (p.rgbFar, 'Far')]) {
    final c = [for (final k in keys) solveTonemap(k)];
    for (var j = 0; j < 4; j++) {
      b.set('sTonemapRGB${pre}ToeCoeffs', [
        for (final x in c) x.toe[j],
      ], element: j);
      b.set('sTonemapRGB${pre}ShoulderCoeffs', [
        for (final x in c) _f(x.shoulder[j] - x.toe[j]),
      ], element: j);
    }
    b.set('sTonemapRGB${pre}Cutoffs', [for (final x in c) x.cutoff]);
  }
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
  b.set('sVignetteTint', p.vignetteTint);
  b.set('sRadialBlurTint', p.radialTint);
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
  b.set('sFxaaConsoleRcpFrameOpt', [
    _f(rw * -0.5), _f(rh * -0.5), _f(rw * 0.5), _f(rh * 0.5), //
  ]);
  b.set('sFxaaConsoleRcpFrameOpt2', [
    _f(rw * -2), _f(rh * -2), _f(rw * 2), _f(rh * 2), //
  ]);
  b.set('sFxaaConsole360RcpFrameOpt2', [
    _f(rw * 8), _f(rh * 8), _f(rw * -4), _f(rh * -4), //
  ]);
  b.set('sFxaaConsole360ConstDir', [1, -1, 0.25, -0.25]);
  final kept = _keptPost[members] ??= {};
  final key = frame.width << 16 | frame.height;
  final had = kept[key];
  if (had != null && had.sameAs(b)) return had;
  return kept[key] = ConstantBlock(members)..scalars.setAll(0, b.scalars);
}

final _keptPost = Expando<Map<int, ConstantBlock>>('kept post blocks');

/// The keys' part of BufferPost for [f] (buildBufferPost's `gathered`).
Object postGather(PostFrame f) => _gather(f);
