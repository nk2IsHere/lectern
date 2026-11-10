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

part 'mesh_draw_casts.dart';
part 'mesh_draw_kept.dart';
part 'mesh_draw_rigs.dart';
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
Object? _materialKey(S2Material m, S2KeyValue chain, S2SceneAgent a, String k) {
  if (m.runtime[k] case final rt?) {
    if (a.keys(rt) case final v?) return v;
  }
  return chain(k);
}

/// One mesh batch an agent draws this frame, with what every pass's draw
/// of it reads: its material and property chain, lightmap, world bounding
/// sphere, blend mode and light group.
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
  final S2SceneAgent agent;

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
  final S2Sphere sphere;

  /// The mesh's bounding box in its own space (min, max).
  final List<double> meshBox;

  /// The agent's batches of this mesh and kind, which keep its draws.
  final _MeshBatches _batches;

  /// The matrix and batch sphere a camera's view test places the mesh by
  /// ([s2MeshDrawInCameraView]): a skinned agent's world through its root
  /// joint's skinning matrix, else the world and [sphere] (set by
  /// [_collect]).
  late final Float32List viewWorld;
  late final S2Sphere viewSphere;

  S2MeshBatch get batch => mesh.batches[batchIndex];
  S2MaterialSlot get slot => material.slots[0]!;

  /// `Material - Blend Mode` (0 opaque, 3 alpha test, …), or a legacy
  /// material's blend key on the agent (S2Material.legacyBlend).
  /// Kept with the agent's keys: it reads them and the material's chain.
  late final int blendMode = _agent.blendModes[material] ??=
      switch (material.legacyBlend) {
        final k? => s2Enum(
          _agent._a.keys,
          k,
          s2Enum(chain, 'Material - Blend Mode', 0),
        ),
        null => s2Enum(chain, 'Material - Blend Mode', 0),
      };

  /// The blend mode the 3D view takes its material pass by
  /// (s2BlendClassViews): 0 while a legacy material's blend key is set on
  /// the agent, else the material's own `Material - Blend Mode`.
  late final int materialBlendMode = _agent.materialBlendModes[material] ??=
      switch (material.legacyBlend) {
        final k? when _agent._a.keys(k) != null => 0,
        _ => s2Enum(chain, 'Material - Blend Mode', 0),
      };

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
}

/// What a draw reads of its agent's keys, kept while they hold
/// (s2AgentMemo).
class _AgentKeys {
  _AgentKeys(this._a)
    : rig = _a.keys('Render CinLight Rig'),
      lightmaps = _lightmaps(_a.keys),
      constantAlpha = s2Float(_a.keys, 'Render Constant Alpha', -1) >= 0,
      forceAlpha = s2Bool(_a.keys, 'Render Force As Alpha', false),
      group = s2LightGroup(s2Enum(_a.keys, 'Render EnvLight Group', 0)),
      castsEnvShadow = _a.keys('Render EnvLight Shadow Cast Enable') != false,
      depthTest = _a.keys('Render Depth Test') != false,
      mirrored = _mirrored(_a.keys);
  final S2SceneAgent _a;
  final Object? rig;
  final Map<String, S2LightmapEntry> lightmaps;
  final bool constantAlpha, forceAlpha, castsEnvShadow, depthTest, mirrored;
  final int? group;
  late final int groupMask = s2LightGroupMask(group, switch (_a.keys(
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
      _hidden[stem] ??= _a.keys('Mesh $stem - Visible') == false;

  late final int layer =
      s2Float(_a.keys, 'Render Layer', 0).toInt().clamp(-0x8000, 0x7fff) +
      0x8000;
  late final bool isStatic = _a.keys('Render Static') == true;

  /// BufferObject's key inputs (the world matrices are the frame's).
  late final S2ObjectInputs objectInputs = S2ObjectInputs.fromKeys(_a.keys);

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

  /// Each material's blend mode, its own `Material - Blend Mode` and
  /// `Material - Double Sided`.
  final blendModes = Map<S2Material, int>.identity();
  final materialBlendModes = Map<S2Material, int>.identity();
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
    if (_materialKey(m.$1, m.$2, a, _visible) == false) continue;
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

_AgentKeys _agentKeys(S2Frame f, S2SceneAgent a) =>
    s2AgentMemo(f, a, _meshDrawsSlot, () => _AgentKeys(a));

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
  final rigs = _rigs(f);
  final every = f.everyAgent;
  final memo = f.memory.agentMemo[_meshDrawsSlot] ??= {};
  for (final a in agents) {
    if ((!a.visible && !every) || a.meshes.isEmpty) continue;
    final keys = s2AgentMemoIn(memo, a, () => _AgentKeys(a));
    keys.materialCasts ??= _materialCasts(assets, a);
    final rig = rigs(keys.rig);
    final byStem = keys._batches[shadow ? 1 : 0];
    final viewWorld = s2ViewWorld(a);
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
        final sphere = s2WorldSphere(mb.spheres[b.index], a.world);
        out.add(
          S2MeshDraw._(
              a,
              stem,
              mb.mesh,
              b.index,
              b.kind,
              b.material!,
              b.chain!,
              lm,
              lm == null ? null : _atlas(f, lm.page),
              sphere,
              mb.box,
              mb,
            )
            ..cinRig = rig
            .._agent = keys
            ..viewWorld = viewWorld
            ..viewSphere = identical(viewWorld, a.world)
                ? sphere
                : s2WorldSphere(mb.spheres[b.index], viewWorld),
        );
      }
    }
  }
  return out;
}

/// What a frame computes once per agent, mesh or light group and shares
/// among its draws.
class _FrameCaches {
  final objects = <String, Uint8List>{};
  final cin = <String, Uint8List>{};

