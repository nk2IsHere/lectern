import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_math/ucrt.dart' as ucrt;

import '../buffer_members.dart';
import '../constant_block.dart';
import '../draw_buffers.dart';
import '../frame_plan.dart';
import '../light_cin_buffers.dart';
import '../light_env.dart';
import '../light_env_buffers.dart';
import '../material_s2.dart';
import '../mesh_streams.dart';
import '../program_choice.dart';
import '../shader_index.dart';
import 'frame_builder.dart';
import 'frame_source.dart';
import 'hbao_passes.dart';
import 'mesh_resources.dart';
import 'mesh_skinning.dart';
import 'slice_assets.dart';

part 'mesh_draw_blend.dart';
part 'mesh_draw_casts.dart';
part 'mesh_draw_keys.dart';
part 'mesh_draw_kept.dart';
part 'mesh_draw_plan.dart';
part 'mesh_draw_rigs.dart';
part 'mesh_draw_rows.dart';
part 'mesh_draw_views.dart';

/// The empty symbol, which names concatenate onto.
const _zero16 = '0000000000000000';

final _visible = s2SymbolConcat(_zero16, 'Material - Visible');

/// A material instance's key [k] (hex) as its draw reads it: the mesh
/// agent's value under the material's runtime name for it, else the
/// material's own chain (formats/s2/materials.md "Parameter values"). A
/// batch whose `Material - Visible` is false does not draw: the
/// notification's box shows one of its three icons so. [ORACLE2 ep201 new
/// game: the treasure room's tutorial notification]
Object? _materialKey(
  S2Material m,
  S2KeyValue chain,
  S2KeyValue agent,
  String k,
) {
  if (m.runtime[k] case final rt?) {
    if (agent(rt) case final v?) return v;
  }
  return chain(k);
}

/// One mesh batch an agent draws this frame, with what every pass's draw
/// of it reads: its material and property chain, lightmap, world bounding
/// sphere, blend mode and light group. Kept from frame to frame while the
/// agent's keys hold (the own-renderer design, R0c): each frame takes the
/// frame's agent, and its spheres again when the agent moved.
class S2MeshDraw {
  S2MeshDraw._(
    this.agent,
    this.stem,
    this.mesh,
    this.batchIndex,
    this.kindIndex,
    this.material,
    this.chain,
    this.lightmap,
    this.lightmapTexture,
    this.sphere,
    this.meshBox,
    this._batches,
  );

  /// The frame's agent (the frame source makes one per frame).
  S2SceneAgent agent;

  /// The mesh's stem (`meshes/<stem>.glb`).
  final String stem;
  final S2MeshStreams mesh;

  /// The batch's index in [S2MeshStreams.batches], and its place among the
  /// mesh's batches of its kind (default or shadow; BufferMeshBatch's
  /// sMeshBatchIndex).
  final int batchIndex, kindIndex;
  final S2Material material;

  /// The material's property chain (formats/s2/materials.md).
  final S2KeyValue chain;
  final S2LightmapEntry? lightmap;

  /// The lightmap page's atlas texture stem.
  final String? lightmapTexture;

  /// The batch's bounding sphere in world space.
  S2Sphere sphere;

  /// The mesh's bounding box in its own space (min, max).
  final List<double> meshBox;

  /// The agent's batches of this mesh and kind, which keep its draws.
  final _MeshBatches _batches;

  /// The matrix and batch sphere a camera's view test places the mesh by
  /// ([s2MeshDrawInCameraView]): a skinned agent's world through its root
  /// joint's skinning matrix, else the world and [sphere] (set by
  /// [_collect]).
  late Float32List viewWorld;
  late S2Sphere viewSphere;

  /// The box a camera's view test takes for the agent: the union of its
  /// meshes' boxes (S2SliceAssets.unionBox), else [meshBox].
  late List<double> viewBox;

  /// The agent's placement ([_AgentKeys._placed]) [sphere] and
  /// [viewSphere] were placed at.
  int _placedAt = -1;

  S2MeshBatch get batch => mesh.batches[batchIndex];
  S2MaterialSlot get slot => material.slots[0]!;

  /// `Material - Blend Mode` (0 opaque, 3 alpha test, …), or a legacy
  /// material's blend key on the agent (S2Material.legacyBlend).
  /// Kept with the agent's keys: it reads them and the material's chain.
  late final int blendMode = _agent.blendModes[material] ??= _blendMode(
    _agent._read,
    material,
    chain,
  );

