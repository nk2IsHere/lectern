import 'dart:typed_data';

import 'package:mcsm_kept/mcsm_kept.dart';
import 'package:mcsm_math/ucrt.dart' as ucrt;

import '../buffers/camera_buffer.dart';
import '../buffers/light_cin_buffers.dart';
import '../buffers/shadow_buffers.dart';
import '../buffers/simple_buffers.dart';
import '../constant_block.dart';
import '../exe_matrix.dart';
import '../frame_plan.dart';
import '../frame_source.dart';
import '../lighting/light_env.dart';
import '../lighting/light_env_model.dart';
import 'frame_builder.dart';
import 'mesh_draws.dart';
import 'post_draws.dart';
import 'rig_volume.dart';
import 'shadow_atlas.dart';

double _f(double x) => ucrt.r32(x);

/// The rig shadow map's side.
/// [ORACLE2 ep201 Treasure Room Intro, A2 pass 3, first choice pass 3]
const _side = 504;

/// Each cinematic light rig's self-shadow (formats/s2/lighting.md
/// "Cinematic rig shadows"): a rig whose members' box comes within its
/// `CinRig - Shadow Max Distance` of the view draws its members' default
/// batches (the pre-Z programs) into a 504 map through an orthographic
/// camera looking along its key light at the box from twice its
/// half-diagonal away, fitted to the members' posed volumes
/// (rigVolume); Blur4's horizontal and
/// vertical passes turn the map into moments in the rig's own texture,
/// which its members' main-pass draws read (Sampler_sEVSMShadow1) through
/// BufferLightCin's world-to-shadow rows. [formats/s2/lighting.md]
void addCinShadows(BuildFrame f) {
  // The rigs' members gathered in kept lists, in first-met order (perf: a
  // map, its entries and a list per rig a frame); nothing keeps them past
  // the call.
  final rigs = _rigs..clear();
  var used = 0;
  final all = meshDraws(f);
  for (var i = 0; i < all.length; i++) {
    final d = all[i];
    final rig = d.cinRig;
    if (rig == null || rig.key == null) continue;
    var list = rigs[rig];
    if (list == null) {
      if (used == _rigLists.length) _rigLists.add(KeptList());
      list = rigs[rig] = _rigLists[used++]..clear();
    }
    list.add(d);
  }
  var k = 0;
  for (final rig in rigs.keys) {
    final draws = rigs[rig]!;
    final view = _rigView(f, rig, draws);
    if (view == null) continue;
    _rigPasses(f, rig, draws, view, k++);
  }
}

final _rigs = KeptMap<CinRig, KeptList<MeshDraw>>.identity();
final _rigLists = <KeptList<MeshDraw>>[];

/// Rig slot [k]'s pass, role and dispatch names, made once.
final class _RigNames {
  _RigNames(int k)
    : role = FrameRole('BufferCamera cinShadow $k'),
      pass = 'cinShadow $k',
      target = 'cinShadow$k',
      blurH = 'cinBlurH $k',
      blurV = 'cinBlurV $k';
  final FrameRole role;
  final String pass, target, blurH, blurV;
}

final _rigNames = <_RigNames>[];

/// The rig camera's last view: identity, made once.
final _identityView = viewMatrix(const [0, 0, 0, 1], const [0, 0, 0]);

/// A member's volume, filled per member (no allocation a frame).
final _box = Float64List(6);

/// A rig's shadow camera: view, projection, clip range and position.
typedef _RigView = ({
  List<double> view,
  List<double> projection,
  List<double> position,
  double near,
  double far,
});

/// [_rigView]'s scratch: the bounds and the members' box corners (x, y, z
/// per corner).
final _lo = Float64List(3), _hi = Float64List(3);
var _corners = Float64List(24 * 8);

