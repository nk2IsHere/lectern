import 'dart:typed_data';

import 'package:mcsm_math/ucrt.dart' as ucrt;

import '../constant_block.dart';
import '../exe_matrix.dart';

double _f(double x) => ucrt.r32(x);

/// One render view as BufferCamera (parameter 0) is filled from it
/// (formats/s2/frame.md "BufferCamera"): the camera's world rotation and
/// position (Telltale frame), its vertical field of view in radians, clip
/// planes, the aspect, the render target and viewport in pixels, the
/// exposure key and the last frame's view matrix.
class CameraBufferView {
  const CameraBufferView({
    required this.rotation,
    required this.position,
    required this.fovY,
    required this.near,
    required this.far,
    required this.aspect,
    required this.width,
    required this.height,
    this.viewport,
    this.exposure = 0,
    this.prevView,
    this.reversedDepth = true,
    this.hbaoScale = 0.5,
    this.clipPlanes = const [],
    this.view,
    this.gameWidth,
    this.gameHeight,
    this.projection,
  });

  /// Unit quaternion (x, y, z, w) and position of the camera agent.
  final List<double> rotation, position;
  final double fovY, near, far, aspect;

  /// The render target's size in pixels.
  final int width, height;

  /// The view's viewport as the exe keeps it: width, height, x and y in
  /// pixels (null: the whole target).
  final List<int>? viewport;

  /// The camera's exposure in stops (sExposure = 2^exposure).
  final double exposure;

  /// The last frame's view matrix (16 floats, memory order); null on the
  /// view's first frame, when the exe uses this frame's.
  final List<double>? prevView;

  /// Depth from 1 at the near plane to 0 at the far one (the 3D views).
  final bool reversedDepth;

  /// The HBAO buffers' scale of the render size (the HBAO Resolution
  /// setting: 0.5 at the oracle's).
  final double hbaoScale;

  /// Up to four user clip planes (a, b, c, d each).
  final List<List<double>> clipPlanes;

  /// The view matrix when the camera's is given whole (a point light's
  /// tetrahedral faces, whose axes come from fixed tables); null: from
  /// [rotation] and [position] ([viewMatrix]).
  final List<double>? view;

  /// The game's render size when it differs from the target's (a shadow
  /// view's): sInvGameSize and the HBAO buffer size keep the game's.
  /// [ORACLE2 ep201 Treasure Room Intro, eid 671]
  final int? gameWidth, gameHeight;

  /// The projection when the view gives its own (the screen views' ortho;
  /// orthoProjection); null: [projectionMatrix].
  final List<double>? projection;
}

/// Direct3D's off-centre orthographic projection over x in [0, [w]], y in
/// [0, [h]] (or [h] to 0 with [yDown]) and depth [0, [depth]]: the exe's
/// screen views (the UI texts' 1920 × 1080 reference screen, the cursor's
/// back buffer). [ORACLE2 ep201 Treasure Room Intro, first choice: eids
/// 3327, 3422]
List<double> orthoProjection(
  double w,
  double h, {
  double depth = 100,
  bool yDown = false,
}) => [
  _f(2 / w), 0, 0, 0, //
  0, yDown ? _f(-2 / h) : _f(2 / h), 0, 0,
  0, 0, _f(1 / depth), 0,
  -1, yDown ? 1 : -1, -0.0, 1,
];

/// The camera's view matrix (row vectors, translation in the last row):
/// the inverse of its world matrix turned half a turn about Y, as the exe's
/// cameras look along their local +Z with view space looking down −Z.
List<double> viewMatrix(List<double> q, List<double> p) {
  final x = _f(q[0]), y = _f(q[1]), z = _f(q[2]), w = _f(q[3]);
  final xx = _f(x * x), yy = _f(y * y), zz = _f(z * z);
  final xy = _f(x * y), xz = _f(x * z), yz = _f(y * z);
  final wx = _f(w * x), wy = _f(w * y), wz = _f(w * z);
  double two(double a) => _f(a + a);
  // The world matrix's rows are the rotated axes; X and Z flip sign for the
  // half turn.
  final m = [
    -_f(1 - two(_f(yy + zz))),
    -two(_f(xy + wz)),
    -two(_f(xz - wy)),
    0.0,
    two(_f(xy - wz)),
    _f(1 - two(_f(xx + zz))),
    two(_f(yz + wx)),
    0.0,
    -two(_f(xz + wy)),
    -two(_f(yz - wx)),
    -_f(1 - two(_f(xx + yy))),
    0.0,
    _f(p[0]),
    _f(p[1]),
    _f(p[2]),
    1.0,
  ];
  return matrixInverse(m);
}

