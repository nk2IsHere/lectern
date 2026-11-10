import 'dart:typed_data';

import 'package:mcsm_math/ucrt.dart' as ucrt;

import '../camera_buffer.dart';
import '../constant_block.dart';
import '../frame_plan.dart';
import '../light_cin_buffers.dart';
import '../light_env.dart';
import '../light_env_model.dart';
import '../matrix_s2.dart';
import '../shadow_buffers.dart';
import '../simple_buffers.dart';
import 'frame_builder.dart';
import 'frame_source.dart';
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
/// (s2RigVolume); Blur4's horizontal and
/// vertical passes turn the map into moments in the rig's own texture,
/// which its members' main-pass draws read (Sampler_sEVSMShadow1) through
/// BufferLightCin's world-to-shadow rows. [formats/s2/lighting.md]
void s2AddCinShadows(S2Frame f) {
  final rigs = <S2CinRig, List<S2MeshDraw>>{};
  for (final d in s2MeshDraws(f)) {
    final rig = d.cinRig;
    if (rig == null || rig.key == null) continue;
    (rigs[rig] ??= []).add(d);
  }
  var k = 0;
  for (final MapEntry(key: rig, value: draws) in rigs.entries) {
    final view = _rigView(f, rig, draws);
    if (view == null) continue;
    _rigPasses(f, rig, draws, view, k++);
  }
}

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