  /// The blend mode the material instance takes its passes by
  /// ([_passBlendMode]).
  late final int passBlendMode = _agent.passBlendModes[material] ??=
      _passBlendMode(_agent, slot, blendMode);

  /// A blended draw: its blend mode, a set `Render Constant Alpha`, or
  /// `Render Force As Alpha` (program_choice.dart s2Translucent).
  late final bool translucent = s2Translucent(
    blendMode,
    constantAlpha: _agent.constantAlpha,
    forceAlpha: _agent.forceAlpha,
  );

  /// Skinned: a mesh with bones whose batch has usage bit 1. A batch
  /// without it draws its own positions at the agent (the notification
  /// box's icons, their bone weights all zero, sit at the agent's origin).
  /// [ORACLE2 ep201 new game: the treasure room's tutorial notification]
  late final bool skinned =
      mesh.skinned && (batch.json['usage'] as int) & 1 != 0;

  /// Drawn without culling: `Material - Double Sided` or the batch's usage
  /// bit 4. [ORACLE2 ep201 Treasure Room Intro]
  late final bool doubleSided =
      (_agent.doubleSided[material] ??= s2Bool(
        chain,
        'Material - Double Sided',
        false,
      )) ||
      (batch.json['usage'] as int) & 4 != 0;

  /// Mirrored by its agent's render scale: `Render Global Scale` × `Render
  /// Axis Scale` has a negative product over its axes, and the exe culls
  /// front faces in place of back ones (the dialog timer's right mask,
  /// whose chore scales it by a negative x). [formats/s2/shaders.md "Draw
  /// states"]
  bool get mirrored => _agent.mirrored;

  /// The agent's light group (`Render EnvLight Group`, formats/s2/
  /// lighting.md "Light groups"); null for eLightEnvGroup_None, which
  /// draws without the light environment.
  late final int? group = _agent.group;

  /// The light groups the agent casts shadows in (s2LightGroupMask).
  int get groupMask => _agent.groupMask;

  /// Whether the agent casts env-light shadows ([s2CastsEnvShadow]), read
  /// once for every light that asks.
  bool get castsEnvShadow => _agent.castsEnvShadow && _agent.materialCasts!;

  /// The agent's key-derived values (_AgentKeys), set by [_collect].
  late final _AgentKeys _agent;

  /// The draw's name in plans and warnings.
  late final String label = '${agent.name}/$stem#${batch.startIndex}';

  /// `Render Layer` biased to 0–0xffff, as the sort keys take it.
  int get renderLayer => _agent.layer;

  /// `Render Static`: only moving casters draw into local shadow maps.
  bool get isStatic => _agent.isStatic;

  /// The agent's cinematic light rig, when `Render CinLight Rig` names one
  /// that is in the scene (set by [_collect]).
  S2CinRig? cinRig;

  /// The draw's row id in a pass of rows (S2RowSet): one per kept draw.
  late final int rowId = _nextRowId++;

  /// Whether a camera's view test may drop the draw (`Render Cull`).
  bool get viewCulled => _agent.cull;

  /// The frame [skinEntry] was registered in, and the entry
  /// (mesh_skinning.dart): every pass's draw of a skinned batch asks for it.
  Object? skinFrame, skinEntry;
}

/// What a draw reads of its agent's keys, kept while they hold
/// (s2AgentMemo).
class _AgentKeys {
  /// The frame [_frameState] was read in (mesh_draw_kept.dart _agentFrame).
  Object? _frameOf;
  _AgentFrame? _frameState;

  /// The world and view matrices the agent's draws were last placed by,
  /// and a count of its moves: a kept draw places its spheres again only
  /// when its count is behind (s2MeshDrawsOf).
  Float32List? _placedWorld, _placedView;
  int _placed = 0;

  /// The mesh list [_union] (S2SliceAssets.unionBox) was made for.
  List<String>? _unionOf;
  List<double>? _union;

  _AgentKeys(this._a);

  /// The agent as of the frame that last found these keys holding.
  S2SceneAgent _a;

  /// Every key read through [_read], with its value as read
  /// ([_agentKeysIn] keeps these keys while all of them read the same).
  final _reads = <String, Object?>{};