/// The projection: Direct3D's perspective with the camera's vertical
/// angle and aspect, depth reversed for the 3D views.
List<double> projectionMatrix(CameraBufferView v) {
  final t = ucrt.tanf(_f(_f(v.fovY) * 0.5));
  final yScale = _f(1 / t), xScale = _f(yScale / _f(v.aspect));
  final n = _f(v.near), f = _f(v.far);
  final range = _f(f - n);
  final a = v.reversedDepth ? _f(n / range) : _f(f / _f(n - f));
  final b = v.reversedDepth ? _f(_f(f * n) / range) : _f(_f(f * n) / _f(n - f));
  return [
    xScale, 0, 0, 0, //
    0, yScale, 0, 0,
    0, 0, a, -1,
    0, 0, b, 0,
  ];
}

/// BufferCamera for [v], with [members] its member table
/// (ShaderIndex.members[0]); also returns the view matrix, the next
/// frame's [CameraBufferView.prevView].
(ConstantBlock, List<double>) buildBufferCamera(
  Map<String, BufferMember> members,
  CameraBufferView v,
) {
  final b = ConstantBlock(members);
  final view = v.view ?? viewMatrix(v.rotation, v.position);
  final proj = v.projection ?? projectionMatrix(v);
  final prev = v.prevView ?? view;
  // The products typed, in scratch (perf: five lists of sixteen boxed
  // doubles per camera block; several blocks a frame).
  final cv = _copy16(view, _cv), cp = _copy16(proj, _cp);
  final cprev = _copy16(prev, _cprev);
  final viewProj = _cvp, invView = _civ, t = _ct;
  matrixMultiplyInto(cv, cp, viewProj);
  matrixInverseInto(cv, invView);
  b.setFloat64('sViewProjectionMatrix', viewProj);
  b.set('sTransposeViewZ', [view[2], view[6], view[10], view[14]]);
  final hfov = _f(_f(v.fovY) * _f(v.aspect));
  final tanH = _f(ucrt.tanf(_f(hfov * 0.5)) * 2);
  final tanV = _f(ucrt.tanf(_f(_f(v.fovY) * 0.5)) * 2);
  b.put('sTanCameraHFOV', tanH);
  b.put('sTanCameraVFOV', tanV);
  final near = _f(v.near), far = _f(v.far);
  b.put('sCameraNear', near);
  b.put('sCameraFar', far);
  b.put('sExposure', ucrt.powf(2, _f(v.exposure)));
  b.put('sExposedColorToBuffer', 1);
  b.put('sBufferToExposedColor', 1);
  b.put('sCameraAspectRatio', _f(v.aspect));
  final d = _f(1 / _f(far - near));
  final fd = _f(d * far), nd = _f(d * near);
  b.set('sUnprojectDepthParam', v.reversedDepth ? [_f(1 - fd), nd] : [fd, -nd]);
  final iw = _f(1 / v.width), ih = _f(1 / v.height);
  final gw = v.gameWidth ?? v.width, gh = v.gameHeight ?? v.height;
  b.set('sInvGameSize', [_f(1 / gw), _f(1 / gh)]);
  b.set('sCameraPosition', [
    _f(v.position[0]),
    _f(v.position[1]),
    _f(v.position[2]),
    _f(_f(_f(200 * tanH) * iw) * far),
  ]);
  final vp = v.viewport ?? [v.width, v.height, 0, 0];
  b.set('sViewport', [
    _f(vp[0] * iw),
    _f(vp[1] * ih),
    _f(vp[2] * iw),
    _f(vp[3] * ih),
  ]);
  b.setUint('sViewportInt', vp);
  b.set('sBackbufferParams', [iw, ih, iw, -ih]);
  b.set('sHBAOBufferParams', [
    _f(gw * v.hbaoScale),
    _f(gh * v.hbaoScale),
    -1,
    -1,
  ]);
  b.set('sProjectionMatrix', proj);
  b.set('sViewMatrix', view);
  b.setFloat64('sInvViewMatrix', invView);
  matrixInverseInto(viewProj, t);
  b.setFloat64('sInvViewProjectionMatrix', t);
  matrixMultiplyInto(cprev, cp, t);
  b.setFloat64('sPrevViewProjectionMatrix', t);
  matrixMultiplyInto(invView, cprev, t);
  b.setFloat64('sViewToPrevViewMatrix', t);
  final h = _f(_f(tanH * far) * 800), vv = _f(_f(tanV * far) * 800);
  b.set('sCameraFilterSize', [h > 0 ? _f(1 / h) : 0, vv > 0 ? _f(1 / vv) : 0]);
  b.set('sRelativePresentationScale', [
    _f(v.width * _f(1 / 1280)),
    _f(v.height * _f(1 / 720)),
  ]);
  for (var i = 0; i < 4; i++) {
    b.set(
      'sCameraClipPlanes',
      i < v.clipPlanes.length ? v.clipPlanes[i] : const [0, 0, 0, 1],
      element: i,
    );
  }
  return (b, view);
}

final _cv = Float64List(16), _cp = Float64List(16), _cprev = Float64List(16);
final _cvp = Float64List(16), _civ = Float64List(16), _ct = Float64List(16);

Float64List _copy16(List<double> from, Float64List to) {
  for (var i = 0; i < 16; i++) {
    to[i] = from[i];
  }
  return to;
}
