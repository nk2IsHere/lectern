part of 'mesh_draws.dart';

// The frame's own blocks a kept draw binds by role.
const _cameraRole = 1, _sceneRole = 2, _lightRole = 4, _cinRole = 8;
const _objectRole = 16;

/// The light blocks of group [group], variant [variant] by role
/// (s2DrawLightBlocks' blocks, named `<block> <group> <variant>`), for the
/// kept draws.
Map<String, Uint8List> s2DrawLightRoles(S2Frame f, int group, int variant) =>
    (_cachesOf(f).lightRoles[group] ??= {})[variant] ??= {
      for (final MapEntry(:key, :value) in s2DrawLightBlocks(
        f,
        group,
        variant,
      ).entries)
        key: f.context.role(S2FrameRole('$key $group $variant'), value),
    };

/// BufferLightCin of [d]'s agent under its rig: one block for the rig's
/// members that share its shadow rows (the block reads nothing else of the
/// agent), made once a frame.
Uint8List _cinBlock(S2Frame f, S2MeshDraw d) {
  final caches = _cachesOf(f);
  return caches.cin[d.agent.name] ??= () {
    final rig = d.cinRig!;
    final rows = f.cinWorldToShadow[d.agent.name] ?? const <double>[];
    final members = f.index.members[7]!;
    return caches.cinByRig[(rig, rows)] ??= s2LightCinWithRows(
      members,
      caches.cinBases[rig] ??= _cinBase(f, members, rig),
      rows,
    );
  }();
}

