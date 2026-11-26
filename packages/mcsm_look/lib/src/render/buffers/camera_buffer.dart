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

  /// The HBAO buffers' scale of the render size (HbaoSettings.scaleOf:
  /// 0.5 at the oracle's preset 5).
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
  viewMatrixInto(q, p, _vo);
  return List<double>.of(_vo, growable: false);
}

/// [viewMatrix] written into [out] (typed: no list or boxed double; perf).
void viewMatrixInto(List<double> q, List<double> p, Float64List out) =>
    viewMatrixOf(q[0], q[1], q[2], q[3], p[0], p[1], p[2], out);

/// [viewMatrix] of rotation ([qx], [qy], [qz], [qw]) and position ([px],
/// [py], [pz]) written into [out]: for callers with typed lists, whose
/// reads through `List<double>` would box.
void viewMatrixOf(
  double qx,
  double qy,
  double qz,
  double qw,
  double px,
  double py,
  double pz,
  Float64List out,
) {
  final x = _f(qx), y = _f(qy), z = _f(qz), w = _f(qw);
  final xx = _f(x * x), yy = _f(y * y), zz = _f(z * z);
  final xy = _f(x * y), xz = _f(x * z), yz = _f(y * z);
  final wx = _f(w * x), wy = _f(w * y), wz = _f(w * z);
  // The world matrix's rows are the rotated axes; X and Z flip sign for the
  // half turn.
  _vm
    ..[0] = -_f(1 - _two(_f(yy + zz)))
    ..[1] = -_two(_f(xy + wz))
    ..[2] = -_two(_f(xz - wy))
    ..[3] = 0.0
    ..[4] = _two(_f(xy - wz))
    ..[5] = _f(1 - _two(_f(xx + zz)))
    ..[6] = _two(_f(yz + wx))
    ..[7] = 0.0
    ..[8] = -_two(_f(xz + wy))
    ..[9] = -_two(_f(yz - wx))
    ..[10] = -_f(1 - _two(_f(xx + yy)))
    ..[11] = 0.0
    ..[12] = _f(px)
    ..[13] = _f(py)
    ..[14] = _f(pz)
    ..[15] = 1.0;
  matrixInverseInto(_vm, out);
}

double _two(double a) => _f(a + a);

final _vm = Float64List(16), _vo = Float64List(16);

/// The projection: Direct3D's perspective with the camera's vertical
/// angle and aspect, depth reversed for the 3D views.
List<double> projectionMatrix(CameraBufferView v) {
  projectionMatrixInto(v, _po);
  return List<double>.of(_po, growable: false);
}

final _po = Float64List(16);

/// [projectionMatrix] written into [out] (zeros elsewhere).
void projectionMatrixInto(CameraBufferView v, Float64List out) =>
    perspectiveInto(
      v.fovY,
      v.aspect,
      v.near,
      v.far,
      out,
      reversedDepth: v.reversedDepth,
    );

/// Direct3D's right-handed perspective (row vectors) with a vertical angle
/// of [fovY] radians, [aspect], clip planes [near] and [far], depth 0 to 1
/// from the near plane, or from the far one with [reversedDepth]; in the
/// exe's float steps, written into [out] (zeros elsewhere). Both seasons'
/// cameras (S1's mirrored, mirrored_camera.dart).
void perspectiveInto(
  double fovY,
  double aspect,
  double near,
  double far,
  Float64List out, {
  bool reversedDepth = true,
}) {
  final t = ucrt.tanf(_f(_f(fovY) * 0.5));
  final yScale = _f(1 / t), xScale = _f(yScale / _f(aspect));
  final n = _f(near), f = _f(far);
  final range = _f(f - n);
  final a = reversedDepth ? _f(n / range) : _f(f / _f(n - f));
  final b = reversedDepth ? _f(_f(f * n) / range) : _f(_f(f * n) / _f(n - f));
  out
    ..fillRange(0, 16, 0)
    ..[0] = xScale
    ..[5] = yScale
    ..[10] = a
    ..[11] = -1
    ..[14] = b;
}

/// BufferCamera for [v], with [members] its member table
/// (ShaderIndex.members[0]); also returns the view matrix, the next
/// frame's [CameraBufferView.prevView].
(ConstantBlock, List<double>) buildBufferCamera(
  Map<String, BufferMember> members,
  CameraBufferView v,
) {
  final b = ConstantBlock(members);
  bufferCameraInto(b, v);
  return (b, v.view ?? List<double>.of(_cv, growable: false));
}

