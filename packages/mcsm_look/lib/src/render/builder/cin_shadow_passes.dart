import 'dart:typed_data';

import 'package:mcsm_math/ucrt.dart' as ucrt;
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:prismarine_kept/prismarine_kept.dart';

import '../buffers/camera_buffer.dart';
import '../buffers/light_cin_buffers.dart';
import '../buffers/simple_buffers.dart';
import '../constant_block.dart';
import '../exe_matrix.dart';
import '../frame_source.dart';
import '../lighting/light_env.dart';
import '../lighting/light_env_model.dart';
import '../shader_index.dart' show Program;
import 'effect_passes.dart';
import 'mesh_draws.dart';
import 'moment_shadow.dart';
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
  final taken = _taken..clear();
  _rigFrame++;
  for (final rig in rigs.keys) {
    final draws = rigs[rig]!;
    final k = _slotOf(rig, taken);
    final slot = _slotAt(k);
    if (!_rigView(f, rig, draws, slot)) continue;
    taken.add(k);
    _keepSlot(rig, k);
    // The members' shadow texture and rows, before any draw of theirs is
    // planned: a draw's kept state takes the agent's rig shadow when the
    // agent is first asked for in a frame, which is in this rig's own pass.
    // Read before they were set, it never changed, and the main pass kept
    // a member's draw with the slot's texture of the frame it was made in:
    // a rig coming into view moves the later rigs a slot on, and such a
    // draw then read another rig's map through its own rows (Nurm under
    // Jesse's shadow map once Jack walked into the map shop's shot).
    matrixMultiplyInto(slot.view, slot.projection, _vp);
    _worldToShadow(_vp, slot.rows);
    f.cinShadow ??= slot.texture;
    for (var i = 0; i < draws.length; i++) {
      final name = draws[i].agent.name;
      f.cinWorldToShadow[name] = slot.rows;
      f.cinShadows[name] = slot.texture;
    }
    _rigPasses(f, rig, draws, slot);
  }
}

/// The slot of [rig] this frame: the one it had while no other rig took it,
/// so its members' draws read the same texture from frame to frame and are
/// kept; else the first slot of no rig, or past [_rigSlots] slots the one
/// drawn longest ago. [taken]: the slots of this frame's rigs so far.
int _slotOf(CinRig rig, KeptSet<int> taken) {
  final name = rig.name;
  if (name != null) {
    final had = _slotOfRig[name];
    if (had != null && !taken.contains(had) && _rigOfSlot[had] == name) {
      return had;
    }
  }
  var k = -1;
  for (var i = 0; i < _rigOfSlot.length; i++) {
    if (taken.contains(i)) continue;
    if (_rigOfSlot[i] == null) return i;
    if (k < 0 || _drawnAt[i] < _drawnAt[k]) k = i;
  }
  if (_rigOfSlot.length < _rigSlots) return _rigOfSlot.length;
  return k >= 0 ? k : _rigOfSlot.length;
}

/// Gives slot [k] to [rig], which draws in it this frame.
void _keepSlot(CinRig rig, int k) {
  while (_rigOfSlot.length <= k) {
    _rigOfSlot.add(null);
    _drawnAt.add(-1);
  }
  _drawnAt[k] = _rigFrame;
  final name = rig.name;
  if (_rigOfSlot[k] == name) return;
  if (_rigOfSlot[k] case final old?) _slotOfRig.remove(old);
  _rigOfSlot[k] = name;
  if (name != null) _slotOfRig[name] = k;
}

/// The most rig slots kept for their rigs. A rig past them takes the slot
/// drawn longest ago.
const _rigSlots = 16;

/// Each rig's slot by its agent's name, each slot's rig and the frame each
/// slot last drew in.
final _slotOfRig = <String, int>{};
final _rigOfSlot = <String?>[];
final _drawnAt = <int>[];
final _taken = KeptSet<int>();
var _rigFrame = 0;

final _rigs = KeptMap<CinRig, KeptList<MeshDraw>>.identity();
final _rigLists = <KeptList<MeshDraw>>[];

