part of 'mesh_draws.dart';

// The frame's own blocks a kept draw binds by role.
const _cameraRole = 1, _sceneRole = 2, _lightRole = 4, _cinRole = 8;
const _objectRole = 16, _materialBaseRole = 32, _materialMainRole = 64;

/// Not a role: the draw binds a material block (by role or by bytes), so
/// its kept form holds only with the same material buffers.
const _bindsMaterial = 128;

/// A probe-lit agent's own BufferLightAmbient, by role.
const _probeRole = 256;

/// The standard block of an effect's draw ([drawStandard]), by role.
const _standardRole = 512;

/// The rows of a library form's entry ([drawLibraryBlock]), by role.
const _libraryRole = 1024;

/// Not a role: the light blocks are those of [_openLamps].
const _openRole = 2048;

/// The light blocks of group [group], variant [variant] by role
/// (drawLightBlocks' blocks, named `<block> <group> <variant>`), for the
/// kept draws.
Map<String, Uint8List> drawLightRoles(BuildFrame f, int group, int variant) {
  final caches = _cachesOf(f);
  final key = group * 8 + variant;
  final kept = caches.lightRoles[key] ??= _LightRoles();
  if (caches.lightRolesGiven.add(key)) {
    // This frame's bytes to the view's roles, the map of role blocks kept
    // (perf: a map and a name per block a frame).
    final blocks = drawLightBlocks(f, group, variant);
    for (var i = 0; i < _lightBlockNames.length; i++) {
      final name = _lightBlockNames[i];
      final bytes = blocks[name];
      if (bytes == null) continue;
      final role = kept.roles[name] ??= f.viewRole('$name $group $variant');
      kept.blocks[name] = f.context.role(role, bytes);
    }
  }
  return kept.blocks;
}

/// The blocks [drawLightBlocks] gives, in its order.
const _lightBlockNames = [
  'BufferLightEnv',
  'BufferLightAmbient',
  'BufferLightEnvData_High',
];

/// BufferLightCin of [d]'s agent under its rig: one block for the rig's
/// members that share its shadow rows (the block reads nothing else of the
/// agent), made once a frame.
Uint8List _cinBlock(BuildFrame f, MeshDraw d) {
  final caches = _cachesOf(f);
  return caches.cin[d.agent.name] ??= _newCinBlock(f, caches, d);
}

// The miss path in a function of its own: an inline closure capturing
// locals gives the caller a context on every call, hits included (perf).
Uint8List _newCinBlock(BuildFrame f, _FrameCaches caches, MeshDraw d) {
  final rig = d.cinRig!;
  final rows = f.cinWorldToShadow[d.agent.name] ?? const <double>[];
  final members = f.index.members[7]!;
  return caches.cinRowsOf(rig)[rows] ??= lightCinWithRows(
    members,
    caches.cinBases[rig] ??= _cinBase(f, members, rig),
    rows,
  );
}

/// [rig]'s BufferLightCin without its shadow rows (lightCinBase), kept
/// from frame to frame while the rig's and its lights' keys (its stamp)
/// and its lights' rotations hold: its keys and lights are read per key
/// name, and most rigs and lights stand still.
Uint8List _cinBase(
  BuildFrame f,
  Map<String, BufferMember> members,
  CinRig rig,
) {
  final stamp = rig.stamp;
  if (stamp == null) return lightCinBase(members, rig);
  final kept = f.memory.passMemo['cin bases'] ??=
      HashMap<Object?, _CinBase>.identity();
  kept as Map<Object?, _CinBase>;
  final had = kept[stamp.first];
  if (had != null &&
      _sameStamp(had.stamp, stamp) &&
      _sameRotation(had.rotations[0], rig.key?.rotation) &&
      _sameRotation(had.rotations[1], rig.rim?.rotation) &&
      _sameRotation(had.rotations[2], rig.fill?.rotation)) {
    return had.bytes;
  }
  return _newCinBase(kept, members, rig, stamp);
}

// alloc-cold: a rig or one of its lights changed.
Uint8List _newCinBase(
  Map<Object?, _CinBase> kept,
  Map<String, BufferMember> members,
  CinRig rig,
  List<Object?> stamp,
) {
  final bytes = lightCinBase(members, rig);
  kept[stamp.first] = (
    stamp: stamp,
    rotations: [
      for (final l in [rig.key, rig.rim, rig.fill])
        if (l?.rotation case final r?) [...r] else null,
    ],
    bytes: bytes,
  );
  return bytes;
}

