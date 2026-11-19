import 'dart:typed_data';

import 'package:mcsm_kept/mcsm_kept.dart';

import '../buffers/camera_buffer.dart';
import '../buffers/light_env_buffers.dart';
import '../buffers/simple_buffers.dart';
import '../constant_block.dart';
import '../frame_plan.dart';
import '../lighting/light_env_model.dart';
import '../shader_index.dart' show Program;
import 'cin_shadow_passes.dart';
import 'frame_builder.dart';
import 'frame_targets.dart';
import 'local_shadow_views.dart';
import 'mesh_draws.dart';
import 'moment_shadow.dart';
import 'post_draws.dart';
import 'shadow_atlas.dart';
import 'shadow_cells.dart';
import 'shadow_mips.dart';

const _atlasSide = 1024;

/// The blurs' resolution feature for a light's map side, which is its
/// atlas cell's: 1024 (level 0) none, 504 (level 1) MED, 244 (level 2)
/// LOW. [ORACLE2 ep201 Treasure Room Intro, eids 671–832: 504 with MED]
/// [ORACLE2 ep201 Cave Wonders Tunnels, cs_wheresPetra_1 6.933 s: the
/// 1024 maps' blurs clamp to 1023] [INF LOW for 244]
List<String> _resolution(int side) => switch (side) {
  1024 => const [],
  504 => const ['SHADOW_RESOLUTION_MED'],
  _ => const ['SHADOW_RESOLUTION_LOW'],
};

/// VAR_CAMERA_CLIP_PLANES, which the local shadow maps' draws ask for.
const localShadowClipPlanes = 1 << 13;

/// Local lights' shadows (formats/s2/lighting.md "Local lights' shadows"):
/// each light the atlas allocation gave a cell (shadowCells) has a
/// 2-sample depth map as wide as its cell (a point light's four faces
/// packed in it, each clipped to its region). The exe's horizontal blur
/// takes the nearer of its moving casters' map and its static casters'
/// cached map, also when nothing moves; the port draws both sets into one
/// map bound as both inputs, which gives the same minimum. The vertical
/// blur writes the light's atlas cell; lights draw layer by layer, the
/// later-listed first, then the layer's mips. [ORACLE2 ep201 Treasure Room
/// Intro, passes 4–14] [ORACLE2 ep201 Cave Wonders Tunnels, cs_wheresPetra_1
/// 6.933 s: passes 5–27]
void addLocalShadows(BuildFrame f) {
  // The rigs' self-shadows come first. [ORACLE2 A2 and first choice, pass 3]
  addCinShadows(f);
  final alloc = shadowCells(f);
  // The lights by layer in scratch, each layer's later-listed first (perf:
  // a map, lists and the sorted keys a frame).
  final byLayer = _byLayer..clear();
  final layers = _layers..clear();
  var used = 0;
  for (final (l, cell) in alloc.local) {
    var list = byLayer[cell.layer];
    if (list == null) {
      if (used == _layerLists.length) _layerLists.add(KeptList());
      list = byLayer[cell.layer] = _layerLists[used++]..clear();
      layers.add(cell.layer);
    }
    list.insert(0, (l, cell));
  }
  layers.sort();
  final rects = _rects;
  for (var i = 0; i < layers.length; i++) {
    final layer = layers[i];
    rects.clear();
    // The layer's mips hold while each of its lights' maps does.
    // alloc: once per atlas layer
    final of = _layerSeen[layer] ??= _Seen();
    of.begin();
    // A light without a stamp draws anew each frame, and the mips with it.
    var every = false;
    for (final (l, cell) in byLayer[layer]!) {
      final k = _keepOf(f, l, cell);
      f.lightShadows[l.name] = k.shadow!;
      final stamp = _lightPasses(f, l, k, localCasters(f, l), layer);
      if (stamp == 0) every = true;
      of.add(stamp);
      rects.add(k.rect!);
    }
    if (!of.end()) _layerStamps[layer] = ++_stamps;
    if (rects.isNotEmpty) {
      atlasMips(
        f,
        layer,
        rects,
        stamp: every ? 0 : _layerStamps[layer] ?? 0,
      );
    }
  }
}