_RigView? _rigView(BuildFrame f, CinRig rig, List<MeshDraw> draws) {
  // The bounds and the members' box corners in scratch lists, the same
  // values in the same order (perf: a list per corner and bound a frame).
  final lo = _lo..fillRange(0, 3, double.infinity);
  final hi = _hi..fillRange(0, 3, -double.infinity);
  var n = 0;
  final box = _box;
  SceneAgent? last;
  for (final d in draws) {
    // One volume per member agent; its draws come together.
    if (identical(d.agent, last)) continue;
    last = d.agent;
    if (!rigVolume(f, d.agent, box)) continue;
    if (_corners.length < (n + 8) * 3) {
      _corners = Float64List((n + 8) * 6)..setAll(0, _corners);
    }
    final cs = _corners, w = d.agent.world;
    for (var k = 0; k < 8; k++) {
      final p0 = box[(k & 1) * 3];
      final p1 = box[1 + ((k >> 1) & 1) * 3];
      final p2 = box[2 + ((k >> 2) & 1) * 3];
      final o = (n + k) * 3;
      for (var j = 0; j < 3; j++) {
        cs[o + j] = _f(
          _f(_f(_f(p0 * w[j]) + _f(p1 * w[4 + j])) + _f(p2 * w[8 + j])) +
              w[12 + j],
        );
      }
    }
    for (var k = 0; k < 8; k++) {
      final o = (n + k) * 3;
      for (var i = 0; i < 3; i++) {
        final c = cs[o + i];
        if (_f(lo[i] - c) >= 0) lo[i] = c;
        if (_f(hi[i] - c) < 0) hi[i] = c;
      }
    }
    n += 8;
  }
  if (lo[0] > hi[0]) return null;
  final half = _f(0.5);
  // In scratch and scalars, the camera's view and planes once a frame
  // (perf: lists of boxed doubles per rig a frame, the planes from a copy
  // of the camera block).
  final centre = _centre;
  for (var i = 0; i < 3; i++) {
    centre[i] = _f(_f(lo[i] + hi[i]) * half);
  }
  final e0 = _f(centre[0] - lo[0]),
      e1 = _f(centre[1] - lo[1]),
      e2 = _f(centre[2] - lo[2]);
  final radius = ucrt.sqrtf(_f(_f(_f(e1 * e1) + _f(e0 * e0)) + _f(e2 * e2)));
  // Only while the rig's sphere is in a view within its max distance.
  final maxDistance = _f(keyFloat(rig.keys, 'CinRig - Shadow Max Distance', 0));
  final (view, planes) = _cameraOf[f] ??= _camera(f);
  for (var p = 0; p < 6; p++) {
    final d =
        planes[p * 4] * centre[0] +
        planes[p * 4 + 1] * centre[1] +
        planes[p * 4 + 2] * centre[2] +
        planes[p * 4 + 3];
    if (d < -radius) return null;
  }
  final depth = _f(
    _f(
          -_f(
            _f(
                  _f(_f(centre[0] * view[2]) + _f(centre[1] * view[6])) +
                      _f(centre[2] * view[10]),
                ) +
                view[14],
          ),
        ) -
        radius,
  );
  if (_f(depth - maxDistance) >= 0) return null;
  final light = rig.key!;
  final dir = lightDirection(
    quatRotate([for (final x in light.rotation) _f(x)], const [0, 0, 1]),
  );
  final two = _f(2);
  final pos = [
    for (var i = 0; i < 3; i++) _f(centre[i] - _f(_f(radius * dir[i]) * two)),
  ];
  final q = _lookRotation(pos, centre);
  final v = viewMatrix(q, pos);
  final mn = _mn..fillRange(0, 3, double.infinity);
  final mx = _mx..fillRange(0, 3, -double.infinity);
  final cs = _corners;
  for (var k = 0; k < n; k++) {
    final c0 = cs[k * 3], c1 = cs[k * 3 + 1], c2 = cs[k * 3 + 2];
    for (var j = 0; j < 3; j++) {
      final x = _f(
        _f(_f(_f(c0 * v[j]) + _f(c1 * v[4 + j])) + _f(c2 * v[8 + j])) +
            v[12 + j],
      );
      if (_f(mn[j] - x) >= 0) mn[j] = x;
      if (_f(mx[j] - x) < 0) mx[j] = x;
    }
  }
  final near = -mx[2], far = -mn[2];
  return (
    view: v,
    projection: _ortho(mn[0], mx[0], mn[1], mx[1], near, far),
    position: pos,
    near: near,
    far: far,
  );
}