/// The view matrix the last [bufferCameraInto] wrote, into [out].
void lastCameraViewInto(List<double> out) {
  for (var i = 0; i < 16; i++) {
    out[i] = _cv[i];
  }
}

/// BufferCamera for [v] written into [b] (zeros where it writes nothing):
/// in scratch and typed throughout (perf: a block, a record, the view and
/// projection lists and a list per member each camera).
void bufferCameraInto(ConstantBlock b, CameraBufferView v) {
  final cv = _cv, cp = _cp;
  if (v.view case final view?) {
    _copy16(view, cv);
  } else {
    viewMatrixInto(v.rotation, v.position, cv);
  }
  if (v.projection case final proj?) {
    _copy16(proj, cp);
  } else {
    projectionMatrixInto(v, cp);
  }
  final cprev = v.prevView == null ? cv : _copy16(v.prevView!, _cprev);
  final viewProj = _cvp, invView = _civ, t = _ct;
  matrixMultiplyInto(cv, cp, viewProj);
  matrixInverseInto(cv, invView);
  b.setFloat64('sViewProjectionMatrix', viewProj);
  b.put4('sTransposeViewZ', cv[2], cv[6], cv[10], cv[14]);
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
  if (v.reversedDepth) {
    b.put2('sUnprojectDepthParam', _f(1 - fd), nd);
  } else {
    b.put2('sUnprojectDepthParam', fd, -nd);
  }
  final iw = _f(1 / v.width), ih = _f(1 / v.height);
  final gw = v.gameWidth ?? v.width, gh = v.gameHeight ?? v.height;
  b.put2('sInvGameSize', _f(1 / gw), _f(1 / gh));
  b.put4(
    'sCameraPosition',
    _f(v.position[0]),
    _f(v.position[1]),
    _f(v.position[2]),
    _f(_f(_f(200 * tanH) * iw) * far),
  );
  final vp = v.viewport;
  final vw = vp?[0] ?? v.width, vh = vp?[1] ?? v.height;
  final vx = vp?[2] ?? 0, vy = vp?[3] ?? 0;
  b.put4('sViewport', _f(vw * iw), _f(vh * ih), _f(vx * iw), _f(vy * ih));
  b.putBits4('sViewportInt', vw, vh, vx, vy);
  b.put4('sBackbufferParams', iw, ih, iw, -ih);
  b.put4(
    'sHBAOBufferParams',
    _f(gw * v.hbaoScale),
    _f(gh * v.hbaoScale),
    -1,
    -1,
  );
  b.setFloat64('sProjectionMatrix', cp);
  b.setFloat64('sViewMatrix', cv);
  b.setFloat64('sInvViewMatrix', invView);
  matrixInverseInto(viewProj, t);
  b.setFloat64('sInvViewProjectionMatrix', t);
  matrixMultiplyInto(cprev, cp, t);
  b.setFloat64('sPrevViewProjectionMatrix', t);
  matrixMultiplyInto(invView, cprev, t);
  b.setFloat64('sViewToPrevViewMatrix', t);
  final h = _f(_f(tanH * far) * 800), vv = _f(_f(tanV * far) * 800);
  b.put2('sCameraFilterSize', h > 0 ? _f(1 / h) : 0, vv > 0 ? _f(1 / vv) : 0);
  b.put2(
    'sRelativePresentationScale',
    _f(v.width * _f(1 / 1280)),
    _f(v.height * _f(1 / 720)),
  );
  for (var i = 0; i < 4; i++) {
    if (i < v.clipPlanes.length) {
      b.set('sCameraClipPlanes', v.clipPlanes[i], element: i);
    } else {
      b.put4('sCameraClipPlanes', 0, 0, 0, 1, element: i);
    }
  }
}

final _cv = Float64List(16), _cp = Float64List(16), _cprev = Float64List(16);
final _cvp = Float64List(16), _civ = Float64List(16), _ct = Float64List(16);

/// [from] into [to]: typed lists read typed (a typed list read through
/// `List<double>` boxes each element; perf).
Float64List _copy16(List<double> from, Float64List to) {
  if (from is Float64List) {
    to.setRange(0, 16, from);
  } else if (from is Float32List) {
    for (var i = 0; i < 16; i++) {
      to[i] = from[i];
    }
  } else {
    for (var i = 0; i < 16; i++) {
      to[i] = from[i];
    }
  }
  return to;
}
