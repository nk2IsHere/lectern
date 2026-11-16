import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_kept/mcsm_kept.dart';
import 'package:mcsm_math/ucrt.dart' as ucrt;

import '../buffers/buffer_members.dart';
import '../buffers/draw_buffers.dart';
import '../buffers/light_cin_buffers.dart';
import '../buffers/light_env_buffers.dart';
import '../constant_block.dart';
import '../float_bits.dart';
import '../frame_plan.dart';
import '../frame_source.dart';
import '../lighting/light_env.dart';
import '../materials/mesh_streams.dart';
import '../materials/program_choice.dart';
import '../materials/t3_material.dart';
import '../shader_index.dart';
import 'frame_builder.dart';
import 'hbao_passes.dart';
import 'mesh_resources.dart';
import 'mesh_skinning.dart';
import 'slice_assets.dart';

part 'mesh_draw_blend.dart';
part 'mesh_draw_casts.dart';
part 'mesh_draw_kept.dart';
part 'mesh_draw_lights.dart';
part 'mesh_draw_keys.dart';
part 'mesh_draw_plan.dart';
part 'mesh_draw_rigs.dart';
part 'mesh_draw_rows.dart';
part 'mesh_draw_views.dart';

/// The empty symbol, which names concatenate onto.
const _zero16 = '0000000000000000';

final _visible = symbolConcat(_zero16, 'Material - Visible');

