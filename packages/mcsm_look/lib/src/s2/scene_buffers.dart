import 'package:mcsm_math/ucrt.dart' as ucrt;

import 'constant_block.dart';

double _f(double x) => ucrt.r32(x);

/// The exe's sRGB-to-linear step on a colour's first three channels:
/// `powf(c, 2.2f)` each, always taken on PC, where linear lighting is on
/// (formats/s2/frame.md "Colours").
List<double> s2Linear(List<double> c) => [
  for (var i = 0; i < c.length; i++)
    i < 3 ? ucrt.powf(_f(c[i]), _f(2.2)) : _f(c[i]),
];

/// What BufferScene (parameter 1) is built from for one frame: the scene
/// agent's keys, the active camera's (its FX Color keys override the
/// scene's colour plane), the render settings and the frame's state.
class S2SceneFrame {
  const S2SceneFrame({
    required this.scene,
    required this.camera,
    required this.sceneTime,
    this.prefs = const S2RenderPrefs(),
    this.shadowAtlasResolution = 1024,
    this.hdrTargets = true,
  });

  final S2KeyValue scene, camera;

  /// The scene's own clock (seconds), sMaterialSceneTime.
  final double sceneTime;
  final S2RenderPrefs prefs;

  /// The moment shadow atlas's side in texels (the renderer's, 1024 on PC).
  final int shadowAtlasResolution;

  /// Whether the renderer draws to HDR targets (on PC); with the scene's
  /// "After Effects Enabled" it picks sHDRRange 6 over 1.
  final bool hdrTargets;
}

/// The view's 3D scene parameters before the fill (its order: fog colour,
/// colour plane, shadow colour, shadow biases, atlas, NPR, levels, time).
class _SceneParams {
  List<double> fog = [0, 0, 0, 0], plane = [0, 0, 0, 0], shadow = [0, 0, 0];
  double fogNear = 0, fogFar = 0;
  double momentBias = 0, depthBias = 0, bleed = 0;
  double cinMomentBias = 0, cinDepthBias = 0, cinBleed = 0;
  bool hdr = false;
  int atlas = 0;
  double nprFalloff = 0, nprBias = 0, nprAlphaFalloff = 0, nprAlphaBias = 0;
  double levelWhite = 1, levelBlack = 0, levelIntensity = 1, time = 0;
}

_SceneParams _gather(S2SceneFrame f) {
  final s = f.scene, c = f.camera;
  final p = _SceneParams();
  if (s2Bool(s, 'Fog Enabled', false)) {
    final col = s2Vector(s, 'Fog Color', const [1, 1, 1, 1]);
    p.fog = s2Linear([
      col[0],
      col[1],
      col[2],
      _f(_f(s2Float(s, 'Fog Alpha', 1)) * _f(col[3])),
    ]);
    p.fogNear = _f(s2Float(s, 'Fog Near Plane', 0));
    p.fogFar = _f(s2Float(s, 'Fog Far Plane', 0));
  }
  // The camera's FX Color keys reach the scene as an override that wins
  // over the scene's own (formats/s2/frame.md "BufferScene").
  final camColor = s2Bool(c, 'FX Color Enabled', false);
  if (camColor || s2Bool(s, 'FX Color Enabled', false)) {
    final from = camColor ? c : s;
    final tint = s2Vector(from, 'FX Color Tint', const [1, 1, 1, 1]);
    p.plane = s2Linear([
      tint[0],
      tint[1],
      tint[2],
      s2Float(from, 'FX Color Opacity', 0),
    ]);
  }
  p.shadow = s2Linear(s2Vector(s, 'Shadow Color', const [0, 0, 0], n: 3));
  p.momentBias = _f(s2Float(s, 'LightEnv Shadow Moment Bias', 0));
  p.depthBias = _f(s2Float(s, 'LightEnv Shadow Depth Bias', 0));
  p.bleed = _f(s2Float(s, 'LightEnv Shadow Light Bleed Reduction', 0));
  p.cinMomentBias = _f(s2Float(s, 'LightCin Shadow Moment Bias', 0));
  p.cinDepthBias = _f(s2Float(s, 'LightCin Shadow Depth Bias', 0));
  p.cinBleed = _f(s2Float(s, 'LightCin Shadow Light Bleed Reduction', 0));
  p.atlas = f.shadowAtlasResolution;
  p.hdr = f.hdrTargets && s2Bool(s, 'After Effects Enabled', true);
  p.nprFalloff = _f(s2Float(s, 'NPR Lines Falloff', 0));
  p.nprBias = _f(s2Float(s, 'NPR Lines Bias', 0));
  p.nprAlphaFalloff = _f(s2Float(s, 'NPR Lines Alpha Falloff', 0));
  p.nprAlphaBias = _f(s2Float(s, 'NPR Lines Alpha Bias', 0));
  p.levelWhite = _f(f.prefs.levelWhite);
  p.levelBlack = _f(f.prefs.levelBlack);
  p.levelIntensity = _f(f.prefs.levelIntensity);
  p.time = _f(f.sceneTime);
  return p;
}