  /// BufferLightCin by rig and shadow rows (identity): the rig's members'.
  final cinByRig = HashMap<(S2CinRig, List<double>), Uint8List>(
    equals: (a, b) => identical(a.$1, b.$1) && identical(a.$2, b.$2),
    hashCode: (k) =>
        Object.hash(identityHashCode(k.$1), identityHashCode(k.$2)),
  );
  final lights = <int, Map<int, Map<String, Uint8List>>>{};

  /// The same blocks by role, for the kept draws (mesh_draw_kept.dart).
  final cinRoles = <String, Uint8List>{};
  final lightRoles = <int, Map<int, Map<String, Uint8List>>>{};
}

final _caches = Expando<_FrameCaches>('s2 mesh draw caches');

_FrameCaches _cachesOf(S2Frame f) => _caches[f] ??= _FrameCaches();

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
  f.memory.objectBlocks[a.name] = (
    inputs,
    Float32List.fromList(a.world),
    prev == null ? null : Float32List.fromList(prev),
    bytes,
  );
  return bytes;
}

/// Whether [a] holds [b]'s floats bit for bit (signs of zero included).
bool _sameBits(Float32List? a, Float32List b) {
  if (a == null || a.length != b.length) return false;
  final ia = Int32List.view(a.buffer, a.offsetInBytes, a.length);
  final ib = Int32List.view(b.buffer, b.offsetInBytes, b.length);
  for (var i = 0; i < ia.length; i++) {
    if (ia[i] != ib[i]) return false;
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
      agentKeys: d.agent.keys,
      draw: S2MaterialDrawInputs(
        time: s2Float(d.agent.keys, 'Render Material Time', 0),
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

/// Views whose draws take their material's pass of their blend class (a
/// UI view's: the dialog buttons' class-2 programs); the 3D view takes
/// class 0 while a legacy material's blend key is set on the agent, else
/// its material's own `Material - Blend Mode`'s: the Soluna (mode 5, key
/// set) draws class 0, blended, and BeaconTown's cracking block (mode 1)
/// class 2, whose alpha is the cracks' (class 0 writes alpha 1: an opaque
/// black cube); only legacy materials compile all four classes. [ORACLE2
/// ep201 Treasure Room Intro, cs_Enter_1 3.533 s and the first choice]
/// [ORACLE2 ep201 BeaconTown free walk: tag walk2-struggle, eid 4724] [INF]
final s2BlendClassViews = Expando<bool>('s2 blend-class views');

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
  final (staticRequest, dynamicRequest, blendMode) = _requests(f, d, passBits);
  if (keep != null) {
    final had = d._batches.kept[keep]?[d.batchIndex];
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
  s2BlendClassViews[f] == true ? d.blendMode : d.materialBlendMode,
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

/// The draw of [d] in a material pass of [passType]: its program's shaders
/// with the blocks and textures they declare, from the frame (camera,
/// scene, light environment), the draw (object, instance, material,
/// lightmap) and [blocks] and [textures], which override, with [stencil]
/// and [stencilRef] its stencil test; null with a warning when the slice
/// has no program for it.
/// With a pass slot [keep] (the pass's name for its draws of a batch), the
/// draw binds the frame's own blocks by role (S2FrameRole) and is kept: a
/// later frame's draw of the batch in the same slot from the same inputs
/// is the same object (mesh_draw_kept.dart). [needs]: only what the runner
/// makes ready ahead (its shaders, geometry and textures), no blocks.
S2DrawPlan? s2MeshDrawPlan(
  S2Frame f,
  S2MeshDraw d, {
  required int passType,
  int passBits = 0,
  Map<String, Uint8List> blocks = const {},
  Map<String, (S2TextureRef, S2SamplerState?)> textures = const {},
  S2DrawState? state,
  S2Stencil? stencil,
  int stencilRef = 0,
  List<double>? viewport,
  int instances = 1,
  S2BufferRef? indirect,
  Map<int, (S2BufferRef, int, String)> streams = const {},
  String? keep,
  bool needs = false,
}) {
  final (staticRequest, dynamicRequest, blendMode) = _requests(f, d, passBits);
  final kept = keep == null
      ? null
      : d._batches.kept[keep] ??= List.filled(d.mesh.batches.length, null);
  final had = kept?[d.batchIndex];
  // A kept draw's program again without its lookups: the same requests
  // of the same batch under the same keys.
  final choice =
      had != null &&
          had.inputs.asks(d, passType, staticRequest, dynamicRequest, blendMode)
      ? had.inputs.choice
      : _program(f, d, passType, staticRequest, dynamicRequest, blendMode);
  final pass = choice?.program?.passes.first;
  if (pass == null || pass.vertex == null) {
    f.context.warnings.add(
      '${d.label}: no program for pass $passType (${choice?.key})',
    );
    return null;
  }
  final engine = s2MeshEngineTextures(f);
  final cin = f.cinShadows[d.agent.name];
  // The material's textures are the same in every pass and frame while the
  // agent's keys hold; an agent's texture swaps change them in between, so
  // a kept draw compares them.
  final swaps = d.agent.textures;
  final material = swaps == null
      ? d._agent.materialTextures[d.material] ??= _materialTextures(f, d)
      : _materialTextures(f, d, swaps);
  _DrawInputs? inputs;
  if (kept != null) {
    inputs = _DrawInputs(
      f,
      d,
      choice!,
      (staticRequest, dynamicRequest, blendMode),
      passType,
      blocks,
      textures,
      state,
      stencil,
      stencilRef,
      viewport,
      instances,
      indirect,
      streams,
      engine,
      cin,
      material,
    );
    if (had != null && had.holds(inputs, f, d)) return had.again(f, d);
  }
  final label = d.label;
  final warnings = f.context.warnings.length;
  final effect = s2PassEffect(passType)!;
  final glows = d.slot.glows;
  final lightVariant = d.lightmap != null ? 1 : 2;
  // The frame's own blocks the draw binds by role, as _Kept.again binds
  // them again.
  var roles = 0;
  Uint8List? object;
  Uint8List? block(String name) =>
      blocks[name] ??
      switch (name) {
        'BufferCamera' when keep != null => () {
          roles |= _cameraRole;
          return f.cameraRole();
        }(),
        'BufferCamera' => f.camera,
        'BufferScene' when keep != null => () {
          roles |= _sceneRole;
          return f.sceneRole();
        }(),
        'BufferScene' => f.scene,
        'BufferObject' => object = s2DrawObjectBlock(f, d),
        'BufferInstance' => s2DrawInstanceBlock(f, d),
        // Per batch and place, kept: one object for every pass and frame.
        'BufferMeshBatch' =>
          (_meshBatchBlocks[d.batch] ??= {})[d.kindIndex] ??= s2BufferMeshBatch(
            _members(f.index, name),
            d.kindIndex,
            d.batch,
          ),
        'BufferMaterialBase' => s2DrawMaterial(f, d).baseBytes,
        'BufferMaterialMain' => s2DrawMaterial(f, d).mainBytes,
        'BufferLightCin' when d.cinRig != null && keep != null => () {
          roles |= _cinRole;
          return _cinRoleOf(f, d);
        }(),
        'BufferLightCin' when d.cinRig != null => _cinBlock(f, d),
        'BufferLightEnv' ||
        'BufferLightAmbient' ||
        'BufferLightEnvData_High' => switch (d.group) {
          final g? when keep != null => () {
            roles |= _lightRole;
            return s2DrawLightRoles(f, g, lightVariant)[name];
          }(),
          final g? => s2DrawLightBlocks(f, g, lightVariant)[name],
          // A draw without a light group gets no light environment from
          // the exe, which leaves the slot unbound; an unbound D3D11
          // constant buffer reads zeros. [formats/s2/lighting.md "Light
          // groups"] [INF]
          null => _unbound,
        },
        _ => null,
      };
  // The draw's textures by name, the first that has it: [textures], the
  // material's, the lightmap, the rig's shadow, the engine's.
  (S2TextureRef, S2SamplerState?)? available(String name) {
    if (textures[name] case final t?) return t;
    if (material[name] case final t?) return t;
    if (name == 'Sampler_sLightMap0') {
      if (d.lightmapTexture case final lm?) return _file(f, lm, 1);
    }
    if (cin != null && name == 'Sampler_sEVSMShadow1') {
      return (cin, engine['Sampler_sEVSMShadow1']?.$2);
    }
    return engine[name];
  }

  S2Resources resources(String id) {
    final shader = f.index.shaders[id];
    final r = S2Resources();
    if (shader == null) return r;
    for (final b in needs ? const <S2Block>[] : shader.blocks) {
      var bytes = block(b.name);
      if (identical(bytes, _unbound)) {
        bytes = _zeros[b.rows] ??= Uint8List(16 * b.rows);
      }
      if (bytes == null) {
        f.context.warnings.add('$label $id: no ${b.name}');
      } else {
        r.blocks[b.name] = bytes;
      }
    }
    for (final (name, sampler) in s2TextureBindings(shader)) {
      final t = available(name);
      if (t == null) {
        f.context.warnings.add('$label $id: no texture $name');
        continue;
      }
      r.textures[name] = t.$1;
      if (sampler != null) {
        if (t.$2 case final smp?) r.samplers[sampler] = smp;
      }
    }
    return r;
  }

  // A skinned mesh draws from its CS_ApplySkinning output.
  var skinned = false;
  if (d.skinned && streams.isEmpty) {
    if (f.index.shaders[pass.vertex!] case final vs?) {
      streams = s2SkinnedStreams(f, d, vs);
      skinned = true;
    }
  }
  final mesh = S2MeshGeometry(
    d.stem,
    d.batch.shadow ? 1 : 0,
    d.batch.startIndex,
    d.batch.numIndices,
    instances: instances,
    indirect: indirect,
    streams: streams,
  );
  final plan = S2DrawPlan(
    label: label,
    vertex: pass.vertex!,
    pixel: pass.pixel,
    geometry: mesh,
    state:
        state ??
        s2MeshDrawState(
          effect,
          blendMode: d.blendMode,
          translucent: d.translucent,
          doubleSided: d.doubleSided,
          mirrored: d.mirrored,
          glows: glows,
          depthTest: d._agent.depthTest,
          stencil: stencil,
        ),
    viewport:
        viewport ??
        [0, 0, f.context.width.toDouble(), f.context.height.toDouble(), 0, 1],
    vertexResources: resources(pass.vertex!),
    pixelResources: pass.pixel == null ? S2Resources() : resources(pass.pixel!),
    stencilRef: stencilRef,
  );
  // A draw that warned is made again each frame, so its warnings are.
  if (kept != null && f.context.warnings.length == warnings) {
    kept[d.batchIndex] = _Kept(plan, inputs!, object, roles, skinned);
  }
  return plan;
}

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