_RigView? _rigView(S2Frame f, S2CinRig rig, List<S2MeshDraw> draws) {
  final lo = [double.infinity, double.infinity, double.infinity];
  final hi = [-double.infinity, -double.infinity, -double.infinity];
  final boxes = <List<List<double>>>[];
  final box = _box;
  S2SceneAgent? last;
  for (final d in draws) {
    // One volume per member agent; its draws come together.
    if (identical(d.agent, last)) continue;
    last = d.agent;
    if (!s2RigVolume(f, d.agent, box)) continue;
    final corners = [
      for (var k = 0; k < 8; k++)
        _toWorld(d.agent.world, [
          box[(k & 1) * 3],
          box[1 + ((k >> 1) & 1) * 3],
          box[2 + ((k >> 2) & 1) * 3],
        ]),
    ];
    boxes.add(corners);
    for (final c in corners) {
      for (var i = 0; i < 3; i++) {
        if (_f(lo[i] - c[i]) >= 0) lo[i] = c[i];
        if (_f(hi[i] - c[i]) < 0) hi[i] = c[i];
      }
    }
  }
  if (lo[0] > hi[0]) return null;
  final half = _f(0.5);
  final centre = [for (var i = 0; i < 3; i++) _f(_f(lo[i] + hi[i]) * half)];
  final e = [for (var i = 0; i < 3; i++) _f(centre[i] - lo[i])];
  final radius = ucrt.sqrtf(
    _f(_f(_f(e[1] * e[1]) + _f(e[0] * e[0])) + _f(e[2] * e[2])),
  );
  // Only while the rig's sphere is in a view within its max distance.
  final maxDistance = _f(s2Float(rig.keys, 'CinRig - Shadow Max Distance', 0));
  final cam = f.view;
  final view = s2ViewMatrix(cam.rotation, cam.position);
  final planes = s2FrustumPlanes(
    Float32List.sublistView(f.camera, 0, 64).toList(),
  );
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
  final dir = s2LightDirection(
    s2Rotate([for (final x in light.rotation) _f(x)], const [0, 0, 1]),
  );
  final two = _f(2);
  final pos = [
    for (var i = 0; i < 3; i++) _f(centre[i] - _f(_f(radius * dir[i]) * two)),
  ];
  final q = _lookRotation(pos, centre);
  final v = s2ViewMatrix(q, pos);
  final mn = [double.infinity, double.infinity, double.infinity];
  final mx = [-double.infinity, -double.infinity, -double.infinity];
  for (final corners in boxes) {
    for (final c in corners) {
      for (var j = 0; j < 3; j++) {
        final x = _f(
          _f(_f(_f(c[0] * v[j]) + _f(c[1] * v[4 + j])) + _f(c[2] * v[8 + j])) +
              v[12 + j],
        );
        if (_f(mn[j] - x) >= 0) mn[j] = x;
        if (_f(mx[j] - x) < 0) mx[j] = x;
      }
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

/// A point through a world matrix (Matrix4 storage, the exe's row-vector
/// layout).
List<double> _toWorld(Float32List w, List<double> p) => [
  for (var j = 0; j < 3; j++)
    _f(
      _f(_f(_f(p[0] * w[j]) + _f(p[1] * w[4 + j])) + _f(p[2] * w[8 + j])) +
          w[12 + j],
    ),
];

void _rigPasses(
  S2Frame f,
  S2CinRig rig,
  List<S2MeshDraw> draws,
  _RigView v,
  int k,
) {
  final c = f.context;
  final members = f.index.members[0]!;
  // A new camera's defaults beyond the projection: field of view −1 unit,
  // the game's aspect, no last frame. [formats/s2/lighting.md] [ORACLE2 A2 pass 3]
  S2CameraView camera() => S2CameraView(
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
    prevView: s2ViewMatrix(const [0, 0, 0, 1], const [0, 0, 0]),
    gameWidth: c.width,
    gameHeight: c.height,
  );
  final camBytes = buildS2BufferCamera(members, camera()).$1.bytes;
  // The rig camera by role, so its members' draws can be kept.
  final blocks = {
    'BufferCamera': c.role(S2FrameRole('BufferCamera cinShadow $k'), camBytes),
  };
  final map = c.target(
    'localShadowMap',
    const S2TargetSpec(_side, _side, 'D16', samples: 2),
  );
  final pass = c.renderPass(
    'cinShadow $k',
    const [],
    depth: S2Attachment(map, clearDepth: 1, clearStencil: 0),
  );
  for (final d in draws) {
    if (d.translucent) continue;
    final draw = s2MeshDrawPlan(
      f,
      d,
      passType: 1,
      blocks: blocks,
      state: d.doubleSided ? _twoSided : _oneSided,
      viewport: const [0, 0, 504.0, 504.0, 0, 1],
      keep: 'cinShadow $k',
    );
    if (draw != null) pass.draws.add(draw);
  }
  final temp = c.target(
    'localMomentTemp',
    const S2TargetSpec(_side, _side, 'R16G16B16A16_UNORM', storage: true),
  );
  final out = c.target(
    'cinShadow$k',
    const S2TargetSpec(_side, _side, 'R16G16B16A16_UNORM', storage: true),
  );
  // The blur's radius from the rig's softness over the camera's box.
  // [formats/s2/lighting.md]
  final width = _f(2 / v.projection[0]), height = _f(2 / v.projection[5]);
  var radius = s2ShadowFilterRadius(
    s2Float(rig.keys, 'CinRig - Shadow Softness', 0),
    _f(width * height),
    _side.toDouble(),
  );
  if (radius > 4.5) radius = 4.5;
  final blur = s2ShadowBlur(radius);
  final cam = f.view;
  final shadow = buildS2BufferShadow(
    S2ShadowView.momentBlur(
      cameraView: s2ViewMatrix(cam.rotation, cam.position),
      cameraFar: _f(cam.far),
      filterRadius: radius,
      resolution: _side,
    ),
    f.index.members[9]!,
  ).bytes;
  final d = S2PostDraws(f)
    ..dispatch(
      'cinBlurH $k',
      c.programOrNull('CS_EnvLightMakeEVSM_Blur${blur}_H', [
        'SHADOW_RESOLUTION_MED',
      ]),
      const [1, _side, 1],
      blocks: {
        'BufferCamera': camBytes,
        'BufferSimple': s2SharedBufferSimple(f.index.members[11]!).bytes,
        'BufferShadow': shadow,
      },
      textures: {'Sampler_sPostOutput0': S2TargetTexture(map)},
      storage: {'u0': S2ImageRef(temp)},
    );
  d.dispatch(
    'cinBlurV $k',
    c.programOrNull('CS_EnvLightMakeEVSM_Blur${blur}_V', [
      'SHADOW_RESOLUTION_MED',
    ]),
    const [_side, 1, 1],
    blocks: {'BufferCamera': camBytes, 'BufferShadow': shadow},
    textures: {'Sampler_sPostOutput0': S2TargetTexture(temp)},
    storage: {'u0': S2ImageRef(out)},
  );
  final w2s = _worldToShadow(s2MatrixMultiply(v.view, v.projection));
  // One texture object per rig slot for every frame: the draws that read
  // it can be kept.
  while (_rigTextures.length <= k) {
    _rigTextures.add(S2TargetTexture('cinShadow${_rigTextures.length}'));
  }
  final texture = _rigTextures[k];
  f.cinShadow ??= texture;
  for (final dr in draws) {
    f.cinWorldToShadow[dr.agent.name] = w2s;
    f.cinShadows[dr.agent.name] = texture;
  }
}

final _rigTextures = <S2TargetTexture>[];

/// A rig member's draw state, by `Material - Double Sided`.
const _twoSided = S2DrawState(cull: 'none', depthFunc: 'lessEqual');
const _oneSided = S2DrawState(depthFunc: 'lessEqual');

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