/// Per atlas layer, its lights' stamps as last seen and the stamp of the
/// mips made of them.
final _layerSeen = <int, _Seen>{};
final _layerStamps = <int, int>{};

final _byLayer = KeptMap<int, KeptList<(EnvLight, AtlasCell)>>();
final _layerLists = <KeptList<(EnvLight, AtlasCell)>>[];
final _layers = KeptList<int>();
final _rects = KeptList<AtlasRect>();

/// A light's shadow as last made, kept by light name: its names, roles
/// and the blur's blocks and maps, and what its cell and the light give
/// (its LightShadow, views, rectangle and blur cameras) while the light
/// and its cell hold (perf: names, maps, lists, views and blocks per
/// light a frame).
final class _LocalKeep {
  _LocalKeep(String name)
    : pass = 'localShadow $name',
      blurH = 'localBlurH $name',
      blurV = 'localBlurV $name';
  final String pass, blurH, blurV;

  /// Per view: its draws' keep slot, camera role, blocks and viewport.
  final slots = <String>[];
  final roles = <FrameRole>[];
  final blocks = <Map<String, Uint8List>>[];
  final viewports = <List<double>>[];

  /// What the light and its cell gave, with the shader index's tables.
  EnvLight? light;
  int lightVersion = -1;
  Object? index;
  int layer = -1, level = -1, x = -1, y = -1, side = -1;
  double scale = 0, offsetX = 0, offsetY = 0;
  LightShadow? shadow;
  List<LocalShadowView> views = const [];
  AtlasRect? rect;
  Uint8List? camera, cellCamera;
  double radius = 0;

  /// The blurs' BufferShadow.
  final blurShadow = KeptMomentShadow();

  /// The blurs' programs, their blocks, textures and storage, refilled.
  Object? programsOf;
  int programsBlur = -1, programsSide = -1;
  Program? h, v;
  final hBlocks = <String, Uint8List>{};
  final vBlocks = <String, Uint8List>{};
  final hTextures = <String, TextureRef>{};
  final vTextures = <String, TextureRef>{};
  final hStorage = <String, StorageRef>{};
  final vStorage = <String, StorageRef>{};

  /// How often the light's and its cell's values above were made again.
  int made = 0;

  /// What the light's passes last made: their stamp (FramePlan.retained),
  /// the slots and frame it was given in, [made] then, and what the map's
  /// draws were and bound ([_Seen]).
  int stamp = 0, heldFrame = -2, heldMade = -1;
  Object? heldIn;
  // alloc: once per light
  final seen = _Seen();
}

/// What a light's shadow passes were made of last frame, in order: the
/// map's draws, the bytes of each frame role they bind and the blurs'
/// blocks, by identity. A draw kept from frame to frame is the same object
/// and a role's bytes are while they hold (a ring's next block otherwise),
/// so the same objects in the same order make the same map.
final class _Seen {
  // alloc: once per light or atlas layer
  final _of = KeptList<Object?>();
  int _at = 0;
  bool _differs = false;

  void begin() {
    _at = 0;
    _differs = false;
  }

  void add(Object? o) {
    final of = _of;
    if (_at < of.length) {
      if (!identical(of[_at], o)) {
        of[_at] = o;
        _differs = true;
      }
    } else {
      of.add(o);
      _differs = true;
    }
    _at++;
  }

  /// Whether this frame's were last frame's.
  bool end() {
    if (_at != _of.length) {
      _of.length = _at;
      _differs = true;
    }
    return !_differs;
  }
}

/// Stamps so far. They start at the clock so that a builder started again
/// (another isolate) gives none a runner has run; they are not part of
/// what a plan draws.
int _stamps = DateTime.now().microsecondsSinceEpoch & 0x3fffffffffff;

/// The walk's state while a draw's blocks are seen ([_seeBlock]: a kept
/// function for Map.forEach; perf: an iterator per draw's map a frame).
_Seen? _seeing;
Map<Uint8List, Uint8List>? _seeingRoles;