typedef _CinBase = ({
  List<Object?> stamp,
  List<List<double>?> rotations,
  Uint8List bytes,
});

bool _sameStamp(List<Object?> a, List<Object?> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (!identical(a[i], b[i]) && a[i] != b[i]) return false;
  }
  return true;
}

bool _sameRotation(List<double>? x, List<double>? y) {
  if (x == null || y == null) return x == y;
  return _sameDoubles(x, y);
}

/// [_cinBlock] by role (`BufferLightCin <agent>`), for the kept draws.
Uint8List _cinRoleOf(BuildFrame f, MeshDraw d) {
  final c = _cachesOf(f), k = d._agent;
  if (k._cinRoleGen == c.gen) return k._cinRole!;
  k._cinRoleGen = c.gen;
  return k._cinRole = c.cinRoles[d.agent.name] ??= f.context.role(
    k._cinFrameRole ??= _cinRoles[d.agent.name] ??= FrameRole(
      'BufferLightCin ${d.agent.name}',
    ),
    _cinBlock(f, d),
  );
}

final _cinRoles = <String, FrameRole>{};

/// BufferObject of [d]'s agent by role (`BufferObject <agent>`), for the
/// kept draws of an agent that moves: its draws stay the same objects while
/// their block changes each frame.
Uint8List _objectRoleOf(BuildFrame f, MeshDraw d) {
  final c = _cachesOf(f), k = d._agent;
  if (k._objectRoleGen == c.gen) return k._objectRole!;
  k._objectRoleGen = c.gen;
  return k._objectRole = c.objectRoles[d.agent.name] ??= f.context.role(
    k._objectFrameRole ??= _objectRoles[d.agent.name] ??= FrameRole(
      'BufferObject ${d.agent.name}',
    ),
    drawObjectBlock(f, d),
  );
}

final _objectRoles = <String, FrameRole>{};

/// [d]'s material's BufferMaterialBase or BufferMaterialMain by role
/// (`BufferMaterial… <agent> <material>`), for the kept draws of a
/// material whose values animate: its draws stay the same objects while
/// its blocks change ([_AgentKeys.animatedMaterials]).
Uint8List _materialRoleOf(BuildFrame f, MeshDraw d, {required bool main}) {
  final roles = (_materialRoles[d.material] ??= {})[d.agent.name] ??= (
    FrameRole('BufferMaterialBase ${d.agent.name} ${d.label}'),
    FrameRole('BufferMaterialMain ${d.agent.name} ${d.label}'),
  );
  final m = drawMaterial(f, d);
  return main
      ? f.context.role(roles.$2, m.mainBytes)
      : f.context.role(roles.$1, m.baseBytes);
}

final _materialRoles = Expando<Map<String, (FrameRole, FrameRole)>>(
  'material roles',
);

/// Whether [d]'s agent's BufferObject was made anew this frame over one it
/// had (it moved, or its object inputs changed).
bool _objectMoved(BuildFrame f, MeshDraw d) {
  drawObjectBlock(f, d);
  return _cachesOf(f).moved.contains(d.agent.name);
}

/// What meshDrawPlan makes a draw from besides the blocks it keeps by
/// role and its BufferObject: the program, the agent's key-derived values
/// (which hold its instance, mesh batch and material blocks, blend mode and
/// light group), its material textures as the agent's texture swaps leave
/// them, the pass's overrides, the engine's textures, the rig's shadow and
/// the lightmap.
final class _DrawInputs {
  _DrawInputs(
    BuildFrame f,
    MeshDraw d,
    this.choice,
    this.requests,
    this.passType,
    this.blocks,
    this.textures,
    this.state,
    this.stencil,
    this.stencilRef,
    this.viewport,
    this.instances,
    this.indirect,
    this.streams,
    this.engine,
    this.cin,
    this.material,
  ) : agent = d._agent,
      materialBuffers = drawMaterial(f, d),
      lightmapTexture = d.lightmapTexture,
      enlighten = _enlighten(f, d),
      probe = _probeSH(f, d) != null,
      rig = d.cinRig != null,
      width = f.targetWidth,
      height = f.targetHeight;
  final ProgramChoice choice;