/// [rig]'s BufferLightCin without its shadow rows (s2LightCinBase), kept
/// from frame to frame while the rig's and its lights' keys (its stamp)
/// and its lights' rotations hold: its keys and lights are read per key
/// name, and most rigs and lights stand still.
Uint8List _cinBase(S2Frame f, Map<String, S2Member> members, S2CinRig rig) {
  final stamp = rig.stamp;
  if (stamp == null) return s2LightCinBase(members, rig);
  final kept = f.memory.passMemo['cin bases'] ??=
      HashMap<Object?, _CinBase>.identity();
  kept as Map<Object?, _CinBase>;
  final rotations = [
    for (final l in [rig.key, rig.rim, rig.fill]) l?.rotation,
  ];
  final had = kept[stamp.first];
  if (had != null &&
      _sameStamp(had.stamp, stamp) &&
      _sameRotations(had.rotations, rotations)) {
    return had.bytes;
  }
  final bytes = s2LightCinBase(members, rig);
  kept[stamp.first] = (
    stamp: stamp,
    rotations: [
      for (final r in rotations) r == null ? null : [...r],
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

bool _sameRotations(List<List<double>?> a, List<List<double>?> b) {
  for (var i = 0; i < a.length; i++) {
    final x = a[i], y = b[i];
    if (x == null || y == null) {
      if (x != y) return false;
      continue;
    }
    if (!_sameDoubles(x, y)) return false;
  }
  return true;
}

/// [_cinBlock] by role (`BufferLightCin <agent>`), for the kept draws.
Uint8List _cinRoleOf(S2Frame f, S2MeshDraw d) =>
    _cachesOf(f).cinRoles[d.agent.name] ??= f.context.role(
      _cinRoles[d.agent.name] ??= S2FrameRole('BufferLightCin ${d.agent.name}'),
      _cinBlock(f, d),
    );

final _cinRoles = <String, S2FrameRole>{};

/// BufferObject of [d]'s agent by role (`BufferObject <agent>`), for the
/// kept draws of an agent that moves: its draws stay the same objects while
/// their block changes each frame.
Uint8List _objectRoleOf(S2Frame f, S2MeshDraw d) =>
    _cachesOf(f).objectRoles[d.agent.name] ??= f.context.role(
      _objectRoles[d.agent.name] ??= S2FrameRole(
        'BufferObject ${d.agent.name}',
      ),
      s2DrawObjectBlock(f, d),
    );

final _objectRoles = <String, S2FrameRole>{};

/// Whether [d]'s agent's BufferObject was made anew this frame over one it
/// had (it moved, or its object inputs changed).
bool _objectMoved(S2Frame f, S2MeshDraw d) {
  s2DrawObjectBlock(f, d);
  return _cachesOf(f).moved.contains(d.agent.name);
}

/// What s2MeshDrawPlan makes a draw from besides the blocks it keeps by
/// role and its BufferObject: the program, the agent's key-derived values
/// (which hold its instance, mesh batch and material blocks, blend mode and
/// light group), its material textures as the agent's texture swaps leave
/// them, the pass's overrides, the engine's textures, the rig's shadow and
/// the lightmap.
final class _DrawInputs {
  _DrawInputs(
    S2Frame f,
    S2MeshDraw d,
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
      lightmapTexture = d.lightmapTexture,
      rig = d.cinRig != null,
      width = f.context.width,
      height = f.context.height;
  final S2ProgramChoice choice;

  /// The static and dynamic requests and blend mode [choice] answers.
  final (int, int, int) requests;
  final int passType, stencilRef, instances, width, height;
  final Map<String, Uint8List> blocks;

  /// [textures] are the pass's overrides; [material] the material's inputs
  /// as the agent's texture swaps leave them (the agent's own map, the
  /// same object, while it has none).
  final Map<String, (S2TextureRef, S2SamplerState?)> textures, engine;
  final Map<String, (S2TextureRef, S2SamplerState?)> material;
  final S2DrawState? state;
  final S2Stencil? stencil;
  final List<double>? viewport;
  final S2BufferRef? indirect;
  final Map<int, (S2BufferRef, int, String)> streams;

  /// Whether a pass asks with the same arguments as this draw was made
  /// with (the agent's own inputs apart: [_AgentFrame]).
  bool sameArgs(
    int passType,
    Map<String, Uint8List> blocks,
    Map<String, (S2TextureRef, S2SamplerState?)> textures,
    S2DrawState? state,
    S2Stencil? stencil,
    int stencilRef,
    List<double>? viewport,
    int instances,
    S2BufferRef? indirect,
    Map<int, (S2BufferRef, int, String)> streams,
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
  final S2TextureRef? cin;
  final _AgentKeys agent;
  final String? lightmapTexture;
  final bool rig;

  /// Whether [d] asks [choice]'s program: the same pass and requests under
  /// the same keys (so the same batch, material and chain).
  bool asks(
    S2MeshDraw d,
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
    S2Frame f,
    S2MeshDraw d,
    S2ProgramChoice choice,
    int passType,
    Map<String, Uint8List> blocks,
    Map<String, (S2TextureRef, S2SamplerState?)> textures,
    S2DrawState? state,
    S2Stencil? stencil,
    int stencilRef,
    List<double>? viewport,
    int instances,
    S2BufferRef? indirect,
    Map<int, (S2BufferRef, int, String)> streams,
    Map<String, (S2TextureRef, S2SamplerState?)> engine,
    S2TextureRef? cin,
    Map<String, (S2TextureRef, S2SamplerState?)> material,
  ) =>
      identical(this.choice, choice) &&
      identical(agent, d._agent) &&
      identical(this.engine, engine) &&
      identical(this.cin, cin) &&
      identical(this.state, state) &&
      identical(this.stencil, stencil) &&
      identical(this.streams, streams) &&
      this.passType == passType &&
      this.stencilRef == stencilRef &&
      this.instances == instances &&
      width == f.context.width &&
      height == f.context.height &&
      rig == (d.cinRig != null) &&
      lightmapTexture == d.lightmapTexture &&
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
    this.world,
    this.lastWorld,
    this.lightBits,
    this.rig,
    this.cin,
    this.engine,
    this.hbao,
    this.width,
    this.height,
  );
  final Float32List world;
  final Float32List? lastWorld;
  final int lightBits;
  final bool rig;
  final S2TextureRef? cin;
  final Map<String, (S2TextureRef, S2SamplerState?)> engine;
  final bool hbao;
  final int width, height;
}

/// [d]'s agent's [_AgentFrame] in frame [f], read once a frame per agent;
/// last frame's object again while everything in it holds.
_AgentFrame _agentFrame(S2Frame f, S2MeshDraw d) {
  final k = d._agent;
  if (identical(k._frameOf, f)) return k._frameState!;
  final world = d.agent.world;
  final last = f.memory.lastWorld(d.agent);
  final bits = s2DrawLightBits(f, d.group, rig: d.cinRig);
  final cin = f.cinShadows[d.agent.name];
  final engine = s2MeshEngineTextures(f);
  final hbao = s2HbaoOn(f);
  final w = f.context.width, h = f.context.height;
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
          identical(prev.engine, engine) &&
          prev.hbao == hbao &&
          prev.width == w &&
          prev.height == h
      ? prev
      : _AgentFrame(
          Float32List.fromList(world),
          last == null ? null : Float32List.fromList(last),
          bits,
          d.cinRig != null,
          cin,
          engine,
          hbao,
          w,
          h,
        );
  k
    .._frameOf = f
    .._frameState = now;
  return now;
}

/// A draw kept in a pass slot with what it was made from: its inputs, its
/// BufferObject (null: its shaders bind none), the roles it binds and
/// whether it registered its mesh's skinning.
final class _Kept {
  _Kept(this.plan, this.inputs, this.object, this.roles, this.skinned);
  final S2DrawPlan plan;
  final _DrawInputs inputs;
  final Uint8List? object;
  final int roles;
  final bool skinned;

  /// The agent's frame and the pass bits the draw was last made or
  /// checked under ([_agentFrame]; null for an agent with texture swaps,
  /// which are checked each frame).
  _AgentFrame? agentFrame;
  int passBits = 0;

  /// [plan] in frame [f], which takes what the draw's making would have
  /// added to it: the roles' bytes and the mesh's skinning.
  S2DrawPlan again(S2Frame f, S2MeshDraw d) {
    if (skinned) s2RegisterSkinning(f, d);
    if (roles & _cameraRole != 0) f.cameraRole();
    if (roles & _sceneRole != 0) f.sceneRole();
    if (roles & _lightRole != 0) {
      s2DrawLightRoles(f, d.group!, d.lightmap != null ? 1 : 2);
    }
    if (roles & _cinRole != 0) _cinRoleOf(f, d);
    if (roles & _objectRole != 0) _objectRoleOf(f, d);
    return plan;
  }
}

bool _sameBufferRef(S2BufferRef? a, S2BufferRef? b) =>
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

bool _sameBlocks(Map<String, Uint8List> a, Map<String, Uint8List> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (final MapEntry(:key, :value) in a.entries) {
    if (!identical(b[key], value)) return false;
  }
  return true;
}

bool _sameTextures(
  Map<String, (S2TextureRef, S2SamplerState?)> a,
  Map<String, (S2TextureRef, S2SamplerState?)> b,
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