  /// The agent's key [k], recorded: everything here, and every draw value
  /// kept with these keys, reads the agent's keys through this.
  Object? _read(String k) {
    final v = _a.keys(k);
    if (!_reads.containsKey(k)) _reads[k] = _snap(v);
    return v;
  }

  /// Whether agent [a]'s keys read now as every recorded read did.
  bool _holds(S2SceneAgent a) {
    for (final MapEntry(:key, :value) in _reads.entries) {
      if (!_same(value, a.keys(key))) return false;
    }
    return true;
  }

  late final Object? rig = _read('Render CinLight Rig');
  late final Map<String, S2LightmapEntry> lightmaps = _lightmaps(_read);
  late final bool constantAlpha =
      s2Float(_read, 'Render Constant Alpha', -1) >= 0;
  late final bool forceAlpha = s2Bool(_read, 'Render Force As Alpha', false);
  late final bool castsEnvShadow =
      _read('Render EnvLight Shadow Cast Enable') != false;
  late final bool depthTest = _read('Render Depth Test') != false;
  late final bool mirrored = _mirrored(_read);

  /// `Render Cull`: off, a camera's view keeps every batch (the title
  /// shot's logo turns it off with its 1.8 scale).
  late final bool cull = _read('Render Cull') != false;

  /// The render object's materials are forced to alpha: its constant alpha
  /// is set and below 1 (times a second factor the port takes as 1).
  /// [formats/s2/materials.md "Blend classes"] [INF the second factor]
  late final bool alphaForced = _alphaForced(
    s2Float(_read, 'Render Constant Alpha', -1),
  );
  late final int? group = s2LightGroup(
    s2Enum(_read, 'Render EnvLight Group', 0),
  );
  late final int groupMask = s2LightGroupMask(group, switch (_read(
    'Render EnvLight Shadow Cast Groups',
  )) {
    {'mFlags': final num n} => n.toInt(),
    final num n => n.toInt(),
    _ => 0,
  });
  final _hidden = <String, bool>{};

  /// Whether a material of the agent's meshes casts ([_materialCasts]),
  /// set by the first frame that reads it.
  bool? materialCasts;

  /// `Mesh <stem> - Visible` is off.
  bool hidden(String stem) =>
      _hidden[stem] ??= _read('Mesh $stem - Visible') == false;

  late final int layer =
      s2Float(_read, 'Render Layer', 0).toInt().clamp(-0x8000, 0x7fff) + 0x8000;
  late final bool isStatic = _read('Render Static') == true;

  /// BufferObject's key inputs (the world matrices are the frame's).
  late final S2ObjectInputs objectInputs = S2ObjectInputs.fromKeys(_read);

  /// Each mesh's batches of a kind (default, shadow) as [_collect] keeps
  /// them: what they read of the slice and of these keys only.
  final _batches = [<String, _MeshBatches?>{}, <String, _MeshBatches?>{}];

  /// Per material of the agent's meshes (by identity: the slice assets
  /// keep one per mesh and material index): its buffers and its texture
  /// inputs, which read only the material's chain and these keys.
  final materials = Map<S2Material, S2MaterialBuffers>.identity();
  final materialTextures =
      Map<S2Material, Map<String, (S2TextureRef, S2SamplerState?)>>.identity();

  /// BufferInstance per mesh stem.
  final instances = <String, Uint8List>{};

  /// The agent's rows by pass slot (s2AgentRows).
  final _rows = <String, _AgentRows?>{};

  /// Each material's blend mode, the mode it takes its passes by and
  /// `Material - Double Sided`.
  final blendModes = Map<S2Material, int>.identity();
  final passBlendModes = Map<S2Material, int>.identity();
  final doubleSided = Map<S2Material, bool>.identity();
}

/// One mesh's batches of a kind on an agent, as its draws take them: the
/// streams, batch spheres, box and lightmap entry, then per batch its
/// index, its place among its kind, material and chain, or the warning it
/// gives instead.
class _MeshBatches {
  _MeshBatches(this.mesh, this.spheres, this.box, this.lightmap, this.batches);
  final S2MeshStreams mesh;
  final List<S2Sphere> spheres;
  final List<double> box;
  final S2LightmapEntry? lightmap;
  final List<_Batch> batches;

  /// The draws kept from frame to frame, by pass slot and batch index
  /// (s2MeshDrawPlan's `keep`).
  final kept = <String, List<_Kept?>>{};