  /// The static and dynamic requests and blend mode [choice] answers.
  final (int, int, int) requests;
  final int passType, stencilRef, instances, width, height;
  final Map<String, Uint8List> blocks;

  /// [textures] are the pass's overrides; [material] the material's inputs
  /// as the agent's texture swaps leave them (the agent's own map, the
  /// same object, while it has none).
  final Map<String, (TextureRef, SamplerState?)> textures, engine;
  final Map<String, (TextureRef, SamplerState?)> material;
  final DrawState? state;
  final Stencil? stencil;
  final List<double>? viewport;
  final BufferRef? indirect;
  final Map<int, (BufferRef, int, String)> streams;

  /// Whether a pass asks with the same arguments as this draw was made
  /// with (the agent's own inputs apart: [_AgentFrame]).
  bool sameArgs(
    int passType,
    Map<String, Uint8List> blocks,
    Map<String, (TextureRef, SamplerState?)> textures,
    DrawState? state,
    Stencil? stencil,
    int stencilRef,
    List<double>? viewport,
    int instances,
    BufferRef? indirect,
    Map<int, (BufferRef, int, String)> streams,
  ) =>
      this.passType == passType &&
      identical(this.state, state) &&
      identical(this.stencil, stencil) &&
      identical(this.streams, streams) &&
      this.stencilRef == stencilRef &&
      this.instances == instances &&
      _sameBufferRef(this.indirect, indirect) &&
      _sameDoubles(this.viewport, viewport) &&
      _sameBlocks(this.blocks, blocks) &&
      _sameTextures(this.textures, textures);
  final TextureRef? cin;
  final _AgentKeys agent;

  /// The material's buffers the draw was made with: the keys refresh their
  /// values in place ([_refresh]), so the same keys object no longer means
  /// the same material blocks.
  final MaterialBuffers materialBuffers;
  final String? lightmapTexture;
  final TargetTexture? enlighten;

  /// Whether the draw bound a probe-lit agent's own ambient.
  final bool probe;
  final bool rig;

  /// Whether [d] asks [choice]'s program: the same pass and requests under
  /// the same keys (so the same batch, material and chain).
  bool asks(
    MeshDraw d,
    int passType,
    int staticRequest,
    int dynamicRequest,
    int blendMode,
  ) =>
      identical(agent, d._agent) &&
      this.passType == passType &&
      requests.$1 == staticRequest &&
      requests.$2 == dynamicRequest &&
      requests.$3 == blendMode;

  /// Whether a draw made for [d] in [f] from these values would be the one
  /// made from these inputs: the same objects (the frame's shared ones are
  /// kept from frame to frame), the same values, the overrides' entries the
  /// same; checked without making a new set (a kept draw's check, every
  /// frame).
  bool matches(
    BuildFrame f,
    MeshDraw d,
    ProgramChoice choice,
    int passType,
    Map<String, Uint8List> blocks,
    Map<String, (TextureRef, SamplerState?)> textures,
    DrawState? state,
    Stencil? stencil,
    int stencilRef,
    List<double>? viewport,
    int instances,
    BufferRef? indirect,
    Map<int, (BufferRef, int, String)> streams,
    Map<String, (TextureRef, SamplerState?)> engine,
    TextureRef? cin,
    Map<String, (TextureRef, SamplerState?)> material, {
    bool materialByRole = false,
  }) =>
      identical(this.choice, choice) &&
      identical(agent, d._agent) &&
      (materialByRole || identical(materialBuffers, drawMaterial(f, d))) &&
      identical(this.engine, engine) &&
      identical(this.cin, cin) &&
      identical(this.state, state) &&
      identical(this.stencil, stencil) &&
      identical(this.streams, streams) &&
      this.passType == passType &&
      this.stencilRef == stencilRef &&
      this.instances == instances &&
      width == f.targetWidth &&
      height == f.targetHeight &&
      rig == (d.cinRig != null) &&
      lightmapTexture == d.lightmapTexture &&
      identical(enlighten, _enlighten(f, d)) &&
      probe == (_probeSH(f, d) != null) &&
      _sameBufferRef(this.indirect, indirect) &&
      _sameDoubles(this.viewport, viewport) &&
      _sameBlocks(this.blocks, blocks) &&
      _sameTextures(this.textures, textures) &&
      _sameTextures(this.material, material);
}

