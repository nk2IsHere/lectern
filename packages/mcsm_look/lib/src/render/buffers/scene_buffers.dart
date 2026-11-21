import 'dart:typed_data';

import 'package:mcsm_math/ucrt.dart' as ucrt;

import '../constant_block.dart';

double _f(double x) => ucrt.r32(x);

/// The exe's sRGB-to-linear step on a colour's first three channels:
/// `powf(c, 2.2f)` each, always taken on PC, where linear lighting is on
/// (formats/s2/frame.md "Colours").
/// [gammaToLinear] of one colour channel.
double gammaToLinearChannel(double c) => ucrt.powf(_f(c), _f(2.2));

List<double> gammaToLinear(List<double> c) => [
  for (var i = 0; i < c.length; i++)
    i < 3 ? ucrt.powf(_f(c[i]), _f(2.2)) : _f(c[i]),
];

/// What BufferScene (parameter 1) is built from for one frame: the scene
/// agent's keys, the active camera's (its FX Color keys override the
/// scene's colour plane), the render settings and the frame's state.
class SceneBufferFrame {
  const SceneBufferFrame({
    required this.scene,
    required this.camera,
    required this.sceneTime,
    this.prefs = const RenderPrefs(),
    this.shadowAtlasResolution = 1024,
    this.hdrTargets = true,
  });

  final KeyValue scene, camera;

  /// The scene's own clock (seconds), sMaterialSceneTime.
  final double sceneTime;
  final RenderPrefs prefs;

  /// The moment shadow atlas's side in texels (the renderer's, 1024 on PC).
  final int shadowAtlasResolution;

  /// Whether the renderer draws to HDR targets (on PC); with the scene's
  /// "After Effects Enabled" it picks sHDRRange 6 over 1.
  final bool hdrTargets;
}

/// The view's 3D scene parameters before the fill (its order: fog colour,
/// colour plane, shadow colour, shadow biases, atlas, NPR, levels, time).
/// One object, refilled by each gather.
class _SceneParams {
  final fog = Float64List(4), plane = Float64List(4), shadow = Float64List(3);
  double fogNear = 0, fogFar = 0;
  double momentBias = 0, depthBias = 0, bleed = 0;
  double cinMomentBias = 0, cinDepthBias = 0, cinBleed = 0;
  bool hdr = false;
  int atlas = 0;
  double nprFalloff = 0, nprBias = 0, nprAlphaFalloff = 0, nprAlphaBias = 0;
  double levelWhite = 1, levelBlack = 0, levelIntensity = 1, time = 0;
}

final _params = _SceneParams();

/// Element [i] of key value [v] as keyVector reads it, else [d].
double _at(Object? v, int i, double d) =>
    v is List && i < v.length && v[i] is num ? (v[i] as num).toDouble() : d;

/// [gammaToLinear] of a colour's first three channels into [out].
void _linear3(Object? v, double d, Float64List out) {
  for (var i = 0; i < 3; i++) {
    out[i] = ucrt.powf(_f(_at(v, i, d)), _f(2.2));
  }
}

_SceneParams _gather(SceneBufferFrame f) => _gatherOf(
  f.scene,
  f.camera,
  f.sceneTime,
  f.prefs,
  f.shadowAtlasResolution,
  f.hdrTargets,
);