/// Rig slot [k]: its pass, role, target, dispatch names and texture,
/// made once; its camera, written in place each frame it draws; and the
/// blur's programs, maps and shadow block, kept while their inputs hold
/// (perf: lists, maps, blocks and names per rig a frame).
final class _RigSlot {
  _RigSlot(int k)
    : role = FrameRole('BufferCamera cinShadow $k'),
      pass = 'cinShadow $k',
      target = 'cinShadow$k',
      blurH = 'cinBlurH $k',
      blurV = 'cinBlurV $k',
      texture = TargetTexture('cinShadow$k');
  final FrameRole role;
  final String pass, target, blurH, blurV;
  final TargetTexture texture;
  late final Map<String, Uint8List> blocks = {'BufferCamera': role.block};

  /// The rig camera: view, projection and position, near and far.
  final view = Float64List(16), projection = Float64List(16);
  final position = Float64List(3);
  double near = 0, far = 0;

  /// BufferLightCin's world-to-shadow rows, for its members' draws.
  final rows = Float64List(12);

  /// The key light's direction while its rotation holds.
  final keyRotation = Float64List(4)..[0] = double.nan;
  final direction = Float64List(3);

  final blurShadow = KeptMomentShadow();
  Object? programsOf;
  int programsBlur = -1;
  Program? h, v;
  final hBlocks = <String, Uint8List>{};
  final vBlocks = <String, Uint8List>{};
  final hTextures = <String, TextureRef>{};
  final vTextures = <String, TextureRef>{};
  final hStorage = <String, StorageRef>{};
  final vStorage = <String, StorageRef>{};
}

final _slots = <_RigSlot>[];

_RigSlot _slotAt(int k) {
  while (_slots.length <= k) {
    _slots.add(_RigSlot(_slots.length));
  }
  return _slots[k];
}

/// The rig camera's last view: identity, made once.
final _identityView = viewMatrix(const [0, 0, 0, 1], const [0, 0, 0]);

/// A member's volume, filled per member (no allocation a frame).
final _box = Float64List(6);

/// [_rigView]'s scratch: the bounds and the members' box corners (x, y, z
/// per corner).
final _lo = Float64List(3), _hi = Float64List(3);
var _corners = Float64List(24 * 8);

/// Whether [rig]'s shadow draws this frame; its camera written into
/// [slot] when it does.
bool _rigView(BuildFrame f, CinRig rig, List<MeshDraw> draws, _RigSlot slot) {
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
  if (lo[0] > hi[0]) return false;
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
    if (d < -radius) return false;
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
  if (_f(depth - maxDistance) >= 0) return false;
  final rotation = rig.key!.rotation;
  final dir = slot.direction, had = slot.keyRotation;
  if (!_sameRotation(had, rotation)) {
    for (var i = 0; i < 4; i++) {
      had[i] = rotation[i];
    }
    dir.setAll(
      0,
      lightDirection(
        quatRotate([for (final x in rotation) _f(x)], const [0, 0, 1]),
      ),
    );
  }
  final two = _f(2);
  final pos = slot.position;
  for (var i = 0; i < 3; i++) {
    pos[i] = _f(centre[i] - _f(_f(radius * dir[i]) * two));
  }
  final q = _lookRotation(pos, centre);
  final v = slot.view;
  viewMatrixOf(q[0], q[1], q[2], q[3], pos[0], pos[1], pos[2], v);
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
  _ortho(mn[0], mx[0], mn[1], mx[1], near, far, slot.projection);
  slot
    ..near = near
    ..far = far;
  return true;
}