/// What a frame gives an agent's draws besides its keys: its world and
/// last world (which, with its keys, make its BufferObject), its light
/// group's bits under its rig, whether it has a rig (the rig's lighting is
/// in the bits and its block bound by role; the frame makes its rig objects
/// anew), its cinematic shadow,
/// the engine textures, HBAO and the view's size. The same object from
/// frame to frame while all of them hold (_agentFrame), so a kept draw
/// whose agent's frame is the same object needs none of its inputs read
/// again (the own-renderer design, R0c).
final class _AgentFrame {
  _AgentFrame(
    this.keys,
    this.refreshes,
    this.world,
    this.lastWorld,
    this.lightBits,
    this.rig,
    this.cin,
    this.firstRig,
    this.engine,
    this.hbao,
    this.width,
    this.height,
    this.enlighten,
    this.probe,
  );

  /// The agent's keys and their count of refreshes that it was made under.
  final Object keys;
  final int refreshes;
  final Float32List world;
  final Float32List? lastWorld;
  final int lightBits;
  final bool rig;
  final TextureRef? cin;

  /// The frame's first rig's map, which a draw outside a drawn rig may bind
  /// in its rig's place (meshDrawPlan's rig shadow).
  final TextureRef? firstRig;
  final Map<String, (TextureRef, SamplerState?)> engine;
  final bool hbao;
  final int width, height;

  /// The agent's Enlighten map ([_enlighten] before its mesh's UV check).
  final TargetTexture? enlighten;

  /// Whether the source gives the probe-lit agent probe SH this frame.
  final bool probe;
}

/// [d]'s agent's [_AgentFrame] in frame [f], read once a frame per agent;
/// last frame's object again while everything in it holds.
_AgentFrame _agentFrame(BuildFrame f, MeshDraw d) {
  final k = d._agent;
  if (identical(k._frameOf, f)) return k._frameState!;
  final world = d.agent.world;
  final last = f.memory.lastWorld(d.agent);
  final bits = drawLightBits(f, d.group, rig: d.cinRig);
  final cin = f.cinShadows[d.agent.name];
  final firstRig = f.cinShadow;
  final engine = meshEngineTextures(f);
  final hbao = hbaoOn(f);
  final w = f.context.width, h = f.context.height;
  final enl = switch (k.enlighten) {
    (final system?, false) => enlightenMap(f, system),
    _ => null,
  };
  final probe = _probeSH(f, d) != null;
  final prev = k._frameState;
  final now =
      prev != null &&
          _sameBits(prev.world, world) &&
          (last == null
              ? prev.lastWorld == null
              : _sameBits(prev.lastWorld, last)) &&
          prev.lightBits == bits &&
          prev.rig == (d.cinRig != null) &&
          identical(prev.cin, cin) &&
          identical(prev.firstRig, firstRig) &&
          identical(prev.engine, engine) &&
          prev.hbao == hbao &&
          prev.width == w &&
          prev.height == h &&
          identical(prev.enlighten, enl) &&
          prev.probe == probe
      ? prev
      : _AgentFrame(
          k,
          k._refreshes,
          Float32List.fromList(world),
          last == null ? null : Float32List.fromList(last),
          bits,
          d.cinRig != null,
          cin,
          firstRig,
          engine,
          hbao,
          w,
          h,
          enl,
          probe,
        );
  k
    .._frameOf = f
    .._frameState = now;
  return now;
}

/// Whether two frames of an agent hold the same values but for its world and
/// last world, under the same keys and refreshes.
bool _samePlaceFree(_AgentFrame a, _AgentFrame b) =>
    identical(a.keys, b.keys) &&
    a.refreshes == b.refreshes &&
    a.lightBits == b.lightBits &&
    a.rig == b.rig &&
    identical(a.cin, b.cin) &&
    identical(a.firstRig, b.firstRig) &&
    identical(a.engine, b.engine) &&
    a.hbao == b.hbao &&
    a.width == b.width &&
    a.height == b.height &&
    identical(a.enlighten, b.enlighten) &&
    a.probe == b.probe;