  /// The batches' mesh draws, by batch index, kept while the agent's keys
  /// hold (s2MeshDrawsOf).
  late final List<S2MeshDraw?> draws = List.filled(mesh.batches.length, null);
}

typedef _Batch = ({
  int index,
  int kind,
  S2Material? material,
  S2KeyValue? chain,
  String? warning,
});

_MeshBatches? _meshBatches(
  S2SliceAssets assets,
  S2SceneAgent a,
  _AgentKeys keys,
  String stem,
  bool shadow,
) {
  final mesh = assets.streams(stem);
  if (mesh == null) return null;
  // A lightmap entry counts only for a mesh with the lightmap UVs its
  // vertex stage reads (TEXCOORD5): BeaconTown's built sand blocks have
  // entries but no such stream, and no input layout could feed it. [INF]
  final lm = mesh.attribute('TEXCOORD', 5) == null
      ? null
      : keys.lightmaps['$stem.d3dmesh'];
  final batches = <_Batch>[];
  var kind = 0;
  for (final (i, b) in mesh.batches.indexed) {
    if (b.shadow != shadow) continue;
    final k = kind++;
    final m = assets.material(stem, mesh, b.material);
    if (m == null || m.$1.slots[0] == null) {
      batches.add((
        index: i,
        kind: k,
        material: null,
        chain: null,
        warning: '$stem batch $i: no material',
      ));
      continue;
    }
    if (_materialKey(m.$1, m.$2, keys._read, _visible) == false) continue;
    batches.add((
      index: i,
      kind: k,
      material: m.$1,
      chain: m.$2,
      warning: null,
    ));
  }
  return _MeshBatches(
    mesh,
    assets.spheres(stem, mesh),
    assets.box(stem, mesh),
    lm,
    batches,
  );
}

/// The render scale's axes (global × axis, each in float) multiplied y · x
/// · z in float is negative (formats/s2/shaders.md "Draw states").
bool _mirrored(S2KeyValue keys) {
  final g = s2Float(keys, 'Render Global Scale', 1);
  final a = s2Vector(keys, 'Render Axis Scale', const [1, 1, 1]);
  final x = ucrt.r32(g * a[0]), y = ucrt.r32(g * a[1]);
  final z = ucrt.r32(g * a[2]);
  return ucrt.r32(ucrt.r32(y * x) * z) < 0;
}

final _draws = Expando<Map<bool, List<S2MeshDraw>>>('s2 mesh draws');

int _nextRowId = 0;

_AgentKeys _agentKeys(S2Frame f, S2SceneAgent a) =>
    _agentKeysIn(f.memory.agentMemo[_meshDrawsSlot] ??= {}, a);

const _meshDrawsSlot = 'mesh draws';

/// Whether agent [a]'s mesh [stem] is hidden (`Mesh <stem> - Visible`
/// off), read once while its keys hold.
bool s2MeshHidden(S2Frame f, S2SceneAgent a, String stem) =>
    a.keysVersion == null
    ? a.keys('Mesh $stem - Visible') == false
    : _agentKeys(f, a).hidden(stem);

/// Every mesh batch of the frame's visible agents, default batches or
/// [shadow] batches, in agent then mesh then batch order, before any view
/// culls them. An agent draws while `Runtime: Visible` holds and a mesh
/// while its `Mesh <stem> - Visible` is not false; a frame of
/// [S2Frame.everyAgent] takes them all.
List<S2MeshDraw> s2MeshDraws(S2Frame f, {bool shadow = false}) =>
    (_draws[f] ??= {})[shadow] ??= s2MeshDrawsOf(f, f.source.agents, shadow);