/// [_rigView]'s scratch.
final _centre = Float64List(3), _mn = Float64List(3), _mx = Float64List(3);

/// The frame camera's view matrix and frustum planes ([_rigView]).
final _cameraOf = Expando<(List<double>, List<double>)>('cin shadow camera');

(List<double>, List<double>) _camera(BuildFrame f) {
  final cam = f.view;
  return (
    viewMatrix(cam.rotation, cam.position),
    frustumPlanes(Float32List.sublistView(f.camera, 0, 64).toList()),
  );
}

/// The camera rotation that looks from [from] at [to]: yaw atan2(x, z),
/// pitch −asin(y) of the unit direction, no roll, composed in double and
/// normalised. [formats/s2/lighting.md]
List<double> _lookRotation(List<double> from, List<double> to) {
  final d = [for (var i = 0; i < 3; i++) _f(to[i] - from[i])];
  final len2 = _f(_f(_f(d[0] * d[0]) + _f(d[1] * d[1])) + _f(d[2] * d[2]));
  final inv = _f(1 / (_f(len2 - 1e-20) >= 0 ? ucrt.sqrtf(len2) : 1.0));
  final u = [for (final x in d) _f(x * inv)];
  final yaw = ucrt.atan2f(u[0], u[2]);
  final pitch = -ucrt.asinf(u[1]);
  final sb = ucrt.sinf(_f(yaw * 0.5)), cb = ucrt.cosf(_f(yaw * 0.5));
  final sa = ucrt.sinf(_f(pitch * 0.5)), ca = ucrt.cosf(_f(pitch * 0.5));
  // Roll 0; the products in double, as the exe composes yaw (Y), pitch
  // (X) and roll (Z).
  final q = [_f(cb * sa), _f(sb * ca), _f(-(sb * sa)), _f(cb * ca)];
  final n2 = _f(
    _f(_f(_f(q[0] * q[0]) + _f(q[1] * q[1])) + _f(q[2] * q[2])) +
        _f(q[3] * q[3]),
  );
  final s = _f(1 / ucrt.sqrtf(n2));
  return [for (final x in q) _f(x * s)];
}

/// Direct3D's right-handed off-centre orthographic projection.
List<double> _ortho(
  double l,
  double r,
  double b,
  double t,
  double n,
  double f,
) => [
  _f(2 / _f(r - l)), 0, 0, 0, //
  0, _f(2 / _f(t - b)), 0, 0,
  0, 0, _f(1 / _f(n - f)), 0,
  _f(_f(l + r) / _f(l - r)), _f(_f(t + b) / _f(b - t)), _f(n / _f(n - f)), 1,
];