/// Whether [had], the agent frame that a kept draw was made or checked
/// under, holds for [d] in [f]. A draw that binds its agent's BufferObject
/// by role or binds none ([placeFree]) holds while only the agent's world
/// and last world change.
bool _frameHolds(_AgentFrame? had, bool placeFree, BuildFrame f, MeshDraw d) {
  if (had == null) return false;
  final now = _agentFrame(f, d);
  return identical(had, now) || placeFree && _samePlaceFree(had, now);
}

/// A draw kept in a pass slot with what it was made from: its inputs, its
/// BufferObject (null: its shaders bind none), the roles it binds and
/// whether it registered its mesh's skinning.
final class _Kept {
  _Kept(
    this.plan,
    this.inputs,
    this.objectVersion,
    this.roles,
    this.skinned,
    this.skinBase,
    this.warnings,
  );
  final DrawPlan plan;

  /// The warnings its making added, reported again with it.
  final List<String> warnings;
  final _DrawInputs inputs;

  /// Its BufferObject's version ([drawObjectVersion]); −1: it binds none.
  final int objectVersion;
  final int roles;
  final bool skinned;

  /// The place in the skinning output its streams read ([skinnedBase]).
  final int skinBase;

  /// Whether its streams read the place this frame skins its mesh at: an
  /// agent that stays when one with a place left (a scene's close) has its
  /// meshes placed anew, and a draw kept from before read what the batch
  /// writes there no more (another mesh's vertices, or none past the
  /// output's end: Ep205 #34, Petra's mouth meshes not drawn).
  bool skinHolds(BuildFrame f, MeshDraw d) =>
      !skinned || skinnedBase(f, d) == skinBase;

  /// The agent's frame, texture swaps (and their version) and the pass
  /// bits the draw was last made or checked under ([_agentFrame]).
  _AgentFrame? agentFrame;
  TextureSwaps? swaps;
  int swapsVersion = -1;
  int passBits = 0;

  /// Records [f]'s frame of [d]'s agent, its swaps and [bits] (perf: an
  /// agent with texture swaps, a character's, took the full check for every
  /// draw each frame).
  void checked(BuildFrame f, MeshDraw d, int bits) {
    final s = d.agent.textures;
    agentFrame = _agentFrame(f, d);
    swaps = s;
    swapsVersion = s?.version ?? -1;
    passBits = bits;
  }

  /// Whether [s] swaps as the swaps this draw was made under.
  bool sameSwaps(TextureSwaps? s) =>
      identical(s, swaps) && (s == null || s.version == swapsVersion);

  /// [plan] in frame [f], which takes what the draw's making would have
  /// added to it: the roles' bytes and the mesh's skinning.
  DrawPlan again(BuildFrame f, MeshDraw d) {
    if (skinned) registerSkinning(f, d);
    if (roles & _cameraRole != 0) f.cameraRole();
    if (roles & _sceneRole != 0) f.sceneRole();
    if (roles & _lightRole != 0) {
      final open = roles & _openRole != 0 ? _openLamps : 0;
      drawLightRoles(f, d.group!, (d.lightmap != null ? 1 : 2) | open);
    }
    if (roles & _cinRole != 0) _cinRoleOf(f, d);
    if (roles & _probeRole != 0) _probeRoleOf(f, d, _probeSH(f, d)!);
    if (roles & _objectRole != 0) _objectRoleOf(f, d);
    if (roles & _materialBaseRole != 0) _materialRoleOf(f, d, main: false);
    if (roles & _materialMainRole != 0) _materialRoleOf(f, d, main: true);
    if (roles & _standardRole != 0) _standardRoleOf(f, d);
    if (roles & _libraryRole != 0) _libraryRoleOf(f, d);
    if (warnings.isNotEmpty) f.context.warnings.addAll(warnings);
    return plan;
  }
}

bool _sameBufferRef(BufferRef? a, BufferRef? b) =>
    identical(a, b) ||
    (a != null &&
        b != null &&
        a.buffer == b.buffer &&
        a.offset == b.offset &&
        a.size == b.size &&
        a.format == b.format);

bool _sameDoubles(List<double>? a, List<double>? b) {
  if (identical(a, b)) return true;
  if (a == null || b == null || a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    // The plan carries the doubles: a sign of zero shows in its viewport.
    if (a[i] != b[i] || a[i].isNegative != b[i].isNegative) return false;
  }
  return true;
}

