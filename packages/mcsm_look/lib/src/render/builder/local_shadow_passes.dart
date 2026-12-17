import 'dart:typed_data';

import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:prismarine_kept/prismarine_kept.dart';

import '../buffers/camera_buffer.dart';
import '../buffers/light_env_buffers.dart';
import '../buffers/simple_buffers.dart';
import '../constant_block.dart';
import '../lighting/light_env_model.dart';
import 'cin_shadow_passes.dart';
import 'effect_passes.dart';
import 'evsm_kernels.dart';
import 'frame_targets.dart';
import 'local_shadow_casters.dart';
import 'local_shadow_views.dart';
import 'mesh_draws.dart';
import 'moment_shadow.dart';
import 'post_draws.dart';
import 'shadow_atlas.dart';
import 'shadow_cells.dart';
import 'shadow_mips.dart';

const _atlasSide = 1024;

/// The blurs' resolution form for a light's map side, which is its atlas
/// cell's: 1024 (level 0) 0, 504 (level 1) 1 for the exe's
/// SHADOW_RESOLUTION_MED, 244 (level 2) 2 for SHADOW_RESOLUTION_LOW.
/// [ORACLE2 ep201 Treasure Room Intro, eids 671–832: 504 with MED]
/// [ORACLE2 ep201 Cave Wonders Tunnels, cs_wheresPetra_1 6.933 s: the
/// 1024 maps' blurs clamp to 1023] [INF LOW for 244]
int _resolution(int side) => switch (side) {
  1024 => 0,
  504 => 1,
  _ => 2,
};

/// VAR_CAMERA_CLIP_PLANES, which the local shadow maps' draws ask for.
const localShadowClipPlanes = 1 << 13;

/// The cascades' start instances, which `depth/shadow` declares in every
/// form and reads in its cascade form alone.
const _noStartInstances = {'sBufferStartInstance': textureNotRead};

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
      atlasMips(f, layer, rects, stamp: every ? 0 : _layerStamps[layer] ?? 0);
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
  final slots = <KeepSlot>[];
  final roles = <FrameRole>[];
  final blocks = <Map<String, Uint8List>>[];
  final viewports = <List<double>>[];

  /// Per view: its casters' last answers of the face test and its draws.
  // alloc: once per light
  final faces = <ShadowFaceMemo>[];

  /// Per view: its camera block. [camerasMade] is the count of [made] that
  /// the blocks were made for.
  // alloc: once per light
  final cameras = <ConstantBlock>[];
  int camerasMade = -1;

  /// The world corners of its casters' boxes this frame.
  // alloc: once per light
  final corners = CasterCorners();

  /// What the light and its cell gave, with the shader index's tables.
  EnvLight? light;
  int lightVersion = -1;

  /// The light's values that its views and matrices read ([_geometryOf]),
  /// as they were when they were made.
  // alloc: once per light
  final geometry = Float64List(_geometryLength);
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

  /// The map's draws by place as last seen and the role blocks each binds,
  /// vertex stage first, in its maps' order.
  // alloc: once per light
  final drawAt = KeptList<DrawPlan?>();
  // alloc: once per light
  final rolesAt = KeptList<List<Uint8List>>();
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

/// The role blocks that [d] binds, vertex stage first, in its maps' order.
// alloc-cold: a draw seen at a place for the first time
List<Uint8List> _rolesOf(DrawPlan d) {
  final out = _roles = <Uint8List>[];
  d.vertexResources.blocks.forEach(_roleOne);
  d.pixelResources.blocks.forEach(_roleOne);
  _roles = const [];
  return out;
}

List<Uint8List> _roles = const [];

void _roleOne(String _, Uint8List block) {
  if (block.isEmpty) _roles.add(block);
}

final _localKeeps = <String, _LocalKeep>{};