/// [s2MeshDraws] of [agents] only (a scene's warm-up lists a few agents at
/// a time).
List<S2MeshDraw> s2MeshDrawsOf(
  S2Frame f,
  Iterable<S2SceneAgent> agents,
  bool shadow,
) {
  final assets = f.builder.assets;
  final out = <S2MeshDraw>[];
  final caches = _cachesOf(f);
  final rigs = caches.rigs ??= _rigs(f);
  final every = f.everyAgent;
  final memo = f.memory.agentMemo[_meshDrawsSlot] ??= {};
  for (final a in agents) {
    if ((!a.visible && !every) || a.meshes.isEmpty) continue;
    final keys = _agentKeysIn(memo, a);
    keys.materialCasts ??= _materialCasts(assets, a, keys);
    final rig = rigs(keys.rig);
    final byStem = keys._batches[shadow ? 1 : 0];
    final viewWorld = s2ViewWorld(a);
    // The union of its meshes' boxes, kept while its mesh list holds.
    final stems = a.meshes;
    final List<double>? union;
    if (keys._unionOf case final had? when _sameStems(had, stems)) {
      union = keys._union;
    } else {
      union = keys._union = assets.unionBox(stems);
      keys._unionOf = List.of(stems);
    }
    // Whether the agent moved (its world or view matrix, bit for bit) since
    // its draws were placed: checked once per agent, not per draw.
    if (!_sameBits(keys._placedWorld, a.world) ||
        !_sameBits(keys._placedView, viewWorld)) {
      keys
        .._placedWorld = _copyOf(keys._placedWorld, a.world)
        .._placedView = _copyOf(keys._placedView, viewWorld)
        .._placed += 1;
    }
    for (final stem in a.meshes) {
      if (keys.hidden(stem) && !every) continue;
      final mb = byStem.containsKey(stem)
          ? byStem[stem]
          : byStem[stem] = _meshBatches(assets, a, keys, stem, shadow);
      if (mb == null) continue;
      final lm = mb.lightmap;
      for (final b in mb.batches) {
        if (b.warning case final w?) {
          f.context.warnings.add(w);
          continue;
        }
        if (a.textures case final swaps?
            when !every && _swapHidden(b.material!, swaps)) {
          continue;
        }
        final had = mb.draws[b.index];
        final d =
            had ??
            (S2MeshDraw._(
              a,
              stem,
              mb.mesh,
              b.index,
              b.kind,
              b.material!,
              b.chain!,
              lm,
              lm == null ? null : _atlas(f, lm.page),
              s2WorldSphere(mb.spheres[b.index], a.world),
              mb.box,
              mb,
            ).._agent = keys);
        mb.draws[b.index] = d;
        d
          ..agent = a
          ..cinRig = rig
          ..viewBox = union ?? mb.box;
        // The spheres again only when the agent moved since the draw was
        // last placed: most agents stand still.
        if (d._placedAt != keys._placed) {
          if (had != null) {
            d.sphere = s2WorldSphere(mb.spheres[b.index], a.world);
          }
          d
            ..viewSphere = identical(viewWorld, a.world)
                ? d.sphere
                : s2WorldSphere(mb.spheres[b.index], viewWorld)
            .._placedAt = keys._placed;
        }
        d.viewWorld = viewWorld;
        out.add(d);
      }
    }
  }
  return out;
}

/// [now] copied into [into] (made when null or of another length).
Float32List _copyOf(Float32List? into, Float32List now) =>
    (into != null && into.length == now.length ? into : Float32List(now.length))
      ..setAll(0, now);

/// What a frame computes once per agent, mesh or light group and shares
/// among its draws.
class _FrameCaches {
  final objects = <String, Uint8List>{};

  /// The agents whose BufferObject was made anew this frame over one they
  /// had, and their blocks by role (mesh_draw_kept.dart).
  final moved = <String>{};
  final objectRoles = <String, Uint8List>{};
  final cin = <String, Uint8List>{};

  /// BufferLightCin by rig and shadow rows (identity): the rig's members'.
  final cinByRig = HashMap<(S2CinRig, List<double>), Uint8List>(
    equals: (a, b) => identical(a.$1, b.$1) && identical(a.$2, b.$2),
    hashCode: (k) =>
        Object.hash(identityHashCode(k.$1), identityHashCode(k.$2)),
  );
  final lights = <int, Map<int, Map<String, Uint8List>>>{};

  /// Each rig's BufferLightCin without its shadow rows, by rig.
  final cinBases = HashMap<S2CinRig, Uint8List>.identity();

  /// The same blocks by role, for the kept draws (mesh_draw_kept.dart).
  final cinRoles = <String, Uint8List>{};
  final lightRoles = <int, Map<int, Map<String, Uint8List>>>{};

  /// The frame's rigs by the Symbol an agent names (mesh_draw_rigs.dart),
  /// for both collections.
  S2CinRig? Function(Object?)? rigs;
}