/// sTetrahedralMatrices: the four tetrahedral shadow projections' first,
/// second and fourth columns, which the exe builds once at start from
/// fixed cameras (yaw 0, π, ∓π/2 at pitch ±0.4777); bits as its buffer
/// holds them (formats/s2/frame.md "BufferScene").
const _tetrahedral = [
  0xbe1ca3b1, 0xbe6b5de8, 0x3ee358cf, 0, 0, 0xbee471ba, 0x3eaa034d, 0, //
  0, 0xbeeb5de8, 0x3f6358cf, 0, 0xbe1ca3b4, 0xbe6b5de7, 0xbee358cf, 0,
  0xb2ea9db2, 0xbc5d85c0, 0xbf0e5729, 0, 0xb3a6b9e1, 0xbeeb5de8, 0xbf6358cf, 0,
  0xbeaa034e, 0x3ee471b8, 0xb184dcc8, 0, 0xbee358cf, 0x3e6b5de8, 0xbe1ca3b0, 0,
  0xbf6358cf, 0x3eeb5de8, 0xb326b9e1, 0, 0x3f0e5728, 0x3c5d8600, 0xb3161e48, 0,
  0x3ee358cf, 0x3e6b5de8, 0xbe1ca3b0, 0, 0x3f6358cf, 0x3eeb5de8, 0xb326b9e1, 0,
];

/// sLineSamplingOffsets: the NPR line filter's sixteen taps, the exe's
/// four constant vectors in the order its fill copies them.
const _lineOffsets = [
  0x3e12810c, 0xbe0ba959, 0xbf57dbf3, 0xbe6ae375, //
  0x3ee60129, 0x3f29a0fc, 0x3f59f267, 0xbd608495,
  0xbad5aadc, 0xbf5d4d18, 0xbe3d7c84, 0x3f2a4f42,
  0xbeb96efd, 0x3dbc3167, 0x3f0646f0, 0xbef8dc29,
];

/// BufferScene for one frame, as the exe's view fill writes it
/// (formats/s2/frame.md "BufferScene"); [members] is the buffer's member
/// table (S2ShaderIndex.members[1]).
S2ConstantBlock buildS2BufferScene(
  S2SceneFrame frame,
  Map<String, S2Member> members,
) {
  final p = _gather(frame);
  final b = S2ConstantBlock(members);
  final scalar = _f(1 / _f(p.levelWhite - p.levelBlack));
  b.put('sGlobalLevelScalar', scalar);
  b.put('sGlobalLevelAdder', -_f(p.levelBlack * scalar));
  final intensity = p.levelIntensity - _f(0.01) >= 0
      ? p.levelIntensity
      : _f(0.01);
  b.put('sGlobalLevelIntensity', _f(1 / _f(intensity)));
  final span = _f(p.fogFar - p.fogNear);
  b.set('sFogParams', [
    p.fogNear,
    _f(1 / (_f(1e-6) - span >= 0 ? _f(1e-6) : span)),
  ]);
  b.set('sColorPlaneColor', p.plane);
  b.set('sFogColor', p.fog);
  b.put('sHDRRange', p.hdr ? 6 : 1);
  b.set('sShadowColor', p.shadow.sublist(0, 3));
  b.set('sNPRLineFalloff', [p.nprFalloff]);
  b.set('sNPRLineBias', [p.nprBias]);
  b.set('sNPRLineAlphaFalloff', [p.nprAlphaFalloff]);
  b.set('sNPRLineAlphaBias', [p.nprAlphaBias]);
  final milli = _f(0.001);
  b.set('sShadowMomentDepthBias', [
    _f(p.momentBias * milli),
    _f(p.depthBias * milli),
  ]);
  b.set('sShadowCinMomentDepthBias', [
    _f(p.cinMomentBias * milli),
    _f(p.cinDepthBias * milli),
  ]);
  b.put('sShadowLightBleedReduction', p.bleed);
  b.put('sShadowCinLightBleedReduction', p.cinBleed);
  final atlas = _f(p.atlas.toDouble());
  b.put('sShadowAtlasResolution', atlas);
  b.put('sShadowAtlasInvResolution', _f(1 / atlas));
  b.put('sMaterialSceneTime', p.time);
  b.setBits('sLineSamplingOffsets', _lineOffsets);
  b.put('sBrushMipBias', -1);
  b.setBits('sTetrahedralMatrices', _tetrahedral);
  return b;
}