/// [l]'s keep with what [l] and [cell] give, made again when either (or
/// the shader index) changed.
_LocalKeep _keepOf(BuildFrame f, EnvLight l, AtlasCell cell) {
  final k = _localKeeps[l.name] ??= _LocalKeep(l.name);
  final x = (cell.offsetX * _atlasSide).round();
  final y = (cell.offsetY * _atlasSide).round();
  final side = cell.side(_atlasSide);
  final sameCell =
      identical(k.index, f.index) &&
      k.layer == cell.layer &&
      k.level == cell.level &&
      k.x == x &&
      k.y == y &&
      k.side == side &&
      _same(k.scale, cell.scale) &&
      _same(k.offsetX, cell.offsetX) &&
      _same(k.offsetY, cell.offsetY);
  if (sameCell && identical(k.light, l) && k.lightVersion == l.version) {
    return k;
  }
  // A light made again from keys that changed, such as its intensity, or
  // moved to where it was, keeps its views and matrices.
  if (sameCell && k.light != null && _sameGeometry(k.geometry, l)) {
    k
      ..light = l
      ..lightVersion = l.version
      ..radius = _blurRadius(l, side);
    return k;
  }
  _geometryOf(l, k.geometry);
  k
    ..light = l
    ..lightVersion = l.version
    ..index = f.index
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
  k.radius = _blurRadius(l, side);
  return k;
}

/// The blur's radius from the light's softness over its lit area.
/// [formats/s2/lighting.md]
double _blurRadius(EnvLight l, int side) {
  final radius = shadowFilterRadius(
    l.shadowSoftness,
    localShadowArea(
      spot: l.type == LightType.spot,
      radius: l.radius,
      outerAngle: l.outerAngle,
    ),
    side.toDouble(),
  );
  return radius > 4.5 ? 4.5 : radius;
}

/// The count of a light's values that its shadow views and matrices read.
/// They are its type, position, axes, outer angle, radius and near clip.
const _geometryLength = 16;

void _geometryOf(EnvLight l, Float64List out) {
  out[0] = l.type.toDouble();
  for (var i = 0; i < 3; i++) {
    out[1 + i] = l.position[i];
    out[4 + i] = l.axisX[i];
    out[7 + i] = l.axisY[i];
    out[10 + i] = l.axisZ[i];
  }
  out[13] = l.outerAngle;
  out[14] = l.radius;
  out[15] = l.shadowNearClip;
}

/// Returns true when [l]'s values are the ones in [had], bit for bit.
bool _sameGeometry(Float64List had, EnvLight l) {
  if (had[0] != l.type) return false;
  for (var i = 0; i < 3; i++) {
    if (!_same(had[1 + i], l.position[i]) ||
        !_same(had[4 + i], l.axisX[i]) ||
        !_same(had[7 + i], l.axisY[i]) ||
        !_same(had[10 + i], l.axisZ[i])) {
      return false;
    }
  }
  return _same(had[13], l.outerAngle) &&
      _same(had[14], l.radius) &&
      _same(had[15], l.shadowNearClip);
}