void _seeBlock(String _, Uint8List block) {
  if (block.isEmpty) _seeing!.add(_seeingRoles![block]);
}

final _localKeeps = <String, _LocalKeep>{};

/// [l]'s keep with what [l] and [cell] give, made again when either (or
/// the shader index) changed.
_LocalKeep _keepOf(BuildFrame f, EnvLight l, AtlasCell cell) {
  final k = _localKeeps[l.name] ??= _LocalKeep(l.name);
  final x = (cell.offsetX * _atlasSide).round();
  final y = (cell.offsetY * _atlasSide).round();
  final side = cell.side(_atlasSide);
  if (identical(k.light, l) &&
      k.lightVersion == l.version &&
      identical(k.index, f.index) &&
      k.layer == cell.layer &&
      k.level == cell.level &&
      k.x == x &&
      k.y == y &&
      k.side == side &&
      _same(k.scale, cell.scale) &&
      _same(k.offsetX, cell.offsetX) &&
      _same(k.offsetY, cell.offsetY)) {
    return k;
  }
  k
    ..light = l
    ..lightVersion = l.version
    ..index = f.index
    ..programsOf = null
    ..layer = cell.layer
    ..level = cell.level
    ..x = x
    ..y = y
    ..side = side
    ..scale = cell.scale
    ..offsetX = cell.offsetX
    ..offsetY = cell.offsetY
    ..shadow = LightShadow(
      layer: cell.layer,
      scale: cell.scale,
      offsetX: cell.offsetX,
      offsetY: cell.offsetY,
      matrices: l.type == LightType.spot
          ? spotShadowMatrix(l)
          : pointShadowMatrices(l),
    )
    ..views = l.type == LightType.spot
        ? [spotShadowView(l, side: side)]
        : pointShadowViews(l, side: side)
    ..rect = (
      x / _atlasSide,
      y / _atlasSide,
      (x + side) / _atlasSide,
      (y + side) / _atlasSide,
    )
    ..camera = null
    ..cellCamera = null
    ..made += 1;
  // The blur's radius from the light's softness over its lit area.
  // [formats/s2/lighting.md]
  final radius = shadowFilterRadius(
    l.shadowSoftness,
    localShadowArea(
      spot: l.type == LightType.spot,
      radius: l.radius,
      outerAngle: l.outerAngle,
    ),
    side.toDouble(),
  );
  k.radius = radius > 4.5 ? 4.5 : radius;
  return k;
}

/// The same double, bit for bit.
bool _same(double a, double b) => a == b && a.isNegative == b.isNegative;

/// The casters of light [l]: default batches of visible agents casting env
/// shadows, in a light group the light lights (lightGroupMask meeting
/// its Groups), whose bounding spheres as posed (meshDrawPosedSphere) reach
/// the light's sphere;
/// translucent ones too (the glass block casts). The exe's dynamic map
/// draws the moving ones (not `Render Static`), its cached map the static
/// ones. [ORACLE2 ep201 Treasure Room Intro, passes 4, 9, 10: one pedestal
/// object each] [INF]
List<MeshDraw> localCasters(BuildFrame f, EnvLight l) =>
    (_lightCasters[f] ??= {})[l] ??= _newLocalCasters(f, l);

// Once per frame and light: the cells ask whether a light has any, its
// passes draw them (perf: a list per ask). Gathered in scratch and kept per
// light name while they hold (perf: a list per light a frame).
List<MeshDraw> _newLocalCasters(BuildFrame f, EnvLight l) {
  final env = _envCasters[f] ??= _envOf(f);
  final out = _gathered..clear();
  final p = l.position, radius = l.radius;
  for (var i = 0; i < env.length; i++) {
    final d = env[i];
    if (d.groupMask & l.groups != 0 && _reaches(d, p, radius)) out.add(d);
  }
  return _keptCasters[l.name] = keptCopyOf(_keptCasters[l.name], out);
}

List<MeshDraw> _envOf(BuildFrame f) {
  final out = _gathered..clear();
  final draws = meshDraws(f);
  for (var i = 0; i < draws.length; i++) {
    if (draws[i].castsEnvShadow) out.add(draws[i]);
  }
  return _keptEnv = keptCopyOf(_keptEnv, out);
}