/// A material instance's key [k] (hex) as its draw reads it: the mesh
/// agent's value under the material's runtime name for it, else the
/// material's own chain (formats/s2/materials.md "Parameter values"). A
/// batch whose `Material - Visible` is false does not draw: the
/// notification's box shows one of its three icons so. [ORACLE2 ep201 new
/// game: the treasure room's tutorial notification]
Object? _materialKey(T3Material m, KeyValue chain, KeyValue agent, String k) {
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
class MeshDraw {
  MeshDraw._(
    this.agent,
    this.stem,
    this.mesh,
    this.batchIndex,
    this.kindIndex,
    this.material,
    this.chain,
    this.lightmap,
    this.lightmapTexture,
    this.meshBox,
    this._batches,
  );

  /// The frame's agent (the frame source makes one per frame).
  SceneAgent agent;

  /// The mesh's stem (`meshes/<stem>.glb`).
  final String stem;
  final MeshStreams mesh;

  /// The batch's index in [MeshStreams.batches], and its place among the
  /// mesh's batches of its kind (default or shadow; BufferMeshBatch's
  /// sMeshBatchIndex).
  final int batchIndex, kindIndex;
  final T3Material material;

  /// The material's property chain (formats/s2/materials.md).
  final KeyValue chain;
  final LightmapEntry? lightmap;

  /// The lightmap page's atlas texture stem.
  final String? lightmapTexture;

  /// The batch's bounding sphere in world space.
  final sphere = WorldSphere();

  /// The mesh's bounding box in its own space (min, max).
  final List<double> meshBox;

  /// The agent's batches of this mesh and kind, which keep its draws.
  final _MeshBatches _batches;

  /// The matrix and batch sphere a camera's view test places the mesh by
  /// ([meshDrawInCameraView]): a skinned agent's world through its root
  /// joint's skinning matrix, else the world and [sphere] (set by
  /// [_collect]).
  late Float32List viewWorld;
  late WorldSphere viewSphere;
  final _viewSphere = WorldSphere();

  /// The box a camera's view test takes for the agent: the union of its
  /// meshes' boxes (SliceAssets.unionBox), else [meshBox].
  late List<double> viewBox;

  /// The agent's placement ([_AgentKeys._placed]) [sphere] and
  /// [viewSphere] were placed at.
  int _placedAt = -1;

  MeshBatch get batch => mesh.batches[batchIndex];
  MaterialSlot get slot => material.slots[0]!;

  /// `Material - Blend Mode` (0 opaque, 3 alpha test, …), or a legacy
  /// material's blend key on the agent (T3Material.legacyBlend).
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
  /// `Render Force As Alpha` (program_choice.dart drawsTranslucent).
  late final bool translucent = drawsTranslucent(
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
      (_agent.doubleSided[material] ??= keyBool(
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

  /// The light groups the agent casts shadows in (lightGroupMask).
  int get groupMask => _agent.groupMask;

  /// Whether the agent casts env-light shadows ([castsEnvShadow]), read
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
  CinRig? cinRig;

  /// The draw's row id in a pass of rows (RowSet): one per kept draw.
  late final int rowId = _nextRowId++;

  /// Whether a camera's view test may drop the draw (`Render Cull`).
  bool get viewCulled => _agent.cull;

  /// The frame [skinEntry] was registered in, and the entry
  /// (mesh_skinning.dart): every pass's draw of a skinned batch asks for it.
  Object? skinFrame, skinEntry;
}

/// What a draw reads of its agent's keys, kept while they hold
/// (agentMemo).
class _AgentKeys {
  /// The frame [_frameState] was read in (mesh_draw_kept.dart _agentFrame).
  Object? _frameOf;
  _AgentFrame? _frameState;

  /// The world and view matrices the agent's draws were last placed by,
  /// and a count of its moves: a kept draw places its spheres again only
  /// when its count is behind (meshDrawsOf).
  Float32List? _placedWorld, _placedView;
  int _placed = 0;

  /// The mesh list [_union] (SliceAssets.unionBox) was made for.
  List<String>? _unionOf;
  List<double>? _union;

  _AgentKeys(this._a);

  /// The agent as of the frame that last found these keys holding.
  SceneAgent _a;

  /// Every key read through [_read], with its value as read
  /// ([_agentKeysIn] keeps these keys while all of them read the same).
  final _reads = <String, Object?>{};

  /// The agent's key [k], recorded: everything here, and every draw value
  /// kept with these keys, reads the agent's keys through this.
  Object? _read(String k) {
    final v = _a.keys(k);
    if (!_reads.containsKey(k)) _reads[k] = _snap(v);
    if (_values == 0) _structReads.add(k);
    return v;
  }

  /// The keys read outside a value scope ([_values] zero): what the agent's
  /// draws, programs and states were made from. A change in any other read
  /// (a material's value, the object's) refreshes these keys in place
  /// ([_refresh]) instead of making them anew.
  final _structReads = <String>{};
  int _values = 0;

  /// Whether agent [a]'s keys read now as every recorded read did.
  bool _holds(SceneAgent a) => _readsHold(_reads, a);

  late final Object? rig = _read('Render CinLight Rig');
  late final Map<String, LightmapEntry> lightmaps = _lightmaps(_read);

  /// Keys the draws read only a class of (the constant alpha: unset, below
  /// 1, or not; the scale's sign: mirrored or not): a change in one that
  /// keeps every class read refreshes these keys in place ([_refresh],
  /// [_classesHold]; perf: a fading or pulsing mesh's draws were all made
  /// anew each frame).
  final _classKeys = <String>{};
  bool _alphaRead = false, _mirroredRead = false;

  late final int _alphaClass = () {
    _alphaRead = true;
    _classKeys.add('Render Constant Alpha');
    _values++;
    final c = _alphaClassOf(_read('Render Constant Alpha'));
    _values--;
    return c;
  }();

  /// Whether every class read holds on [a]'s keys.
  bool _classesHold(SceneAgent a) =>
      (!_alphaRead ||
          _alphaClassOf(a.keys('Render Constant Alpha')) == _alphaClass) &&
      (!_mirroredRead || _mirrored(a.keys) == mirrored);

  late final bool constantAlpha = _alphaClass != 0;
  late final bool forceAlpha = keyBool(_read, 'Render Force As Alpha', false);
  late final bool castsEnvShadow =
      _read('Render EnvLight Shadow Cast Enable') != false;
  late final bool depthTest = _read('Render Depth Test') != false;
  late final bool mirrored = () {
    _mirroredRead = true;
    _classKeys
      ..add('Render Global Scale')
      ..add('Render Axis Scale');
    _values++;
    final m = _mirrored(_read);
    _values--;
    return m;
  }();

  /// `Render Cull`: off, a camera's view keeps every batch (the title
  /// shot's logo turns it off with its 1.8 scale).
  late final bool cull = _read('Render Cull') != false;

  /// The render object's materials are forced to alpha: its constant alpha
  /// is set and below 1 (times a second factor the port takes as 1).
  /// [formats/s2/materials.md "Blend classes"] [INF the second factor]
  late final bool alphaForced = _alphaClass == 1;
  late final int? group = lightGroup(
    keyEnum(_read, 'Render EnvLight Group', 0),
  );
  late final int groupMask = lightGroupMask(group, switch (_read(
    'Render EnvLight Shadow Cast Groups',
  )) {
    {'mFlags': final num n} => n.toInt(),
    final num n => n.toInt(),
    _ => 0,
  });
  final _hidden = KeptMap<String, bool>();

  /// Whether a material of the agent's meshes casts ([_materialCasts]),
  /// set by the first frame that reads it.
  bool? materialCasts;

  /// `Mesh <stem> - Visible` is off.
  /// Read as a value: it only picks which meshes' draws the agent gives,
  /// so a change refreshes the keys in place, dropping these answers
  /// ([_refresh]; perf: a lip-synced mouth toggling made every draw of
  /// the character anew).
  bool hidden(String stem) => _hidden[stem] ??= _readHidden(stem);

  bool _readHidden(String stem) {
    _values++;
    final v = _read(_visibleKey[stem] ??= 'Mesh $stem - Visible') == false;
    _values--;
    return v;
  }

  late final int layer =
      keyFloat(_read, 'Render Layer', 0).toInt().clamp(-0x8000, 0x7fff) +
      0x8000;
  late final bool isStatic = _read('Render Static') == true;

  /// BufferObject's key inputs (the world matrices are the frame's).
  /// Its object block's inputs, read in a value scope.
  ObjectInputs get objectInputs {
    var o = _objectInputs;
    if (o == null) {
      _values++;
      try {
        o = _objectInputs = ObjectInputs.fromKeys(_read);
      } finally {
        _values--;
      }
    }
    return o;
  }

  ObjectInputs? _objectInputs;

  /// Each mesh's batches of a kind (default, shadow) as [_collect] keeps
  /// them: what they read of the slice and of these keys only.
  final _batches = [<String, _MeshBatches?>{}, <String, _MeshBatches?>{}];

  /// Per material of the agent's meshes (by identity: the slice assets
  /// keep one per mesh and material index): its buffers and its texture
  /// inputs, which read only the material's chain and these keys.
  final materials = Map<T3Material, MaterialBuffers>.identity();
  final materialTextures =
      Map<T3Material, Map<String, (TextureRef, SamplerState?)>>.identity();

  /// Each material's own key reads ([_newMaterial]): a material whose
  /// reads hold carries over to the agent's next keys ([_inherit]).
  final materialReads = Map<T3Material, Map<String, Object?>>.identity();

  /// The materials whose values changed in place ([_refresh]): their kept
  /// draws bind their blocks by role (mesh_draw_kept.dart).
  final animatedMaterials = KeptSet<T3Material>.identity();

  /// [materialTextures] under texture swaps, while the swaps are the same
  /// object at the same version.
  Map<T3Material, Map<String, (TextureRef, SamplerState?)>> swappedTextures(
    TextureSwaps s,
  ) {
    if (!identical(s, _swapsOf) || s.version != _swapsVersion) {
      _swapsOf = s;
      _swapsVersion = s.version;
      _swapped.clear();
    }
    return _swapped;
  }

  final _swapped =
      Map<T3Material, Map<String, (TextureRef, SamplerState?)>>.identity();
  TextureSwaps? _swapsOf;
  int _swapsVersion = -1;

  /// BufferInstance per mesh stem.
  final instances = <String, Uint8List>{};

  /// The agent's rows by pass slot (agentRows).
  final _rows = <String, _AgentRows?>{};

  /// Each material's blend mode, the mode it takes its passes by and
  /// `Material - Double Sided`.
  final blendModes = Map<T3Material, int>.identity();
  final passBlendModes = Map<T3Material, int>.identity();
  final doubleSided = Map<T3Material, bool>.identity();
}

/// One mesh's batches of a kind on an agent, as its draws take them: the
/// streams, batch spheres, box and lightmap entry, then per batch its
/// index, its place among its kind, material and chain, or the warning it
/// gives instead.
class _MeshBatches {
  _MeshBatches(this.mesh, this.spheres, this.box, this.lightmap, this.batches);
  final MeshStreams mesh;
  final List<BoundingSphere> spheres;
  final List<double> box;
  final LightmapEntry? lightmap;
  final List<_Batch> batches;

  /// The draws kept from frame to frame, by pass slot and batch index
  /// (meshDrawPlan's `keep`).
  final kept = <String, List<_Kept?>>{};

  /// The batches' mesh draws, by batch index, kept while the agent's keys
  /// hold (meshDrawsOf).
  late final List<MeshDraw?> draws = List.filled(mesh.batches.length, null);
}

typedef _Batch = ({
  int index,
  int kind,
  T3Material? material,
  KeyValue? chain,
  String? warning,
});

_MeshBatches? _meshBatches(
  SliceAssets assets,
  SceneAgent a,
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
bool _mirrored(KeyValue keys) {
  final g = keyFloat(keys, 'Render Global Scale', 1);
  final a = keyVector(keys, 'Render Axis Scale', const [1, 1, 1]);
  final x = ucrt.r32(g * a[0]), y = ucrt.r32(g * a[1]);
  final z = ucrt.r32(g * a[2]);
  return ucrt.r32(ucrt.r32(y * x) * z) < 0;
}

final _draws = Expando<Map<bool, List<MeshDraw>>>('s2 mesh draws');

int _nextRowId = 0;

_AgentKeys _agentKeys(BuildFrame f, SceneAgent a) =>
    _agentKeysIn(f.memory.agentMemo[_meshDrawsSlot] ??= {}, a);

const _meshDrawsSlot = 'mesh draws';

/// Whether agent [a]'s mesh [stem] is hidden (`Mesh <stem> - Visible`
/// off), read once while its keys hold.
bool meshHidden(BuildFrame f, SceneAgent a, String stem) =>
    a.keysVersion == null
    ? a.keys('Mesh $stem - Visible') == false
    : _agentKeys(f, a).hidden(stem);

/// Every mesh batch of the frame's visible agents, default batches or
/// [shadow] batches, in agent then mesh then batch order, before any view
/// culls them. An agent draws while `Runtime: Visible` holds and a mesh
/// while its `Mesh <stem> - Visible` is not false; a frame of
/// [BuildFrame.everyAgent] takes them all.
List<MeshDraw> meshDraws(BuildFrame f, {bool shadow = false}) =>
    (_draws[f] ??= {})[shadow] ??= _keptDraws(
      f,
      (shadow ? 1 : 0) | (f.everyAgent ? 2 : 0),
      _gather(f, f.source.agents, shadow),
    );

/// [meshDraws] of [agents] only (a scene's warm-up lists a few agents at
/// a time).
List<MeshDraw> meshDrawsOf(
  BuildFrame f,
  Iterable<SceneAgent> agents,
  bool shadow,
) => _gather(f, agents, shadow).toList();

/// [meshDrawsOf]'s draws in [_gathered], valid until the next call.
List<MeshDraw> _gather(BuildFrame f, Iterable<SceneAgent> agents, bool shadow) {
  final assets = f.builder.assets;
  // Gathered in a kept list, then copied once at its length: the frame's
  // draws are its own list (consumers keep it), and a list grown from empty
  // made every size up to it (perf).
  final out = _gathered..clear();
  final caches = _cachesOf(f);
  final rigs = caches.rigs;
  if (!identical(rigs._f, f)) rigs.begin(f);
  final every = f.everyAgent;
  final memo = f.memory.agentMemo[_meshDrawsSlot] ??= {};
  for (final a in agents) {
    if ((!a.visible && !every) || a.meshes.isEmpty) continue;
    final keys = _agentKeysIn(memo, a);
    keys.materialCasts ??= _materialCasts(assets, a, keys);
    final rig = rigs.rigOf(keys.rig);
    final byStem = keys._batches[shadow ? 1 : 0];
    // Into scratch: the draws take the agent's kept copy below.
    final viewWorld = viewWorldOf(a, _viewScratch);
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
    final meshes = a.meshes;
    for (var si = 0; si < meshes.length; si++) {
      final stem = meshes[si];
      if (keys.hidden(stem) && !every) continue;
      final mb = byStem.containsKey(stem)
          ? byStem[stem]
          : byStem[stem] = _meshBatches(assets, a, keys, stem, shadow);
      if (mb == null) continue;
      final lm = mb.lightmap;
      final batches = mb.batches;
      for (var bi = 0; bi < batches.length; bi++) {
        final b = batches[bi];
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
            (MeshDraw._(
              a,
              stem,
              mb.mesh,
              b.index,
              b.kind,
              b.material!,
              b.chain!,
              lm,
              lm == null ? null : _atlas(f, lm.page),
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
        if (d._placedAt != keys._placed || had == null) {
          placeSphere(d.sphere, mb.spheres[b.index], a.world);
          d
            ..viewSphere = identical(viewWorld, a.world)
                ? d.sphere
                : placeSphere(d._viewSphere, mb.spheres[b.index], viewWorld)
            .._placedAt = keys._placed;
        }
        d.viewWorld = identical(viewWorld, a.world)
            ? viewWorld
            : keys._placedView!;
        out.add(d);
      }
    }
  }
  return out;
}

final _viewScratch = Float32List(16);

/// [meshDrawsOf]'s draws while gathered.
final _gathered = KeptList<MeshDraw>();

/// [now] copied into [into] (made when null or of another length).
Float32List _copyOf(Float32List? into, Float32List now) =>
    (into != null && into.length == now.length ? into : Float32List(now.length))
      ..setAll(0, now);

/// What a frame computes once per agent, mesh or light group and shares
/// among its draws.
/// What the mesh passes keep for one view's frame, kept per memory and
/// view and emptied when a frame starts with it (perf: a set of maps per
/// view a frame, a record per cinematic-light lookup and a role map per
/// light group).
class _FrameCaches {
  /// The frame object and memory frame these hold for.
  BuildFrame? owner;
  int frame = -1;

  final objects = KeptMap<String, Uint8List>();

  /// The agents whose BufferObject was made anew this frame over one they
  /// had, and their blocks by role (mesh_draw_kept.dart).
  final moved = KeptSet<String>();
  final objectRoles = KeptMap<String, Uint8List>();
  final cin = KeptMap<String, Uint8List>();

  /// BufferLightCin by rig, then shadow rows (both by identity): the rig's
  /// members'. The inner maps kept per rig.
  final cinByRig = KeptMap<CinRig, KeptMap<List<double>, Uint8List>>.identity();
  final _cinRows = KeptMap<CinRig, KeptMap<List<double>, Uint8List>>.identity();

  /// Light blocks by group × 8 + variant.
  final lights = KeptMap<int, Map<String, Uint8List>>();

  /// Each rig's BufferLightCin without its shadow rows, by rig.
  final cinBases = KeptMap<CinRig, Uint8List>.identity();

  /// The same blocks by role, for the kept draws (mesh_draw_kept.dart).
  final cinRoles = KeptMap<String, Uint8List>();

  /// The light blocks' roles by group × 8 + variant: given this frame's
  /// bytes once a frame ([lightRolesGiven]), the role map kept.
  final lightRoles = <int, _LightRoles>{};
  final lightRolesGiven = KeptSet<int>();

  /// The frame's rigs by the Symbol an agent names (mesh_draw_rigs.dart),
  /// for both collections.
  final rigs = _RigFinder();

  /// BufferLightEnvData_High: the same for every light group and variant.
  Uint8List? envDataHigh;

  KeptMap<List<double>, Uint8List> cinRowsOf(CinRig rig) => cinByRig[rig] ??=
      (_cinRows[rig] ??= KeptMap<List<double>, Uint8List>.identity())..clear();

  void reset() {
    objects.clear();
    moved.clear();
    objectRoles.clear();
    cin.clear();
    cinByRig.clear();
    lights.clear();
    cinBases.clear();
    cinRoles.clear();
    lightRolesGiven.clear();
    envDataHigh = null;
    rigs._f = null;
  }
}

/// A view's light-block roles of one group and variant: the roles and the
/// map of their blocks the kept draws bind, made once.
final class _LightRoles {
  final roles = <String, FrameRole>{};
  final blocks = <String, Uint8List>{};
}

_FrameCaches _cachesOf(BuildFrame f) =>
    (f.meshCaches ??= _keptCaches(f)) as _FrameCaches;

// The miss path apart: once per view a frame.
_FrameCaches _keptCaches(BuildFrame f) {
  final bySource = _keptByMemory[f.memory] ??=
      HashMap<FrameSource, _FrameCaches>.identity();
  final c = bySource[f.source];
  // Another frame object of the view in the same frame (a warm-up's, a
  // potential draws' frame) takes caches of its own.
  if (c != null && c.frame == f.memory.frame && !identical(c.owner, f)) {
    return _FrameCaches()
      ..owner = f
      ..frame = f.memory.frame;
  }
  final k = c ?? (bySource[f.source] = _FrameCaches());
  return k
    ..reset()
    ..owner = f
    ..frame = f.memory.frame;
}

final _keptByMemory = Expando<Map<FrameSource, _FrameCaches>>(
  'mesh frame caches',
);

/// BufferObject of [d]'s agent (formats/s2/shaders.md "BufferObject").
Uint8List drawObjectBlock(BuildFrame f, MeshDraw d) =>
    _cachesOf(f).objects[d.agent.name] ??= _objectBlock(f, d);

/// [d]'s agent's BufferObject, the last frame's block again while its
/// inputs hold (the same object inputs, world and last world, bit for bit):
/// an agent that does not move keeps one block, which the plan codec and
/// the runner send and upload once.
Uint8List _objectBlock(BuildFrame f, MeshDraw d) {
  final a = d.agent;
  final inputs = d._agent.objectInputs;
  final prev = f.memory.lastWorld(a);
  final st = f.memory.objectStates[a.name] ??= AgentObjectState();
  final had = st.bytes;
  if (had != null &&
      identical(st.inputs, inputs) &&
      _sameBits(st.world, a.world) &&
      (prev == null ? !st.hasPrev : st.hasPrev && _sameBits(st.prev, prev))) {
    return had;
  }
  // Filled in scratch, into the agent's ring (a block of its own when a
  // second change comes in one frame, or without slots).
  final scratch = ConstantBlock.scratch(f.index.members[3]!);
  bufferObjectInto(scratch, a.world, inputs, prevWorld: prev);
  final frame = f.context.slots?.frame;
  final bytes =
      (frame == null ? null : st.ring.give(scratch, frame, overwrite: false)) ??
      Uint8List.fromList(scratch.bytes);
  if (had != null) _cachesOf(f).moved.add(a.name);
  st
    ..inputs = inputs
    ..hasPrev = prev != null
    ..bytes = bytes
    ..version += 1;
  st.world.setAll(0, a.world);
  if (prev != null) st.prev.setAll(0, prev);
  return bytes;
}

/// [drawObjectBlock]'s version for [d]'s agent: moves with every change of
/// its bytes (compare it, not the bytes' identity).
int drawObjectVersion(BuildFrame f, MeshDraw d) {
  drawObjectBlock(f, d);
  return f.memory.objectStates[d.agent.name]!.version;
}

/// Whether [a] holds [b]'s floats bit for bit (signs of zero included).
bool _sameStems(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

bool _sameBits(Float32List? a, Float32List b) => sameFloat32Bits(a, b);

/// BufferInstance of [d]'s mesh on its agent: its mesh and lightmap entry
/// only, so kept with the agent's keys.
Uint8List drawInstanceBlock(BuildFrame f, MeshDraw d) =>
    d._agent.instances[d.stem] ??= bufferInstance(
      f.index.members[4]!,
      d.mesh,
      lightmap: d.lightmap,
    );

/// [d]'s material parameter buffers and texture files, kept with the
/// agent's keys (they read nothing else that changes).
MaterialBuffers drawMaterial(BuildFrame f, MeshDraw d) =>
    d._agent.materials[d.material] ??= _newMaterial(d._agent, d);

/// The light environment's dynamic bits for an agent of light [group]:
/// environment lighting and, when the group has one, the key light (the
/// shadow bit drops in the program lookup) for groups 0–7, the groups with
/// slot masks and key lights; none above them (`obj_skydomeSoluna`, group
/// 16, draws unlit) [ORACLE2 ep201 Treasure Room Intro] [INF], nor without
/// a group (eLightEnvGroup_None, formats/s2/lighting.md "Light groups").
int drawLightBits(BuildFrame f, int? group, {CinRig? rig}) {
  // A cinematic rig lights the agent instead, keeping the environment's
  // lights only at a positive `CinRig - Intensity EnvLight`. [ORACLE2 ep201
  // Treasure Room Intro, first choice] [INF]
  final cin = rig == null ? 0 : cinLighting;
  if (rig != null && rig.envIntensity <= 0) return cin;
  if (group == null || group >= keyLightGroups) return cin;
  // A view without any light or key light (a UI scene's: its light blocks
  // are empty) draws unlit. [ORACLE2 ep201 Treasure Room Intro, first
  // choice: the UI views' programs] [INF]
  if (f.lights.records.isEmpty && f.lights.keyLights.isEmpty) return cin;
  final key = f.lights.keyOf[0][group];
  return cin | envLighting | (key >= 0 ? envKeyLight | envKeyLightShadow : 0);
}

/// The program [d] draws with in a material pass of [passType], with the
/// pass's own dynamic bits [passBits]; the program of its draw kept in
/// pass slot [keep] (meshDrawPlan) when that draw asked the same.
ProgramChoice? drawProgram(
  BuildFrame f,
  MeshDraw d, {
  required int passType,
  int passBits = 0,
  String? keep,
  bool needs = false,
}) {
  final had = keep == null ? null : d._batches.kept[keep]?[d.batchIndex];
  // A kept draw whose agent's frame is last frame's asks as it did
  // (meshDrawPlan's shortcut): its requests are not read again.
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
(int, int, int) _requests(BuildFrame f, MeshDraw d, int passBits) => (
  // Without the HBAO passes nothing writes their target, so meshes ask for
  // no HBAO. [INF]
  staticRequest(
    skinned: d.skinned,
    lightmapped: d.lightmap != null,
    hbao: hbaoOn(f),
  ),
  dynamicRequest(
    lightBits: drawLightBits(f, d.group, rig: d.cinRig),
    passBits: passBits,
    blendMode: d.blendMode,
    translucent: d.translucent,
  ),
  d.passBlendMode,
);

ProgramChoice? _program(
  BuildFrame f,
  MeshDraw d,
  int passType,
  int staticRequest,
  int dynamicRequest,
  int blendMode,
) {
  // Per material slot and key chain (the slice's cached material keeps
  // both from frame to frame).
  final allowed = (_allowed[d.chain] ??= {})[d.slot] ??= materialAllowedDynamic(
    d.slot,
    lightModel: keyEnum(d.chain, 'Material - Light Model', 3),
    rimEnabled: keyBool(d.chain, 'Material - Light Rim Enable', false),
  );
  // The choice is a function of these and the material slot, which the
  // slice's cached material keeps from frame to frame.
  final key = (passType, staticRequest, dynamicRequest, blendMode, allowed);
  final memo = _choices[d.slot] ??= {};
  if (memo.containsKey(key)) return memo[key];
  return memo[key] = chooseProgram(
    f.index,
    d.slot,
    passType,
    staticRequest: staticRequest,
    dynamicRequest: dynamicRequest,
    blendMode: blendMode,
    allowedDynamic: allowed,
  );
}

final _allowed = Expando<Map<MaterialSlot, int>>('s2 allowed bits');
final _choices = Expando<Map<(int, int, int, int, int), ProgramChoice?>>(
  's2 program choices',
);

final _meshBatchBlocks = Expando<Map<int, Uint8List>>('s2 mesh batch blocks');

/// A constant buffer's member table by its block name.
/// The light blocks of a draw without a light group (meshDrawPlan): zeros
/// of each block's size.
final _unbound = Uint8List(0);
final _zeros = <int, Uint8List>{};

Map<String, BufferMember> _members(ShaderIndex index, String name) =>
    index.members[bufferIds[name]] ??
    (throw StateError('no members for $name'));

/// [d]'s material inputs by shader name (`Sampler_sMaterialInput<i>`),
/// each the texture its agent's [swaps] draw in place of the input's own.
Map<String, (TextureRef, SamplerState?)> _materialTextures(
  BuildFrame f,
  MeshDraw d, [
  TextureSwaps? swaps,
]) => {
  for (final MapEntry(key: i, value: file) in drawMaterial(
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
bool _swapHidden(T3Material m, TextureSwaps swaps) {
  for (final t in m.slots[0]!.textures) {
    if (t.file case final file? when swaps.hidden(_stem(file))) return true;
  }
  return false;
}

/// A slice texture with the sampler its sampler state asks for, kept: both
/// come from the slice's texture file only.
(TextureRef, SamplerState?) _file(BuildFrame f, String stem, int aniso) =>
    ((_files[f.builder.assets] ??= {})[aniso] ??= {})[stem] ??= _newFile(
      f,
      stem,
      aniso,
    );

// The miss path in a function of its own: an inline closure capturing
// locals gives the caller a context on every call, hits included (perf).
(TextureRef, SamplerState?) _newFile(BuildFrame f, String stem, int aniso) {
  final info = f.builder.assets.texture(stem);
  return (
    FileTexture(stem, srgb: info?.srgb ?? false),
    textureSampler(info?.samplerState ?? 0x11, anisotropy: aniso),
  );
}

final _files = Expando<Map<int, Map<String, (TextureRef, SamplerState?)>>>(
  's2 file textures',
);

/// Each shader's texture bindings: name and sampler register (null: none)
/// of every bound texture it declares, in its bindings' order.
List<(String, int?)> textureBindings(
  ShaderRecord shader,
) => _bindings[shader] ??= [
  for (final b in (shader.json['bindings'] as List? ?? const []).cast<Map>())
    if (b['size'] == 0 &&
        shader.textures.any((t) => t.name == b['name'] as String))
      (b['name'] as String, b['sampler'] is int ? b['sampler'] as int : null),
];

final _bindings = Expando<List<(String, int?)>>('s2 texture bindings');

/// Adds a shadow pass's caster draws to [pass]: [d]raws (meshDraws, the
/// default batches for a local light's map, the shadow batches for the
/// cascades) that reach inside the view's six [planes], through
/// [meshDrawPlan] with material pass type [passType] (2, the shadow map),
/// the pass's own dynamic bits ([passBits]: MESH_SHADOW_CASCADE,
/// VAR_CAMERA_CLIP_PLANES), the view's [blocks] (its BufferCamera,
/// BufferShadow) and [textures], [viewport], [instances] and an indirect
/// argument range per draw ([indirect], given the draw's index among the
/// added ones). Casters keep agent, mesh and batch order until the exe's
/// sort key is traced (mesh_order.dart).
void addCasterDraws(
  BuildFrame f,
  RenderPassPlan pass,
  List<MeshDraw> draws, {
  required List<double> planes,
  int passType = 2,
  int passBits = 0,
  Map<String, Uint8List> blocks = const {},
  Map<String, (TextureRef, SamplerState?)> textures = const {},
  List<double>? viewport,
  int instances = 1,
  BufferRef? Function(MeshDraw d, int index)? indirect,
}) {
  var k = 0;
  for (final d in draws) {
    if (d.translucent || !meshDrawInView(d, planes)) continue;
    final draw = meshDrawPlan(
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

/// `Mesh <stem> - Visible` by stem, made once (perf: a string per hidden
/// read after a refresh).
final _visibleKey = <String, String>{};