/// The same double, bit for bit.
bool _same(double a, double b) => a == b && a.isNegative == b.isNegative;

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
  final corners = k.corners..begin(casters.length);
  final castersHeld = localCastersHeld(f, l);
  final entityAt = localCasterEntities(f, l);
  final moved = localCastersMoved(f, l), frame = localCastersFrame(f);
  for (var i = 0; i < views.length; i++) {
    final v = views[i];
    if (k.slots.length == i) {
      final slot = '${k.pass} $i';
      final role = FrameRole('BufferCamera $slot');
      // alloc: a light's view's first frame
      k.slots.add(KeepSlot(slot));
      k.roles.add(role);
      k.blocks.add({'BufferCamera': role.block});
      k.viewports.add(const []);
    }
    // The view's camera is bound by role. Its casters' draws then stay the
    // same objects while its bytes change. Its block is made once per light
    // and cell and copied into the role's ring only when it changed.
    if (k.camerasMade != k.made) {
      k.cameras.clear();
      k.camerasMade = k.made;
    }
    if (k.cameras.length == i) {
      // alloc: once per light's view and cell
      final camera = ConstantBlock(members);
      bufferCameraInto(camera, v.camera(side, side));
      k.cameras.add(camera);
    }
    c.roleFrom(k.roles[i], k.cameras[i]);
    var viewport = k.viewports[i];
    final vp = v.viewport;
    if (viewport.length != vp.length + 2 || !_sameStart(viewport, vp)) {
      viewport = k.viewports[i] = List.unmodifiable([...vp, 0.0, 1.0]);
    }
    final blocks = k.blocks[i], slot = k.slots[i];
    // alloc: a light's first frame with this view
    if (k.faces.length == i) k.faces.add(ShadowFaceMemo());
    final memo = k.faces[i];
    // The face's draws of the frame before while its light's casters hold
    // and none that moved was or is in the face.
    final again =
        castersHeld &&
            !shadowFaceTouched(casters, entityAt, moved, v, memo, corners)
        ? shadowFaceAgain(
            f,
            memo,
            v,
            casters,
            blocks,
            viewport,
            localShadowClipPlanes,
            frame,
            pass.draws,
          )
        : null;
    if (again != null) {
      if (again) skinned = true;
      continue;
    }
    memo
      ..begin(v)
      ..holdFrom(casters, blocks, viewport, frame);
    for (var n = 0; n < casters.length; n++) {
      final d = casters[n];
      if (!meshDrawInShadowFaceAt(d, v, memo, entityAt[n], n, corners)) {
        continue;
      }
      // A skinned caster's vertices are the frame's, whatever its draw.
      if (d.skinned) skinned = true;
      final draw = meshDrawPlan(
        f,
        d,
        passType: 2,
        passBits: localShadowClipPlanes,
        blocks: blocks,
        textures: _noStartInstances,
        viewport: viewport,
        keep: slot,
      );
      memo.hold(d, draw, slot);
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
  final res = _resolution(side);
  final h = blur == 0
      ? EvsmKernels.moments(input2x: true, array: true)
      : EvsmKernels.rows(blur, input2x: true, resolution: res);
  final v = blur == 0
      ? null
      : EvsmKernels.columns(blur, array: true, resolution: res);
  // The stamp: last frame's while the light, its cell, the map's draws,
  // what they bind and the blurs' blocks are last frame's, in these slots.
  final slots = c.slots;
  final seen = k.seen..begin();
  final draws = pass.draws;
  // A draw at the place of last frame's same draw binds the same role
  // blocks: their list is kept by place (perf: both block maps walked per
  // draw a frame).
  final roleBytes = c.frameBlocks;
  final drawAt = k.drawAt, rolesAt = k.rolesAt;
  if (drawAt.length > draws.length) {
    drawAt.length = draws.length;
    rolesAt.length = draws.length;
  }
  for (var i = 0; i < draws.length; i++) {
    final d = draws[i];
    seen.add(d);
    List<Uint8List> roles;
    if (i < drawAt.length) {
      if (identical(drawAt[i], d)) {
        roles = rolesAt[i];
      } else {
        drawAt[i] = d;
        roles = rolesAt[i] = _rolesOf(d);
      }
    } else {
      drawAt.add(d);
      rolesAt.add(roles = _rolesOf(d));
    }
    for (var j = 0; j < roles.length; j++) {
      seen.add(roleBytes[roles[j]]);
    }
  }
  seen
    ..add(shadow)
    ..add(simple)
    ..add(h)
    ..add(v);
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
    d.dispatchEffect(
      k.blurH,
      h,
      unblurredGroups(side),
      uses: EvsmKernels.momentBlocks,
      blocks: k.hBlocks
        ..['BufferCamera'] = cellCamera
        ..['BufferSimple'] = simple,
      textures: k.hTextures
        ..['Sampler_sPostOutput0'] = PostDraws.tex(map)
        ..['Sampler_sPostInput1'] = PostDraws.tex(map),
      storage: k.hStorage
        ..['u0'] = PostDraws.image(TargetNames.shadowAtlas, layer),
    );
    return stamp;
  }
  d
    ..dispatchEffect(
      k.blurH,
      h,
      [1, side, 1],
      uses: EvsmKernels.rowBlocks(false),
      blocks: k.hBlocks
        ..['BufferCamera'] = camera
        ..['BufferSimple'] = simple
        ..['BufferShadow'] = shadow,
      textures: k.hTextures
        ..['Sampler_sPostOutput0'] = PostDraws.tex(map)
        ..['Sampler_sPostInput1'] = PostDraws.tex(map),
      storage: k.hStorage..['u0'] = PostDraws.image(temp),
    )
    ..dispatchEffect(
      k.blurV,
      v!,
      [side, 1, 1],
      uses: EvsmKernels.columnBlocks(false),
      blocks: k.vBlocks
        ..['BufferCamera'] = cellCamera
        ..['BufferShadow'] = shadow,
      textures: k.vTextures..['Sampler_sPostOutput0'] = PostDraws.tex(temp),
      storage: k.vStorage
        ..['u0'] = PostDraws.image(TargetNames.shadowAtlas, layer),
    );
  return stamp;
}

/// Whether [a] starts with [b]'s values.
bool _sameStart(List<double> a, List<double> b) {
  for (var i = 0; i < b.length; i++) {
    if (!_same(a[i], b[i])) return false;
  }
  return true;
}