// By forEach through a top-level function (perf: an iterator and an entry
// per block otherwise).
bool _sameBlocks(Map<String, Uint8List> a, Map<String, Uint8List> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  _blocksWith = b;
  _blocksOk = true;
  a.forEach(_blockOne);
  _blocksWith = null;
  return _blocksOk;
}

Map<String, Uint8List>? _blocksWith;
var _blocksOk = true;

void _blockOne(String key, Uint8List value) {
  if (_blocksOk && !identical(_blocksWith![key], value)) _blocksOk = false;
}

bool _sameTextures(
  Map<String, (TextureRef, SamplerState?)> a,
  Map<String, (TextureRef, SamplerState?)> b,
) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (final MapEntry(:key, :value) in a.entries) {
    final o = b[key];
    if (o == null || !identical(o.$1, value.$1) || !identical(o.$2, value.$2)) {
      return false;
    }
  }
  return true;
}

/// The inputs that every agent's frame reads ([_agentFrame]) as a view's
/// last frame had them.
final class _FrameWide {
  int gen = -1;
  bool holds = false, noLights = false, hbao = false;
  Object? memory, cinShadow, engine;
  int width = -1, height = -1;
  // alloc: once per source
  final keyOf = Int32List(keyLightGroups);
  // alloc: once per source
  final cinShadows = KeptMap<String, TextureRef>();
  // alloc: once per source
  final systems = KeptList<String>();
}

final _frameWide = Expando<_FrameWide>('frame-wide inputs');

/// Returns true when the inputs that every agent's frame reads hold from
/// the view's last frame. They are the key lights of the light groups, the
/// rigs' shadow maps, the engine textures, HBAO, the view's size and the
/// Enlighten systems. The first ask of a frame compares them, at the first
/// pass that keeps its agents' rows ([passRows]).
bool frameWideHolds(BuildFrame f) {
  // alloc: once per source
  final w = _frameWide[f.source] ??= _FrameWide();
  final c = _cachesOf(f);
  if (w.gen == c.gen) return w.holds;
  w.gen = c.gen;
  var holds = identical(w.memory, f.memory);
  w.memory = f.memory;
  final lights = f.lights;
  final none = lights.records.isEmpty && lights.keyLights.isEmpty;
  if (none != w.noLights) holds = false;
  w.noLights = none;
  final keyOf = lights.keyOf[0];
  for (var g = 0; g < keyLightGroups; g++) {
    if (keyOf[g] != w.keyOf[g]) holds = false;
    w.keyOf[g] = keyOf[g];
  }
  if (!identical(f.cinShadow, w.cinShadow)) holds = false;
  w.cinShadow = f.cinShadow;
  final cin = f.cinShadows;
  _cinWith = w.cinShadows;
  _cinSame = cin.length == w.cinShadows.length;
  cin.forEach(_cinOne);
  _cinWith = null;
  // A rig member that left makes the map shorter with every entry the same.
  // The kept map then takes the frame's, or the frames after would differ
  // by its length alone.
  if (!_cinSame) {
    holds = false;
    _cinWith = w.cinShadows..clear();
    cin.forEach(_cinCopy);
    _cinWith = null;
  }
  final engine = meshEngineTextures(f);
  if (!identical(engine, w.engine)) holds = false;
  w.engine = engine;
  final hbao = hbaoOn(f);
  if (hbao != w.hbao) holds = false;
  w.hbao = hbao;
  if (f.context.width != w.width || f.context.height != w.height) {
    holds = false;
  }
  w
    ..width = f.context.width
    ..height = f.context.height;
  final s = f.source;
  final maps = s is EnlightenSource
      ? (s as EnlightenSource).enlightenMaps
      : const <EnlightenMap>[];
  var same = maps.length == w.systems.length;
  for (var i = 0; same && i < maps.length; i++) {
    same = maps[i].system == w.systems[i];
  }
  if (!same) {
    holds = false;
    w.systems.clear();
    for (var i = 0; i < maps.length; i++) {
      w.systems.add(maps[i].system);
    }
  }
  return w.holds = holds;
}

KeptMap<String, TextureRef>? _cinWith;
var _cinSame = true;

void _cinOne(String name, TextureRef t) {
  if (_cinSame && !identical(_cinWith![name], t)) _cinSame = false;
}

void _cinCopy(String name, TextureRef t) => _cinWith![name] = t;