final _gathered = KeptList<MeshDraw>();
final _keptCasters = <String, List<MeshDraw>>{};
List<MeshDraw>? _keptEnv;

final _lightCasters = Expando<Map<EnvLight, List<MeshDraw>>>(
  'local casters by light',
);

/// The frame's draws that cast env-light shadows, in frame order: every
/// light's casters come from them (a scan of every draw per light was).
final _envCasters = Expando<List<MeshDraw>>('s2 env-shadow casters');

bool _reaches(MeshDraw d, List<double> p, double radius) {
  final s = meshDrawPosedSphere(d);
  final dx = s.x - p[0], dy = s.y - p[1], dz = s.z - p[2];
  final r = s.r + radius;
  return dx * dx + dy * dy + dz * dz <= r * r;
}

/// The light's passes; returns the stamp of what they make, a new one
/// unless everything they are made of is last frame's (0 without slots).
int _lightPasses(
  BuildFrame f,
  EnvLight l,
  _LocalKeep k,
  List<MeshDraw> casters,
  int layer,
) {
  final c = f.context;
  final side = k.side, views = k.views;
  final map = c.target(
    'localShadowMap$side',
    TargetSpec(side, side, 'D16', samples: 2),
  );
  final temp = c.target(
    'localMomentTemp$side',
    TargetSpec(side, side, 'R16G16B16A16_UNORM', storage: true),
  );
  final pass = c.renderPass(
    k.pass,
    const [],
    depth: Attachment(map, clearDepth: 1, clearStencil: 0),
  );
  final members = f.index.members[0]!;
  var skinned = false;
  for (var i = 0; i < views.length; i++) {
    final v = views[i];
    if (k.slots.length == i) {
      final slot = '${k.pass} $i';
      final role = FrameRole('BufferCamera $slot');
      k.slots.add(slot);
      k.roles.add(role);
      k.blocks.add({'BufferCamera': role.block});
      k.viewports.add(const []);
    }
    // The view's camera by role, so its casters' draws can be kept; filled
    // in scratch and copied into the role's ring only when it changed.
    final camera = ConstantBlock.scratch(members);
    bufferCameraInto(camera, v.camera(side, side));
    c.roleFrom(k.roles[i], camera);
    var viewport = k.viewports[i];
    final vp = v.viewport;
    if (viewport.length != vp.length + 2 || !_sameStart(viewport, vp)) {
      viewport = k.viewports[i] = List.unmodifiable([...vp, 0.0, 1.0]);
    }
    final blocks = k.blocks[i], slot = k.slots[i];
    for (final d in casters) {
      if (!meshDrawInShadowFace(d, v)) continue;
      // A skinned caster's vertices are the frame's, whatever its draw.
      if (d.skinned) skinned = true;
      final draw = meshDrawPlan(
        f,
        d,
        passType: 2,
        passBits: localShadowClipPlanes,
        blocks: blocks,
        viewport: viewport,
        keep: slot,
      );
      if (draw != null) pass.draws.add(draw);
    }
  }
  // The blurs bind the light's first view's camera, the vertical one over
  // the light's atlas cell. [ORACLE2 ep201 Treasure Room Intro, eids 671, 676]
  final first = views.first;
  final camera = k.camera ??= buildBufferCamera(
    members,
    first.camera(side, side, clip: false, at: const [0, 0], side: side),
  ).$1.bytes;
  final cellCamera = k.cellCamera ??= buildBufferCamera(
    members,
    first.camera(
      _atlasSide,
      _atlasSide,
      clip: false,
      at: [k.x, k.y],
      side: side,
    ),
  ).$1.bytes;
  final radius = k.radius;
  final shadow = k.blurShadow.of(f, radius, side);
  final simple = sharedBufferSimple(f.index.members[11]!).bytes;
  final d = PostDraws(f);
  final blur = shadowBlur(radius);
  if (!identical(k.programsOf, f.index) ||
      k.programsBlur != blur ||
      k.programsSide != side ||
      k.h == null ||
      (k.v == null && blur != 0)) {
    k
      ..programsOf = f.index
      ..programsBlur = blur
      ..programsSide = side
      ..h = c.programOrNull(
        blur == 0
            ? 'CS_EnvLightMakeEVSM_Blur0'
            : 'CS_EnvLightMakeEVSM_Blur${blur}_H',
        [
          'SHADOW_INPUT_2x',
          if (blur == 0) 'POST_TEXTURE_ARRAY',
          ..._resolution(side),
        ],
      )
      ..v = blur == 0
          ? null
          : c.programOrNull('CS_EnvLightMakeEVSM_Blur${blur}_V', [
              'POST_TEXTURE_ARRAY',
              ..._resolution(side),
            ]);
  }
  // The stamp: last frame's while the light, its cell, the map's draws,
  // what they bind and the blurs' blocks are last frame's, in these slots.
  final slots = c.slots;
  final seen = k.seen..begin();
  final draws = pass.draws;
  _seeing = seen;
  _seeingRoles = c.frameBlocks;
  for (var i = 0; i < draws.length; i++) {
    final d = draws[i];
    seen.add(d);
    d.vertexResources.blocks.forEach(_seeBlock);
    d.pixelResources.blocks.forEach(_seeBlock);
  }
  _seeing = null;
  _seeingRoles = null;
  seen
    ..add(shadow)
    ..add(simple)
    ..add(k.h)
    ..add(k.v);
  final held =
      seen.end() &&
      !skinned &&
      slots != null &&
      identical(k.heldIn, slots) &&
      k.heldFrame == slots.frame - 1 &&
      k.heldMade == k.made;
  if (!held) k.stamp = ++_stamps;
  k
    ..heldIn = slots
    ..heldFrame = slots?.frame ?? -2
    ..heldMade = k.made;
  final stamp = slots == null || skinned ? 0 : k.stamp;
  c
    ..retain(k.pass, stamp)
    ..retain(k.blurH, stamp);
  if (blur != 0) c.retain(k.blurV, stamp);
  if (blur == 0) {
    // No blur: the map's moments straight into the light's atlas cell.
    if (k.h case final h?) {
      d.dispatch(
        k.blurH,
        h,
        unblurredGroups(side),
        blocks: k.hBlocks
          ..['BufferCamera'] = cellCamera
          ..['BufferSimple'] = simple
          ..['BufferShadow'] = shadow,
        textures: k.hTextures
          ..['Sampler_sPostOutput0'] = PostDraws.tex(map)
          ..['Sampler_sPostInput1'] = PostDraws.tex(map),
        storage: k.hStorage
          ..['u0'] = PostDraws.image(TargetNames.shadowAtlas, layer),
      );
    }
    return stamp;
  }
  if (k.h case final h?) {
    d.dispatch(
      k.blurH,
      h,
      [1, side, 1],
      blocks: k.hBlocks
        ..['BufferCamera'] = camera
        ..['BufferSimple'] = simple
        ..['BufferShadow'] = shadow,
      textures: k.hTextures
        ..['Sampler_sPostOutput0'] = PostDraws.tex(map)
        ..['Sampler_sPostInput1'] = PostDraws.tex(map),
      storage: k.hStorage..['u0'] = PostDraws.image(temp),
    );
  }
  if (k.v case final v?) {
    d.dispatch(
      k.blurV,
      v,
      [side, 1, 1],
      blocks: k.vBlocks
        ..['BufferCamera'] = cellCamera
        ..['BufferShadow'] = shadow,
      textures: k.vTextures..['Sampler_sPostOutput0'] = PostDraws.tex(temp),
      storage: k.vStorage
        ..['u0'] = PostDraws.image(TargetNames.shadowAtlas, layer),
    );
  }
  return stamp;
}

/// Whether [a] starts with [b]'s values.
bool _sameStart(List<double> a, List<double> b) {
  for (var i = 0; i < b.length; i++) {
    if (!_same(a[i], b[i])) return false;
  }
  return true;
}