_FrameCaches _cachesOf(S2Frame f) =>
    (f.meshCaches ??= _FrameCaches()) as _FrameCaches;

/// BufferObject of [d]'s agent (formats/s2/shaders.md "BufferObject").
Uint8List s2DrawObjectBlock(S2Frame f, S2MeshDraw d) =>
    _cachesOf(f).objects[d.agent.name] ??= _objectBlock(f, d);

/// [d]'s agent's BufferObject, the last frame's block again while its
/// inputs hold (the same object inputs, world and last world, bit for bit):
/// an agent that does not move keeps one block, which the plan codec and
/// the runner send and upload once.
Uint8List _objectBlock(S2Frame f, S2MeshDraw d) {
  final a = d.agent;
  final inputs = d._agent.objectInputs;
  final prev = f.memory.lastWorld(a);
  final kept = f.memory.objectBlocks[a.name];
  if (kept != null &&
      identical(kept.$1, inputs) &&
      _sameBits(kept.$2, a.world) &&
      (prev == null ? kept.$3 == null : _sameBits(kept.$3, prev))) {
    return kept.$4;
  }
  final bytes = s2BufferObject(
    f.index.members[3]!,
    a.world,
    inputs,
    prevWorld: prev,
  );
  if (kept != null) _cachesOf(f).moved.add(a.name);
  f.memory.objectBlocks[a.name] = (
    inputs,
    Float32List.fromList(a.world),
    prev == null ? null : Float32List.fromList(prev),
    bytes,
  );
  return bytes;
}