/// The same rotation, bit for bit.
bool _sameRotation(Float64List a, List<double> b) {
  for (var i = 0; i < 4; i++) {
    if (a[i] != b[i] || a[i].isNegative != b[i].isNegative) return false;
  }
  return true;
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
/// normalised, into scratch. [formats/s2/lighting.md]
Float64List _lookRotation(Float64List from, Float64List to) {
  final d0 = _f(to[0] - from[0]),
      d1 = _f(to[1] - from[1]),
      d2 = _f(to[2] - from[2]);
  final len2 = _f(_f(_f(d0 * d0) + _f(d1 * d1)) + _f(d2 * d2));
  final inv = _f(1 / (_f(len2 - 1e-20) >= 0 ? ucrt.sqrtf(len2) : 1.0));
  final u0 = _f(d0 * inv), u1 = _f(d1 * inv), u2 = _f(d2 * inv);
  final yaw = ucrt.atan2f(u0, u2);
  final pitch = -ucrt.asinf(u1);
  final sb = ucrt.sinf(_f(yaw * 0.5)), cb = ucrt.cosf(_f(yaw * 0.5));
  final sa = ucrt.sinf(_f(pitch * 0.5)), ca = ucrt.cosf(_f(pitch * 0.5));
  // Roll 0; the products in double, as the exe composes yaw (Y), pitch
  // (X) and roll (Z).
  final q0 = _f(cb * sa), q1 = _f(sb * ca), q2 = _f(-(sb * sa));
  final q3 = _f(cb * ca);
  final n2 = _f(_f(_f(_f(q0 * q0) + _f(q1 * q1)) + _f(q2 * q2)) + _f(q3 * q3));
  final s = _f(1 / ucrt.sqrtf(n2));
  return _q
    ..[0] = _f(q0 * s)
    ..[1] = _f(q1 * s)
    ..[2] = _f(q2 * s)
    ..[3] = _f(q3 * s);
}

final _q = Float64List(4);

/// Direct3D's right-handed off-centre orthographic projection, into [out].
void _ortho(
  double l,
  double r,
  double b,
  double t,
  double n,
  double f,
  Float64List out,
) {
  out
    ..fillRange(0, 16, 0)
    ..[0] = _f(2 / _f(r - l))
    ..[5] = _f(2 / _f(t - b))
    ..[10] = _f(1 / _f(n - f))
    ..[12] = _f(_f(l + r) / _f(l - r))
    ..[13] = _f(_f(t + b) / _f(b - t))
    ..[14] = _f(n / _f(n - f))
    ..[15] = 1;
}

void _rigPasses(BuildFrame f, CinRig rig, List<MeshDraw> draws, _RigSlot s) {
  final c = f.context;
  final members = f.index.members[0]!;
  // A new camera's defaults beyond the projection: field of view −1 unit,
  // the game's aspect, no last frame. [formats/s2/lighting.md] [ORACLE2 A2 pass 3]
  final camera = ConstantBlock.scratch(members);
  bufferCameraInto(
    camera,
    CameraBufferView(
      rotation: const [0, 0, 0, 1],
      position: s.position,
      fovY: _f(-1 * _f(3.141592653589793 / 240)),
      near: s.near,
      far: s.far,
      aspect: _f(16 / 9),
      width: _side,
      height: _side,
      reversedDepth: false,
      view: s.view,
      projection: s.projection,
      prevView: _identityView,
      gameWidth: c.width,
      gameHeight: c.height,
    ),
  );
  // The rig camera by role, so its members' draws can be kept; its bytes
  // in the role's ring, which the blurs bind too.
  final camBytes = c.roleFrom(s.role, camera);
  final map = c.target(
    'localShadowMap',
    const TargetSpec(_side, _side, 'D16', samples: 2),
  );
  final pass = c.renderPass(
    s.pass,
    const [],
    depth: Attachment(map, clearDepth: 1, clearStencil: 0),
  );
  for (final d in draws) {
    if (d.translucent) continue;
    final draw = meshDrawPlan(
      f,
      d,
      passType: 1,
      blocks: s.blocks,
      state: d.doubleSided ? _twoSided : _oneSided,
      viewport: const [0, 0, 504.0, 504.0, 0, 1],
      keep: s.pass,
    );
    if (draw != null) pass.draws.add(draw);
  }
  final temp = c.target(
    'localMomentTemp',
    const TargetSpec(_side, _side, 'R16G16B16A16_UNORM', storage: true),
  );
  final out = c.target(
    s.target,
    const TargetSpec(_side, _side, 'R16G16B16A16_UNORM', storage: true),
  );
  // The blur's radius from the rig's softness over the camera's box.
  // [formats/s2/lighting.md]
  final width = _f(2 / s.projection[0]), height = _f(2 / s.projection[5]);
  var radius = shadowFilterRadius(
    keyFloat(rig.keys, 'CinRig - Shadow Softness', 0),
    _f(width * height),
    _side.toDouble(),
  );
  if (radius > 4.5) radius = 4.5;
  final blur = shadowBlur(radius);
  final shadow = s.blurShadow.of(f, radius, _side);
  if (!identical(s.programsOf, f.index) ||
      s.programsBlur != blur ||
      s.h == null ||
      (s.v == null && blur != 0)) {
    s
      ..programsOf = f.index
      ..programsBlur = blur
      ..h = c.programOrNull(
        blur == 0
            ? 'CS_EnvLightMakeEVSM_Blur0'
            : 'CS_EnvLightMakeEVSM_Blur${blur}_H',
        ['SHADOW_RESOLUTION_MED'],
      )
      ..v = blur == 0
          ? null
          : c.programOrNull('CS_EnvLightMakeEVSM_Blur${blur}_V', [
              'SHADOW_RESOLUTION_MED',
            ]);
  }
  final d = PostDraws(f);
  if (blur == 0) {
    // No blur (CinRig - Shadow Softness 0): the map's moments as they are.
    d.dispatch(
      s.blurH,
      s.h,
      unblurredGroups(_side),
      blocks: s.hBlocks
        ..['BufferCamera'] = camBytes
        ..['BufferSimple'] = sharedBufferSimple(f.index.members[11]!).bytes
        ..['BufferShadow'] = shadow,
      textures: s.hTextures..['Sampler_sPostOutput0'] = PostDraws.tex(map),
      storage: s.hStorage..['u0'] = PostDraws.image(out),
    );
    return;
  }
  d.dispatch(
    s.blurH,
    s.h,
    const [1, _side, 1],
    blocks: s.hBlocks
      ..['BufferCamera'] = camBytes
      ..['BufferSimple'] = sharedBufferSimple(f.index.members[11]!).bytes
      ..['BufferShadow'] = shadow,
    textures: s.hTextures..['Sampler_sPostOutput0'] = PostDraws.tex(map),
    storage: s.hStorage..['u0'] = PostDraws.image(temp),
  );
  d.dispatch(
    s.blurV,
    s.v,
    const [_side, 1, 1],
    blocks: s.vBlocks
      ..['BufferCamera'] = camBytes
      ..['BufferShadow'] = shadow,
    textures: s.vTextures..['Sampler_sPostOutput0'] = PostDraws.tex(temp),
    storage: s.vStorage..['u0'] = PostDraws.image(out),
  );
}

final _vp = Float64List(16);

/// A rig member's draw state, by `Material - Double Sided`.
const _twoSided = DrawState(cull: 'none', depthFunc: 'lessEqual');
const _oneSided = DrawState(depthFunc: 'lessEqual');

/// BufferLightCin's world-to-shadow rows from the rig camera's
/// view-projection [vp] (row vectors) into [out]: x and y to texture space
/// (half, y flipped, offset a half), depth as it is.
/// [ORACLE2 ep201 Treasure Room Intro, first choice: sLightCinWorldToShadow]
void _worldToShadow(Float64List vp, Float64List out) {
  final h = _f(0.5);
  for (var i = 0; i < 4; i++) {
    out
      ..[i] = _f(vp[i * 4] * h)
      ..[4 + i] = _f(-vp[i * 4 + 1] * h)
      ..[8 + i] = vp[i * 4 + 2];
  }
  out
    ..[3] = _f(_f(vp[12] * h) + h)
    ..[7] = _f(_f(-vp[13] * h) + h);
}