// Into the one kept object, without lists (perf: a gather, its colours and
// key vectors per view a frame).
_SceneParams _gatherOf(
  KeyValue s,
  KeyValue c,
  double sceneTime,
  RenderPrefs prefs,
  int atlas,
  bool hdrTargets,
) {
  final p = _params;
  p.fog.fillRange(0, 4, 0);
  p.plane.fillRange(0, 4, 0);
  p.fogNear = p.fogFar = 0;
  if (keyBool(s, 'Fog Enabled', false)) {
    final col = s('Fog Color');
    _linear3(col, 1, p.fog);
    p.fog[3] = _f(_f(keyFloat(s, 'Fog Alpha', 1)) * _f(_at(col, 3, 1)));
    p.fogNear = _f(keyFloat(s, 'Fog Near Plane', 0));
    p.fogFar = _f(keyFloat(s, 'Fog Far Plane', 0));
  }
  // The camera's FX Color keys reach the scene as an override that wins
  // over the scene's own (formats/s2/frame.md "BufferScene").
  final camColor = keyBool(c, 'FX Color Enabled', false);
  if (camColor || keyBool(s, 'FX Color Enabled', false)) {
    final from = camColor ? c : s;
    _linear3(from('FX Color Tint'), 1, p.plane);
    p.plane[3] = _f(keyFloat(from, 'FX Color Opacity', 0));
  }
  _linear3(s('Shadow Color'), 0, p.shadow);
  p.momentBias = _f(keyFloat(s, 'LightEnv Shadow Moment Bias', 0));
  p.depthBias = _f(keyFloat(s, 'LightEnv Shadow Depth Bias', 0));
  p.bleed = _f(keyFloat(s, 'LightEnv Shadow Light Bleed Reduction', 0));
  p.cinMomentBias = _f(keyFloat(s, 'LightCin Shadow Moment Bias', 0));
  p.cinDepthBias = _f(keyFloat(s, 'LightCin Shadow Depth Bias', 0));
  p.cinBleed = _f(keyFloat(s, 'LightCin Shadow Light Bleed Reduction', 0));
  p.atlas = atlas;
  p.hdr = hdrTargets && keyBool(s, 'After Effects Enabled', true);
  p.nprFalloff = _f(keyFloat(s, 'NPR Lines Falloff', 0));
  p.nprBias = _f(keyFloat(s, 'NPR Lines Bias', 0));
  p.nprAlphaFalloff = _f(keyFloat(s, 'NPR Lines Alpha Falloff', 0));
  p.nprAlphaBias = _f(keyFloat(s, 'NPR Lines Alpha Bias', 0));
  p.levelWhite = _f(prefs.levelWhite);
  p.levelBlack = _f(prefs.levelBlack);
  p.levelIntensity = _f(prefs.levelIntensity);
  p.time = _f(sceneTime);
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

/// [_tetrahedral] as floats: per face its u, v and w columns (Enlighten's
/// duster pass builds each face's projection from them).
final Float32List tetrahedralColumns = Uint32List.fromList(
  _tetrahedral,
).buffer.asFloat32List();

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
/// table (ShaderIndex.members[1]).
ConstantBlock buildBufferScene(
  SceneBufferFrame frame,
  Map<String, BufferMember> members,
) {
  final b = ConstantBlock(members);
  _fill(_gather(frame), b);
  return b;
}

/// [buildBufferScene] of the frame's parts, written into [b] (zeroed).
void buildBufferSceneInto(
  ConstantBlock b,
  KeyValue scene,
  KeyValue camera,
  double sceneTime,
  RenderPrefs prefs,
) => _fill(_gatherOf(scene, camera, sceneTime, prefs, 1024, true), b);

void _fill(_SceneParams p, ConstantBlock b) {
  final scalar = _f(1 / _f(p.levelWhite - p.levelBlack));
  b.put('sGlobalLevelScalar', scalar);
  b.put('sGlobalLevelAdder', -_f(p.levelBlack * scalar));
  final intensity = p.levelIntensity - _f(0.01) >= 0
      ? p.levelIntensity
      : _f(0.01);
  b.put('sGlobalLevelIntensity', _f(1 / _f(intensity)));
  final span = _f(p.fogFar - p.fogNear);
  b.put2(
    'sFogParams',
    p.fogNear,
    _f(1 / (_f(1e-6) - span >= 0 ? _f(1e-6) : span)),
  );
  final pl = p.plane, fog = p.fog, sh = p.shadow;
  b
    ..put4('sColorPlaneColor', pl[0], pl[1], pl[2], pl[3])
    ..put4('sFogColor', fog[0], fog[1], fog[2], fog[3])
    ..put('sHDRRange', p.hdr ? 6 : 1)
    ..put3('sShadowColor', sh[0], sh[1], sh[2])
    ..put('sNPRLineFalloff', p.nprFalloff)
    ..put('sNPRLineBias', p.nprBias)
    ..put('sNPRLineAlphaFalloff', p.nprAlphaFalloff)
    ..put('sNPRLineAlphaBias', p.nprAlphaBias);
  final milli = _f(0.001);
  b
    ..put2(
      'sShadowMomentDepthBias',
      _f(p.momentBias * milli),
      _f(p.depthBias * milli),
    )
    ..put2(
      'sShadowCinMomentDepthBias',
      _f(p.cinMomentBias * milli),
      _f(p.cinDepthBias * milli),
    );
  b.put('sShadowLightBleedReduction', p.bleed);
  b.put('sShadowCinLightBleedReduction', p.cinBleed);
  final atlas = _f(p.atlas.toDouble());
  b.put('sShadowAtlasResolution', atlas);
  b.put('sShadowAtlasInvResolution', _f(1 / atlas));
  b.put('sMaterialSceneTime', p.time);
  b.setBits('sLineSamplingOffsets', _lineOffsets);
  b.put('sBrushMipBias', -1);
  b.setBits('sTetrahedralMatrices', _tetrahedral);
}
