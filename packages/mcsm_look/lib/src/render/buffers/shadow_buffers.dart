import 'dart:typed_data';

import 'package:mcsm_math/ucrt.dart' as ucrt;

import '../constant_block.dart';
import '../exe_matrix.dart';

double _f(double x) => ucrt.r32(x);

const _identity = <double>[1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1];

/// One shadow view as the exe hands it to its BufferShadow fill, with its
/// constructor's defaults (formats/s2/lighting.md "BufferShadow"): the
/// frame's camera (its view matrix and far plane), four shadow matrices,
/// the light's view, and the light's and the map's parameters.
class ShadowView {
  ShadowView({
    required this.cameraView,
    required this.cameraFar,
    this.matrices = const [_identity, _identity, _identity, _identity],
    this.matricesInWorld = false,
    this.lightView = _identity,
    this.viewport = const [1, 1, 0, 0],
    this.textureMatrix0 = const [1, 0, 0, 1],
    this.textureMatrix1 = const [0, 0],
    this.position = const [0, 0, 0],
    this.direction = const [0, 0, 0],
    this.inWorld = false,
    this.sceneMin = const [0, 0, 0],
    this.sceneMax = const [0, 0, 0],
    this.gridCellSize = const [0, 0, 0],
    this.lightColor = const [0, 0, 0, 1],
    this.gutterColor = const [0, 0, 0, 0],
    this.intensity = 0,
    this.radius = 0,
    this.cosOuterAngle = 0,
    this.invDeltaCosConeAngle = 0,
    this.distanceFalloff = 0,
    this.resolution = 0,
    this.distance = 0,
    this.filterRadius = 0,
    this.softness = 0,
    this.splitLambda = 0,
    this.minDepth = 0,
    this.maxDepth = 0,
    this.cascadeCount = 0,
    this.arrayIndex = 0,
    this.groupMask = 0,
    this.tileIndex = 0,
  });

  /// A local light's moment blur (CS_EnvLightMakeEVSM_Blur*): the defaults
  /// with the frame's camera, the light's filter radius and the map's side.
  factory ShadowView.momentBlur({
    required List<double> cameraView,
    required double cameraFar,
    required double filterRadius,
    required int resolution,
  }) => ShadowView(
    cameraView: cameraView,
    cameraFar: cameraFar,
    filterRadius: filterRadius,
    resolution: resolution,
  );

  /// The key light's cascades (CS_ShadowCascades_Auto): the cascade
  /// camera's view, the scene's bounds, the shadow softness, the split
  /// lambda, the cascade count, the camera's depth range and the atlas
  /// cell's side.
  factory ShadowView.cascades({
    required List<double> cameraView,
    required double cameraFar,
    required List<double> lightView,
    required List<double> sceneMin,
    required List<double> sceneMax,
    required double softness,
    required double splitLambda,
    required int cascadeCount,
    required double minDepth,
    required double maxDepth,
    required int resolution,
  }) => ShadowView(
    cameraView: cameraView,
    cameraFar: cameraFar,
    lightView: lightView,
    sceneMin: sceneMin,
    sceneMax: sceneMax,
    softness: softness,
    splitLambda: splitLambda,
    cascadeCount: cascadeCount,
    minDepth: minDepth,
    maxDepth: maxDepth,
    resolution: resolution,
  );

  final List<double> cameraView;
  final double cameraFar;

  /// The shadow matrices: uploaded as given when [matricesInWorld], else
  /// each after the inverse camera view (view space to shadow space).
  final List<List<double>> matrices;
  final bool matricesInWorld;
  final List<double> lightView, viewport, textureMatrix0, textureMatrix1;

  /// The light's position and direction: in world space when [inWorld],
  /// else taken through the camera view.
  final List<double> position, direction;
  final bool inWorld;
  final List<double> sceneMin, sceneMax, gridCellSize, lightColor;
  final List<double> gutterColor;
  final double intensity, radius, cosOuterAngle, invDeltaCosConeAngle;
  final double distanceFalloff, distance, filterRadius, softness;
  final double splitLambda, minDepth, maxDepth;
  final int resolution, cascadeCount, arrayIndex, groupMask, tileIndex;
}

/// BufferShadow from one shadow view, as the exe's fill writes it
/// (formats/s2/lighting.md "BufferShadow"); [members] is
/// ShaderIndex.members[9].
ConstantBlock buildBufferShadow(
  ShadowView v,
  Map<String, BufferMember> members,
) => buildBufferShadowInto(ConstantBlock(members), v);