void _rigPasses(
  BuildFrame f,
  CinRig rig,
  List<MeshDraw> draws,
  _RigView v,
  int k,
) {
  final c = f.context;
  final members = f.index.members[0]!;
  while (_rigNames.length <= k) {
    _rigNames.add(_RigNames(_rigNames.length));
  }
  final names = _rigNames[k];
  // A new camera's defaults beyond the projection: field of view −1 unit,
  // the game's aspect, no last frame. [formats/s2/lighting.md] [ORACLE2 A2 pass 3]
  CameraBufferView camera() => CameraBufferView(
    rotation: const [0, 0, 0, 1],
    position: v.position,
    fovY: _f(-1 * _f(3.141592653589793 / 240)),
    near: v.near,
    far: v.far,
    aspect: _f(16 / 9),
    width: _side,
    height: _side,
    reversedDepth: false,
    view: v.view,
    projection: v.projection,
    prevView: _identityView,
    gameWidth: c.width,
    gameHeight: c.height,
  );
  final camBytes = buildBufferCamera(members, camera()).$1.bytes;
  // The rig camera by role, so its members' draws can be kept.
  final blocks = {'BufferCamera': c.role(names.role, camBytes)};
  final map = c.target(
    'localShadowMap',
    const TargetSpec(_side, _side, 'D16', samples: 2),
  );
  final pass = c.renderPass(
    names.pass,
    const [],
    depth: Attachment(map, clearDepth: 1, clearStencil: 0),
  );
  for (final d in draws) {
    if (d.translucent) continue;
    final draw = meshDrawPlan(
      f,
      d,
      passType: 1,
      blocks: blocks,
      state: d.doubleSided ? _twoSided : _oneSided,
      viewport: const [0, 0, 504.0, 504.0, 0, 1],
      keep: names.pass,
    );
    if (draw != null) pass.draws.add(draw);
  }
  final temp = c.target(
    'localMomentTemp',
    const TargetSpec(_side, _side, 'R16G16B16A16_UNORM', storage: true),
  );
  final out = c.target(
    names.target,
    const TargetSpec(_side, _side, 'R16G16B16A16_UNORM', storage: true),
  );
  // The blur's radius from the rig's softness over the camera's box.
  // [formats/s2/lighting.md]
  final width = _f(2 / v.projection[0]), height = _f(2 / v.projection[5]);
  var radius = shadowFilterRadius(
    keyFloat(rig.keys, 'CinRig - Shadow Softness', 0),
    _f(width * height),
    _side.toDouble(),
  );
  if (radius > 4.5) radius = 4.5;
  final blur = shadowBlur(radius);
  final cam = f.view;
  final shadow = buildBufferShadow(
    ShadowView.momentBlur(
      cameraView: viewMatrix(cam.rotation, cam.position),
      cameraFar: _f(cam.far),
      filterRadius: radius,
      resolution: _side,
    ),
    f.index.members[9]!,
  ).bytes;
  final d = PostDraws(f)
    ..dispatch(
      names.blurH,
      c.programOrNull('CS_EnvLightMakeEVSM_Blur${blur}_H', [
        'SHADOW_RESOLUTION_MED',
      ]),
      const [1, _side, 1],
      blocks: {
        'BufferCamera': camBytes,
        'BufferSimple': sharedBufferSimple(f.index.members[11]!).bytes,
        'BufferShadow': shadow,
      },
      textures: {'Sampler_sPostOutput0': TargetTexture(map)},
      storage: {'u0': ImageRef(temp)},
    );
  d.dispatch(
    names.blurV,
    c.programOrNull('CS_EnvLightMakeEVSM_Blur${blur}_V', [
      'SHADOW_RESOLUTION_MED',
    ]),
    const [_side, 1, 1],
    blocks: {'BufferCamera': camBytes, 'BufferShadow': shadow},
    textures: {'Sampler_sPostOutput0': TargetTexture(temp)},
    storage: {'u0': ImageRef(out)},
  );
  final w2s = _worldToShadow(matrixMultiply(v.view, v.projection));
  // One texture object per rig slot for every frame: the draws that read
  // it can be kept.
  while (_rigTextures.length <= k) {
    _rigTextures.add(TargetTexture('cinShadow${_rigTextures.length}'));
  }
  final texture = _rigTextures[k];
  f.cinShadow ??= texture;
  for (final dr in draws) {
    f.cinWorldToShadow[dr.agent.name] = w2s;
    f.cinShadows[dr.agent.name] = texture;
  }
}

final _rigTextures = <TargetTexture>[];

/// A rig member's draw state, by `Material - Double Sided`.
const _twoSided = DrawState(cull: 'none', depthFunc: 'lessEqual');
const _oneSided = DrawState(depthFunc: 'lessEqual');

/// BufferLightCin's world-to-shadow rows from the rig camera's
/// view-projection (row vectors): x and y to texture space (half, y
/// flipped, offset a half), depth as it is.
/// [ORACLE2 ep201 Treasure Room Intro, first choice: sLightCinWorldToShadow]
List<double> _worldToShadow(List<double> vp) {
  final h = _f(0.5);
  return [
      for (var i = 0; i < 4; i++) _f(vp[i * 4] * h),
      for (var i = 0; i < 4; i++) _f(-vp[i * 4 + 1] * h),
      for (var i = 0; i < 4; i++) vp[i * 4 + 2],
    ]
    ..[3] = _f(_f(vp[12] * h) + h)
    ..[7] = _f(_f(-vp[13] * h) + h);
}
