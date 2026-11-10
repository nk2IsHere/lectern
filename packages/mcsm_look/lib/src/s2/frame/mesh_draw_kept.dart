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
    return caches.cinByRig[(rig, rows)] ??= s2LightCinBuffer(
      f.index.members[7]!,
      rig,
      worldToShadow: rows,
    );
  }();
}

/// [_cinBlock] by role (`BufferLightCin <agent>`), for the kept draws.
Uint8List _cinRoleOf(S2Frame f, S2MeshDraw d) =>
    _cachesOf(f).cinRoles[d.agent.name] ??= f.context.role(
      S2FrameRole('BufferLightCin ${d.agent.name}'),
      _cinBlock(f, d),
    );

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

  /// Whether a draw made from [o] would be the one made from these: the
  /// same objects (the frame's shared ones are kept from frame to frame),
  /// the same values, the overrides' entries the same.
  bool same(_DrawInputs o) =>
      identical(choice, o.choice) &&
      identical(agent, o.agent) &&
      identical(engine, o.engine) &&
      identical(cin, o.cin) &&
      identical(state, o.state) &&
      identical(stencil, o.stencil) &&
      identical(streams, o.streams) &&
      passType == o.passType &&
      stencilRef == o.stencilRef &&
      instances == o.instances &&
      width == o.width &&
      height == o.height &&
      rig == o.rig &&
      lightmapTexture == o.lightmapTexture &&
      _sameBufferRef(indirect, o.indirect) &&
      _sameDoubles(viewport, o.viewport) &&
      _sameBlocks(blocks, o.blocks) &&
      _sameTextures(textures, o.textures) &&
      _sameTextures(material, o.material);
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

  /// Whether [now] makes this draw again: the same inputs and the agent's
  /// BufferObject the same object (kept while it holds still).
  bool holds(_DrawInputs now, S2Frame f, S2MeshDraw d) =>
      inputs.same(now) &&
      (object == null || identical(object, s2DrawObjectBlock(f, d)));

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