/// Whether [a] holds [b]'s floats bit for bit (signs of zero included).
bool _sameStems(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

bool _sameBits(Float32List? a, Float32List b) {
  if (a == null || a.length != b.length) return false;
  // Equal floats of the same sign hold the same bits; a NaN counts as
  // changed, which only remakes what it feeds (no views made per call).
  for (var i = 0; i < a.length; i++) {
    final x = a[i], y = b[i];
    if (x != y || x.isNegative != y.isNegative) return false;
  }
  return true;
}

/// BufferInstance of [d]'s mesh on its agent: its mesh and lightmap entry
/// only, so kept with the agent's keys.
Uint8List s2DrawInstanceBlock(S2Frame f, S2MeshDraw d) =>
    d._agent.instances[d.stem] ??= s2BufferInstance(
      f.index.members[4]!,
      d.mesh,
      lightmap: d.lightmap,
    );

/// [d]'s material parameter buffers and texture files, kept with the
/// agent's keys (they read nothing else that changes).
S2MaterialBuffers s2DrawMaterial(S2Frame f, S2MeshDraw d) =>
    d._agent.materials[d.material] ??= s2MaterialBuffers(
      d.material,
      materialKeys: d.chain,
      agentKeys: d._agent._read,
      draw: S2MaterialDrawInputs(
        time: s2Float(d._agent._read, 'Render Material Time', 0),
      ),
    );

/// The light environment's dynamic bits for an agent of light [group]:
/// environment lighting and, when the group has one, the key light (the
/// shadow bit drops in the program lookup) for groups 0–7, the groups with
/// slot masks and key lights; none above them (`obj_skydomeSoluna`, group
/// 16, draws unlit) [ORACLE2 ep201 Treasure Room Intro] [INF], nor without
/// a group (eLightEnvGroup_None, formats/s2/lighting.md "Light groups").
int s2DrawLightBits(S2Frame f, int? group, {S2CinRig? rig}) {
  // A cinematic rig lights the agent instead, keeping the environment's
  // lights only at a positive `CinRig - Intensity EnvLight`. [ORACLE2 ep201
  // Treasure Room Intro, first choice] [INF]
  final cin = rig == null ? 0 : s2CinLighting;
  if (rig != null && rig.envIntensity <= 0) return cin;
  if (group == null || group >= s2KeyLightGroups) return cin;
  // A view without any light or key light (a UI scene's: its light blocks
  // are empty) draws unlit. [ORACLE2 ep201 Treasure Room Intro, first
  // choice: the UI views' programs] [INF]
  if (f.lights.records.isEmpty && f.lights.keyLights.isEmpty) return cin;
  final key = f.lights.keyOf[0][group];
  return cin |
      s2EnvLighting |
      (key >= 0 ? s2EnvKeyLight | s2EnvKeyLightShadow : 0);
}

/// The program [d] draws with in a material pass of [passType], with the
/// pass's own dynamic bits [passBits]; the program of its draw kept in
/// pass slot [keep] (s2MeshDrawPlan) when that draw asked the same.
S2ProgramChoice? s2DrawProgram(
  S2Frame f,
  S2MeshDraw d, {
  required int passType,
  int passBits = 0,
  String? keep,
  bool needs = false,
}) {
  final had = keep == null ? null : d._batches.kept[keep]?[d.batchIndex];
  // A kept draw whose agent's frame is last frame's asks as it did
  // (s2MeshDrawPlan's shortcut): its requests are not read again.
  if (had != null &&
      d.agent.textures == null &&
      had.passBits == passBits &&
      had.inputs.passType == passType &&
      had.agentFrame != null &&
      identical(had.agentFrame, _agentFrame(f, d))) {
    return had.inputs.choice;
  }
  final (staticRequest, dynamicRequest, blendMode) = _requests(f, d, passBits);
  if (keep != null) {
    if (had != null &&
        had.inputs.asks(
          d,
          passType,
          staticRequest,
          dynamicRequest,
          blendMode,
        )) {
      return had.inputs.choice;
    }
  }
  return _program(f, d, passType, staticRequest, dynamicRequest, blendMode);
}

/// [d]'s static and dynamic program requests and the blend mode its view
/// takes the program by.
(int, int, int) _requests(S2Frame f, S2MeshDraw d, int passBits) => (
  // Without the HBAO passes nothing writes their target, so meshes ask for
  // no HBAO. [INF]
  s2StaticRequest(
    skinned: d.skinned,
    lightmapped: d.lightmap != null,
    hbao: s2HbaoOn(f),
  ),
  s2DynamicRequest(
    lightBits: s2DrawLightBits(f, d.group, rig: d.cinRig),
    passBits: passBits,
    blendMode: d.blendMode,
    translucent: d.translucent,
  ),
  d.passBlendMode,
);

S2ProgramChoice? _program(
  S2Frame f,
  S2MeshDraw d,
  int passType,
  int staticRequest,
  int dynamicRequest,
  int blendMode,
) {
  // Per material slot and key chain (the slice's cached material keeps
  // both from frame to frame).
  final allowed = (_allowed[d.chain] ??= {})[d.slot] ??=
      s2MaterialAllowedDynamic(
        d.slot,
        lightModel: s2Enum(d.chain, 'Material - Light Model', 3),
        rimEnabled: s2Bool(d.chain, 'Material - Light Rim Enable', false),
      );
  // The choice is a function of these and the material slot, which the
  // slice's cached material keeps from frame to frame.
  final key = (passType, staticRequest, dynamicRequest, blendMode, allowed);
  final memo = _choices[d.slot] ??= {};
  if (memo.containsKey(key)) return memo[key];
  return memo[key] = s2ChooseProgram(
    f.index,
    d.slot,
    passType,
    staticRequest: staticRequest,
    dynamicRequest: dynamicRequest,
    blendMode: blendMode,
    allowedDynamic: allowed,
  );
}

final _allowed = Expando<Map<S2MaterialSlot, int>>('s2 allowed bits');
final _choices = Expando<Map<(int, int, int, int, int), S2ProgramChoice?>>(
  's2 program choices',
);

/// The light blocks of group [group], variant [variant]: BufferLightEnv,
/// BufferLightAmbient and BufferLightEnvData_High (formats/s2/lighting.md).
Map<String, Uint8List> s2DrawLightBlocks(S2Frame f, int group, int variant) =>
    (_cachesOf(f).lights[group] ??= {})[variant] ??= () {
      final m = f.index.members;
      return <String, Uint8List>{
        'BufferLightEnv': s2LightEnvBuffer(
          m[6]!,
          f.lights,
          group: group,
          variant: variant,
          cameraY: f.cameraState.position[1],
          keyShadow: f.keyShadow,
        ),
        'BufferLightAmbient': s2LightAmbientBuffer(m[19]!, f.lights, group),
        'BufferLightEnvData_High': s2LightEnvDataHigh(
          m[15]!,
          f.lights,
          shadows: f.lightShadows,
        ),
      };
    }();

final _meshBatchBlocks = Expando<Map<int, Uint8List>>('s2 mesh batch blocks');

/// A constant buffer's member table by its block name.
/// The light blocks of a draw without a light group (s2MeshDrawPlan): zeros
/// of each block's size.
final _unbound = Uint8List(0);
final _zeros = <int, Uint8List>{};

Map<String, S2Member> _members(S2ShaderIndex index, String name) =>
    index.members[s2BufferIds[name]] ??
    (throw StateError('no members for $name'));

/// [d]'s material inputs by shader name (`Sampler_sMaterialInput<i>`),
/// each the texture its agent's [swaps] draw in place of the input's own.
Map<String, (S2TextureRef, S2SamplerState?)> _materialTextures(
  S2Frame f,
  S2MeshDraw d, [
  S2TextureSwaps? swaps,
]) => {
  for (final MapEntry(key: i, value: file) in s2DrawMaterial(
    f,
    d,
  ).textures.entries)
    if (file != null)
      'Sampler_sMaterialInput$i': _file(
        f,
        swaps?.textureFor(_stem(file)) ?? _stem(file),
        16,
      ),
};

/// Whether [swaps] hide a batch of material [m]: one of its inputs' own
/// textures is hidden (ShaderHideTexture, a chore's texture visibility).
bool _swapHidden(S2Material m, S2TextureSwaps swaps) {
  for (final t in m.slots[0]!.textures) {
    if (t.file case final file? when swaps.hidden(_stem(file))) return true;
  }
  return false;
}

/// A slice texture with the sampler its sampler state asks for, kept: both
/// come from the slice's texture file only.
(S2TextureRef, S2SamplerState?) _file(S2Frame f, String stem, int aniso) =>
    ((_files[f.builder.assets] ??= {})[aniso] ??= {})[stem] ??= () {
      final info = f.builder.assets.texture(stem);
      return (
        S2FileTexture(stem, srgb: info?.srgb ?? false),
        s2TextureSampler(info?.samplerState ?? 0x11, anisotropy: aniso),
      );
    }();

final _files = Expando<Map<int, Map<String, (S2TextureRef, S2SamplerState?)>>>(
  's2 file textures',
);

/// Each shader's texture bindings: name and sampler register (null: none)
/// of every bound texture it declares, in its bindings' order.
List<(String, int?)> s2TextureBindings(
  S2Shader shader,
) => _bindings[shader] ??= [
  for (final b in (shader.json['bindings'] as List? ?? const []).cast<Map>())
    if (b['size'] == 0 &&
        shader.textures.any((t) => t.name == b['name'] as String))
      (b['name'] as String, b['sampler'] is int ? b['sampler'] as int : null),
];

final _bindings = Expando<List<(String, int?)>>('s2 texture bindings');

/// Adds a shadow pass's caster draws to [pass]: [d]raws (s2MeshDraws, the
/// default batches for a local light's map, the shadow batches for the
/// cascades) that reach inside the view's six [planes], through
/// [s2MeshDrawPlan] with material pass type [passType] (2, the shadow map),
/// the pass's own dynamic bits ([passBits]: MESH_SHADOW_CASCADE,
/// VAR_CAMERA_CLIP_PLANES), the view's [blocks] (its BufferCamera,
/// BufferShadow) and [textures], [viewport], [instances] and an indirect
/// argument range per draw ([indirect], given the draw's index among the
/// added ones). Casters keep agent, mesh and batch order until the exe's
/// sort key is traced (mesh_order.dart).
void s2AddCasterDraws(
  S2Frame f,
  S2RenderPassPlan pass,
  List<S2MeshDraw> draws, {
  required List<double> planes,
  int passType = 2,
  int passBits = 0,
  Map<String, Uint8List> blocks = const {},
  Map<String, (S2TextureRef, S2SamplerState?)> textures = const {},
  List<double>? viewport,
  int instances = 1,
  S2BufferRef? Function(S2MeshDraw d, int index)? indirect,
}) {
  var k = 0;
  for (final d in draws) {
    if (d.translucent || !s2MeshDrawInView(d, planes)) continue;
    final draw = s2MeshDrawPlan(
      f,
      d,
      passType: passType,
      passBits: passBits,
      blocks: blocks,
      textures: textures,
      viewport: viewport,
      instances: instances,
      indirect: indirect?.call(d, k),
    );
    if (draw == null) continue;
    pass.draws.add(draw);
    k++;
  }
}