/// [buildBufferShadow] into [b] (zeroed first): a kept block refilled.
ConstantBlock buildBufferShadowInto(ConstantBlock b, ShadowView v) {
  b.scalars.fillRange(0, b.scalars.length, 0);
  final m = v.cameraView;
  var depthScale = _f(1 / _f(v.cameraFar));
  b.set('sShadowViewMatrix', v.lightView);
  // The products typed, in scratch, and the rows written in place (perf:
  // two lists of sixteen boxed doubles, a name and four rows per matrix).
  if (v.matricesInWorld) {
    for (var i = 0; i < 4; i++) {
      final s = v.matrices[i];
      for (var r = 0; r < 4; r++) {
        final o = r * 4;
        b.put4(
          _shadowMatrix[i],
          s[o],
          s[o + 1],
          s[o + 2],
          s[o + 3],
          element: r,
        );
      }
    }
  } else {
    for (var k = 0; k < 16; k++) {
      _sm[k] = m[k];
    }
    matrixInverseInto(_sm, _sInv);
    for (var i = 0; i < 4; i++) {
      final mi = v.matrices[i];
      for (var k = 0; k < 16; k++) {
        _sm[k] = mi[k];
      }
      final s = _sOut;
      matrixMultiplyInto(_sInv, _sm, s);
      for (var r = 0; r < 4; r++) {
        final o = r * 4;
        b.put4(
          _shadowMatrix[i],
          s[o],
          s[o + 1],
          s[o + 2],
          s[o + 3],
          element: r,
        );
      }
    }
  }
  b.set('sShadowViewport', v.viewport);
  b.set('sShadowTextureMatrix0', v.textureMatrix0);
  b.set('sShadowTextureMatrix1', v.textureMatrix1);
  final fr = v.filterRadius >= 0 ? _f(v.filterRadius) : 0.0;
  b.put('sShadowFilterRadius', _f(fr - _f(4.5)) >= 0 ? _f(4.5) : fr);
  b.put('sShadowSoftness', _f(v.softness));
  b.put('sShadowCascadeSplitLambda', _f(v.splitLambda));
  b.put('sShadowCascadeCount', _f(v.cascadeCount.toDouble()));
  b.put('sShadowMinDepth', _f(v.minDepth));
  b.put('sShadowMaxDepth', _f(v.maxDepth));
  b.put('sShadowInvRadius', v.radius > 0 ? _f(1 / _f(v.radius)) : 0);
  b.put('sShadowDistanceFalloff', _f(v.distanceFalloff));
  b.put('sShadowCosOuterAngle', _f(v.cosOuterAngle));
  b.put('sShadowInvDeltaCosConeAngle', _f(v.invDeltaCosConeAngle));
  depthScale = _f(depthScale * _f(v.distance));
  final near = _f(ucrt.f32FromBits(0x3f666666) * depthScale);
  final scale = _f(1 / _f(depthScale - near));
  b.put('sShadowDistanceScale', scale);
  // SSE's invalid product (∞ · 0 when the view has no distance) is its
  // negative default NaN; the sign flip is an xor of the bit.
  final prod = scale * near;
  final bias = prod.isNaN && !scale.isNaN && !near.isNaN
      ? 0xffc00000
      : ucrt.f32Bits(_f(prod));
  b.putBits('sShadowDistanceBias', bias ^ 0x80000000);
  b.set('sShadowLightColor', v.lightColor);
  b.put('sShadowLightIntensity', _f(v.intensity));
  b.set('sShadowGutterColor', v.gutterColor);
  b.putBits('sShadowMapResolution', v.resolution);
  b.putBits('sShadowArrayIndex', v.arrayIndex);
  b.put('sShadowLightGroupMask', _f(v.groupMask.toDouble()));
  b.put('sShadowLightTileIndex', _f((v.tileIndex + 1).toDouble()));
  final p = v.position, d = v.direction;
  if (v.inWorld) {
    b.set('sShadowPosition', p);
    b.put3('sShadowDirection', -_f(d[0]), -_f(d[1]), -_f(d[2]));
  } else {
    // Without a closure or lists (perf: both per block filled).
    b.put3(
      'sShadowPosition',
      _viewRow(m, p, 0, true),
      _viewRow(m, p, 1, true),
      _viewRow(m, p, 2, true),
    );
    b.put3(
      'sShadowDirection',
      -_viewRow(m, d, 0, false),
      -_viewRow(m, d, 1, false),
      -_viewRow(m, d, 2, false),
    );
  }
  b.set('sShadowSceneMin', v.sceneMin);
  b.set('sShadowSceneMax', v.sceneMax);
  b.set('sShadowGridCellSize', v.gridCellSize);
  // A fixed four-tap rotated disc: radii 0.375 to 1.5 texels of a 1024 map,
  // angles a quarter turn apart.
  final step = _f(0.375), quarter = ucrt.f32FromBits(0x3fc90fdb);
  final neg = ucrt.f32FromBits(0xba800000), pos = ucrt.f32FromBits(0x3a800000);
  var a = 0.0, r = step;
  for (var k = 0; k < 2; k++) {
    final x0 = _f(_f(ucrt.sinf(a) * r) * neg);
    final c0 = ucrt.cosf(a);
    a = _f(a + quarter);
    final y0 = _f(_f(c0 * r) * pos);
    r = _f(r + step);
    final x1 = _f(_f(ucrt.sinf(a) * r) * neg);
    final y1 = _f(_f(ucrt.cosf(a) * r) * pos);
    a = _f(a + quarter);
    r = _f(r + step);
    b.put4('sShadowPCFKernel', x0, y0, x1, y1, element: k);
  }
  b.put4('sShadowPCFKernel', 0, 0, 0, 0, element: 2);
  b.put4('sShadowPCFKernel', 0, 0, 0, 0, element: 3);
  return b;
}

const _shadowMatrix = [
  'sShadowMatrix0',
  'sShadowMatrix1',
  'sShadowMatrix2',
  'sShadowMatrix3',
];
final _sm = Float64List(16), _sInv = Float64List(16), _sOut = Float64List(16);

/// Column [c] of [q] through the view matrix [m] (a point adds the
/// translation), summed y, x, z in float32.
double _viewRow(List<double> m, List<double> q, int c, bool point) {
  final s = _f(_f(_f(q[1] * m[4 + c]) + _f(q[0] * m[c])) + _f(q[2] * m[8 + c]));
  return point ? _f(s + m[12 + c]) : s;
}
