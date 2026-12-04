import 'dart:typed_data';

import 'package:mcsm_math/ucrt.dart' as ucrt;
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:prismarine_kept/prismarine_kept.dart';

import '../buffers/camera_buffer.dart';
import '../buffers/light_env_buffers.dart';
import '../buffers/shadow_buffers.dart';
import '../buffers/simple_buffers.dart';
import '../constant_block.dart';
import '../lighting/light_env_model.dart';
import '../materials/program_choice.dart';
import '../shader_index.dart';
import 'effect_passes.dart';
import 'frame_targets.dart';
import 'mesh_draws.dart';
import 'shadow_atlas.dart';
import 'shadow_casters.dart';
import 'shadow_cells.dart';
import 'shadow_mips.dart';

double _f(double x) => ucrt.r32(x);

/// One cascade's side in the cascade map and the moment atlas.
const _cascadeSide = 1024;

/// Frame buffers the cascade group writes: the cascades (a header row and
/// 13 rows per cascade: matrices, viewport, frustum planes), the moment
/// blurs' dispatch arguments (8 dispatches × 3 uints per cascade).
const _cascades = 'shadowCascades', _blurArgs = 'cascadeBlurArgs';

/// The key light's shadow cascades (formats/s2/lighting.md "The key light's
/// cascades"): CS_ShadowCascades_Auto (or _Manual) fits the cascades to the
/// view's depth range on the GPU, CS_CullShadowCasters gives each caster batch its
/// cascades as an indirect draw, the casters draw instanced into the
/// cascade map, CS_EnvLightMakeEVSM_Blur*'s indirect pairs (only the one
/// the fit picks has groups) turn each cascade into moments in its atlas
/// layer, and MakeMipLevel_Array builds the layers' mips.
void addCascades(BuildFrame f) {
  final cells = shadowCells(f);
  final key = cells.keyLight;
  if (key == null || cells.cascades.isEmpty) return;
  _cascadeSet(f, key, cells.keyDirection!, cells.cascades);
}

/// The scene's `LightEnv Shadow Auto Depth Bounds` picks the fit: on, the
/// depth reduction's range (CS_ShadowCascades_Auto); off, the camera's and
/// the view's bounds alone (CS_ShadowCascades_Manual), so the cascades hold
/// still as the view moves. [formats/s2/lighting.md "The key light's
/// cascades"]
bool _autoFit(BuildFrame f) =>
    keyBool(f.source.sceneKeys, 'LightEnv Shadow Auto Depth Bounds', true);

/// CS_ShadowCascades_Auto and CS_ShadowCascades_Manual as the app's kernel.
String _fitKernel(bool auto) => auto ? _fitAutoKernel : _fitManualKernel;

final _fitAutoKernel = programFormId('compute/shadow_cascades.comp', const []),
    _fitManualKernel = programFormId('compute/shadow_cascades.comp', const [
      ('MANUAL', 1),
    ]);

/// CS_CullShadowCasters as the app's kernel.
const _cullKernel = 'compute/cull_shadow_casters.comp';

/// The compute shaders a scene's frames pick by its keys for their
/// dispatches (the cascades' fit), for the runner to make ready before its
/// first frame (SceneWarm): every other compute program a frame dispatches
/// is the same in every scene, and made by the first frames shown. Both
/// fits, whatever [f]'s keys say: a listing ahead of the open reads the
/// slice's keys, which the game's setup may turn (Beacon Town's first frame
/// after the open loaded CS_ShadowCascades_Manual in its record, 28 ms on
/// Vulkan), and the second is one small program.
// alloc-cold: once per scene listing.
List<String> sceneComputes(BuildFrame f) => [
  for (final auto in const [true, false]) _fitKernel(auto),
];

void _cascadeSet(
  BuildFrame f,
  EnvLight light,
  List<double> dir,
  List<AtlasCell> cells,
) {
  final c = f.context;
  final count = cells.length;
  final lambda = cascadeSets[light.shadowQuality].$2;
  final layers = _layers..clear();
  for (final cell in cells) {
    layers.add(cell.layer);
  }
  // The main pass's key-light block takes the cascades' atlas layers; the
  // matrices stay unfitted, the GPU fit's buffer holds them.
  f.keyShadow = _keyShadowOf(f.keyShadow, count, layers);
  final scene = shadowScene(f);
  final view = _cascadeView(f, light, dir, scene, count, lambda);
  final camera = f.camera;
  c
    ..buffer(_cascades, (count * 13 + 1) * 16)
    ..buffer(_blurArgs, count * 24 * 4);
  const cascadesTex = BufferTextureRef(
    BufferRef(_cascades, format: 'R32G32B32A32_FLOAT'),
  );
  f.shadowCascades = cascadesTex;
  final auto = _autoFit(f);
  // From kept maps, made into a dispatch only when it changed
  // (dispatchFrom).
  c.dispatchFromOf(
    'cascadeFit',
    _fitKernel(auto),
    _fitGroups..[0] = count,
    blocks: _fitBlocks
      ..['BufferCamera'] = camera
      ..['BufferShadow'] = view,
    textures: auto ? _fitAuto : const {},
    storage: _fitStorage,
  );
  // With rows the unskinned casters are rows of the cascade pass
  // (_cascadeRows) and only the skinned ones are culled and dispatched for
  // here (shadowScene keeps those alone then).
  final casters = scene.cascadeCasters;
  const shader = _cullKernel;
  final kept = f.memory.passMemo['cascadeCull'] ??= <_KeptCull?>[];
  kept as List<_KeptCull?>;
  for (var ci = 0; ci < casters.length; ci++) {
    final cs = casters[ci], k = cs.slot;
    final first = cs.draws.first;
    final object = drawObjectBlock(f, first);
    final objectVersion = drawObjectVersion(f, first);
    final bounds = meshBounds(cs);
    while (kept.length <= k) {
      kept.add(null);
    }
    // A caster set of the same agent, mesh batches and BufferObject in the
    // same place as last frame dispatches the same: its dispatch is kept,
    // so the plan codec and the runner take it as before.
    final had = kept[k];
    final same =
        had != null &&
        identical(had.bounds, bounds) &&
        identical(had.plan.shader, shader) &&
        had.count == cs.draws.length &&
        had.agent == first.agent.name;
    // A set whose BufferObject moved binds it by its slot's role from then
    // on, so its dispatch stays the same object while the agent moves
    // (perf: a moving agent's casters' culls were new each frame).
    if (same && (had.roles || had.objectVersion == objectVersion)) {
      if (had.roles) c.role(_cullRole(k), object);
      c
        ..buffer(had.args, had.count * 20)
        ..buffer(had.start, had.count * 4)
        ..passes.add(had.plan);
      continue;
    }
    final roles = same;
    final args = 'casterArgs$k', start = 'casterStart$k';
    c
      ..buffer(args, cs.draws.length * 20)
      ..buffer(start, cs.draws.length * 4)
      ..dispatchOf(
        'cascadeCull ${first.agent.name}',
        shader,
        [cs.draws.length, 1, 1],
        StageResources(
          blocks: {
            'BufferObject': roles ? c.role(_cullRole(k), object) : object,
          },
          textures: {
            'sBufferIndirectArgs': cascadesTex,
            'sBufferMeshBounds': BufferTexture(bounds, 'R32G32B32A32_UINT'),
          },
          storage: {
            'u0': BufferRef(args, format: 'R32_UINT'),
            'u1': BufferRef(start, format: 'R32_UINT'),
          },
        ),
        keep: false,
      );
    kept[k] = _KeptCull(
      first.agent.name,
      objectVersion,
      bounds,
      cs.draws.length,
      args,
      start,
      c.passes.last as DispatchPlan,
      roles: roles,
    );
  }
  _casterPass(f, casters, count, cascadesTex);
  _blurs(f, layers, cascadesTex);
  for (final layer in layers) {
    atlasMips(f, layer, const [wholeLayer]);
  }
}

final _layers = KeptList<int>();
final _fitGroups = [0, 1, 1];
final _fitBlocks = <String, Uint8List>{};
const _fitAuto = <String, TextureRef>{
  'sBufferDepthRange': BufferTextureRef(
    BufferRef(TargetNames.depthRange, format: 'R32G32B32A32_FLOAT'),
  ),
};
const _fitStorage = <String, StorageRef>{
  'u0': BufferRef(_cascades, format: 'R32G32B32A32_FLOAT'),
  'u1': BufferRef(_blurArgs, format: 'R32_UINT'),
};

/// The cascade view's BufferShadow: the frame's camera, the light's view
/// from a camera at the scene's centre moved back along the light by 0.7 of
/// the scene box's diagonal, the scene box, the light's softness, the set's
/// lambda and count, the camera's clip range as the depth range, and the
/// cascade side. [formats/s2/frame.md]
Uint8List _cascadeView(
  BuildFrame f,
  EnvLight light,
  List<double> dir,
  ShadowSceneBounds scene,
  int count,
  double lambda,
) {
  final lo = scene.min, hi = scene.max;
  final cam = f.view;
  final near = _f(cam.near), far = _f(cam.far);
  final (minDepth, maxDepth) = _depthRange(f, near, far);
  // Last frame's block while what it is made of holds (perf: the lists,
  // two view matrices, a shadow view and a block a frame).
  final now = _viewNow;
  for (var j = 0; j < 3; j++) {
    now
      ..[j] = lo[j]
      ..[3 + j] = hi[j]
      ..[6 + j] = dir[j]
      ..[9 + j] = cam.position[j];
  }
  for (var j = 0; j < 4; j++) {
    now
      ..[12 + j] = light.rotation[j]
      ..[16 + j] = cam.rotation[j];
  }
  now
    ..[20] = far
    ..[21] = minDepth
    ..[22] = maxDepth
    ..[23] = light.shadowSoftness
    ..[24] = lambda
    ..[25] = count.toDouble();
  final same =
      _viewBytes != null &&
      identical(_viewIndex, f.index) &&
      _sameBits(_viewAt, now);
  if (same) return _viewBytes!;
  _viewAt.setAll(0, now);
  _viewIndex = f.index;
  return _viewBytes = _newCascadeView(
    f,
    light,
    dir,
    scene,
    count,
    lambda,
    far,
    minDepth,
    maxDepth,
  );
}

final _viewAt = Float64List(26), _viewNow = Float64List(26);

/// The same values, bit for bit.
bool _sameBits(Float64List a, Float64List b) {
  for (var i = 0; i < a.length; i++) {
    final x = a[i], y = b[i];
    if (x != y || x.isNegative != y.isNegative) return false;
  }
  return true;
}

Uint8List? _viewBytes;
Object? _viewIndex;

Uint8List _newCascadeView(
  BuildFrame f,
  EnvLight light,
  List<double> dir,
  ShadowSceneBounds scene,
  int count,
  double lambda,
  double far,
  double minDepth,
  double maxDepth,
) {
  final lo = scene.min, hi = scene.max;
  final cam = f.view;
  final half = _f(0.5);
  final centre = [for (var i = 0; i < 3; i++) _f(_f(lo[i] + hi[i]) * half)];
  final d = [for (var i = 0; i < 3; i++) _f(hi[i] - lo[i])];
  final diag = _f(
    ucrt.sqrtf(_f(_f(_f(d[0] * d[0]) + _f(d[1] * d[1])) + _f(d[2] * d[2]))),
  );
  final back = ucrt.f32FromBits(0x3f333333); // 0.7
  final pos = [
    for (var i = 0; i < 3; i++) _f(centre[i] - _f(_f(diag * dir[i]) * back)),
  ];
  return buildBufferShadow(
    ShadowView.cascades(
      cameraView: viewMatrix(cam.rotation, cam.position),
      cameraFar: far,
      lightView: viewMatrix(light.rotation, pos),
      sceneMin: lo,
      sceneMax: hi,
      softness: light.shadowSoftness,
      splitLambda: lambda,
      cascadeCount: count,
      minDepth: minDepth,
      maxDepth: maxDepth,
      resolution: _cascadeSide,
    ),
    f.index.members[9]!,
  ).bytes;
}

/// The cascades' depth range: the camera's clip planes, narrowed by the
/// scene's `LightEnv Shadow Min Distance` and `… Max Distance` when they
/// are set, each kept 0.01 inside the other end. [formats/s2/frame.md]
(double, double) _depthRange(BuildFrame f, double near, double far) {
  final keys = f.source.sceneKeys;
  final lo = _f(keyFloat(keys, 'LightEnv Shadow Min Distance', 0));
  final hi = _f(keyFloat(keys, 'LightEnv Shadow Max Distance', 0));
  final eps = ucrt.f32FromBits(0x3c23d70a); // 0.01
  var a = near, b = far;
  if (lo > 0) {
    final top = _f(far - eps);
    final m = _f(lo - near) >= 0 ? lo : near;
    a = _f(m - top) >= 0 ? top : m;
  }
  if (hi > 0) {
    final bottom = _f(a + eps);
    final m = _f(hi - bottom) >= 0 ? hi : bottom;
    if (_f(m - far) < 0) b = m;
  }
  return (a, b);
}

/// The cascade map pass: every caster batch drawn indirect with the
/// instances (cascades) its cull gave, each instance in its cascade's
/// cell of the 2-sample map; a caster's batches draw last first.
/// [ORACLE2 ep201 Treasure Room Intro, pass 46]
void _casterPass(
  BuildFrame f,
  List<ShadowCaster> casters,
  int count,
  TextureRef cascadesTex,
) {
  final c = f.context;
  final map = c.target(
    'cascadeMap',
    TargetSpec(_cascadeSide * count, _cascadeSide, 'D16', samples: 2),
  );
  final pass = c.renderPass(
    'cascadeShadows',
    const [],
    depth: Attachment(map, clearDepth: 1, clearStencil: 0),
  );
  for (var ci = 0; ci < casters.length; ci++) {
    final cs = casters[ci], k = cs.slot;
    for (var b = cs.draws.length - 1; b >= 0; b--) {
      final d = cs.draws[b];
      final draw = meshDrawPlan(
        f,
        d,
        passType: 2,
        passBits: meshShadowCascade,
        textures: _casterTextures(k, cascadesTex),
        viewport: _viewportOf(count),
        indirect: _casterArgs(k, b),
        // Kept per place in the set: a mesh listed twice (a mouth) is one
        // draw at two places, which took one keep in turns (perf: two new
        // draws a frame).
        keep: _keepAt(b),
      );
      if (draw != null) pass.draws.add(draw);
    }
  }
  if (f.builder.rows) {
    _cascadeRows(f, pass, count, cascadesTex);
  }
}

/// The cascade map's viewport for [count] cascades, one list per count
/// (perf: a list per caster batch a frame; never written).
List<double> _viewportOf(int count) => _viewports[count] ??= List.unmodifiable(
  <double>[0, 0, (_cascadeSide * count).toDouble(), 1024, 0, 1],
);

final _viewports = <int, List<double>>{};

/// The cascade draws' keep name for place [b] in a caster set, made once.
String _keepAt(int b) {
  while (_keeps.length <= b) {
    _keeps.add(_keeps.isEmpty ? 'cascades' : 'cascades ${_keeps.length}');
  }
  return _keeps[b];
}

final _keeps = <String>[];

/// [from] cut to [count] cascades over [layers]: the last one made while
/// those hold (perf: four lists and a shadow a frame).
KeyShadow _keyShadowOf(KeyShadow from, int count, List<int> layers) {
  final had = _lastKeyShadow;
  if (had != null &&
      identical(from, _lastKeyShadowFrom) &&
      had.layers.length == layers.length) {
    var same = true;
    for (var i = 0; i < layers.length && same; i++) {
      same = had.layers[i] == layers[i];
    }
    if (same) return had;
  }
  _lastKeyShadowFrom = from;
  return _lastKeyShadow = KeyShadow(
    matrices: from.matrices.take(count).toList(),
    viewports: from.viewports.take(count).toList(),
    layers: List.of(layers, growable: false),
    fadeDistance: from.fadeDistance,
    maxDistance: from.maxDistance,
    distanceUnit: from.distanceUnit,
  );
}

KeyShadow? _lastKeyShadow, _lastKeyShadowFrom;

/// Caster [k]'s batch [b]'s indirect arguments, made once.
BufferRef _casterArgs(int k, int b) {
  final byBatch = _casterArgRefs[k] ??= [];
  while (byBatch.length <= b) {
    byBatch.add(
      BufferRef('casterArgs$k', offset: byBatch.length * 20, size: 20),
    );
  }
  return byBatch[b];
}

final _casterArgRefs = <int, List<BufferRef>>{};

/// The unskinned casters as the cascade pass's rows (the own-renderer
/// design, R0d): every one drawn for every cascade the GPU's culling gives
/// it (the exe's caster test and the builder's reach, casterReach), so
/// none is culled, grouped or dispatched for here; each row carries its
/// mesh's bounding sphere and box, the set the light's rotation rows, the
/// view's rectangle and the cascades' row count.
void _cascadeRows(
  BuildFrame f,
  RenderPassPlan pass,
  int count,
  TextureRef cascadesTex,
) {
  // A row draws only in its pulled form (the runner drops one without), whose
  // cascade is the one its cluster word carries, not the batch's start
  // instance plus the instance (tools/mcsm cook pulled_program.dart
  // pulledBody), so no start instances are read.
  final textures = _rowTextures[cascadesTex] ??= {
    'sBufferShadowCascades': (cascadesTex, null),
    'sBufferStartInstance': textureNotRead,
  };
  final viewport = _viewportOf(count);
  DrawPlan? Function(MeshDraw) plan(String keep) =>
      (d) => meshDrawPlan(
        f,
        d,
        passType: 2,
        passBits: meshShadowCascade,
        textures: textures,
        viewport: viewport,
        keep: keep,
      );
  // Gathered in kept lists, the pass's copied once at their length.
  final ids = _cIds..clear(), plans = _cPlans..clear();
  final drawn = _cDrawn..clear();
  // Each agent's casters together, kept per agent (agentRows). The
  // skinned casters stay the exe's per-caster form: as rows their maps
  // differed from it (Jesse's close-up at 410 s of the playtest route, 13 %
  // of the picture), not yet traced.
  const keep = 'cascadeRows';
  final draws = cascadeRowDraws(f);
  final made = plan(keep);
  final run = _cRun..clear();
  // By index, each agent's run flushed in place (perf: a list and a record
  // per frame, an iterator and a closure).
  for (var i = 0; i < draws.length; i++) {
    final d = draws[i];
    if (run.isNotEmpty && !identical(run.first.agent, d.agent)) {
      agentRows(f, run, keep, made, ids, plans, drawn);
      run.clear();
    }
    run.add(d);
  }
  if (run.isNotEmpty) agentRows(f, run, keep, made, ids, plans, drawn);
  // Into scratch, kept by value (keptRowSet).
  final n = drawn.length * 10;
  var bounds = _cBounds;
  if (bounds.length != n) bounds = _cBounds = Float32List(n);
  for (var i = 0; i < drawn.length; i++) {
    final m = drawn[i].mesh;
    // The exe's caster test takes the mesh's sphere, none as zeros
    // (meshBounds).
    bounds.setAll(i * 10, m.boundingSphere ?? const [0.0, 0.0, 0.0, 0.0]);
    bounds.setAll(i * 10 + 4, m.boundingBox!);
  }
  final (rot, rect) = casterReach(f);
  var params = _cParams;
  if (params.length != 12 + rect.length) {
    params = _cParams = Float32List(12 + rect.length);
  }
  params
    ..[0] = rot[0]
    ..[1] = rot[4]
    ..[2] = rot[8]
    ..[3] = 0
    ..[4] = rot[1]
    ..[5] = rot[5]
    ..[6] = rot[9]
    ..[7] = 0;
  for (var i = 0; i < rect.length; i++) {
    params[8 + i] = rect[i];
  }
  final r = 8 + rect.length;
  params
    ..[r] = (count * 13 + 1).toDouble()
    ..[r + 1] = 0
    ..[r + 2] = 0
    ..[r + 3] = 0;
  pass.rows = keptRowSet(pass.name, ids, plans, bounds: bounds, params: params);
}

var _cBounds = Float32List(0), _cParams = Float32List(0);

final _rowTextures = <TextureRef, Map<String, (TextureRef, SamplerState?)>>{};

final _cIds = KeptList<int>();
final _cPlans = KeptList<DrawPlan>();
final _cDrawn = KeptList<MeshDraw>(), _cRun = KeptList<MeshDraw>();

/// Caster set [k]'s textures: the cascades and its start instances, one
/// map per set for every frame, so its draws can be kept.
Map<String, (TextureRef, SamplerState?)> _casterTextures(
  int k,
  TextureRef cascadesTex,
) {
  while (_casterMaps.length <= k) {
    _casterMaps.add({
      'sBufferShadowCascades': (cascadesTex, null),
      'sBufferStartInstance': (
        BufferTextureRef(
          BufferRef('casterStart${_casterMaps.length}', format: 'R32_UINT'),
        ),
        null,
      ),
    });
  }
  return _casterMaps[k];
}

final _casterMaps = <Map<String, (TextureRef, SamplerState?)>>[];

/// Per cascade, the four moment blurs' horizontal and vertical passes, each
/// dispatched from the arguments the fit wrote (zero groups but for the
/// blur the cascade's filter width picks): horizontal from the cascade map
/// into a temporary, vertical into the cascade's atlas layer (an array
/// view from that layer). [ORACLE2 ep201 Treasure Room
/// Intro, eids 1806–1961] [formats/s2/frame.md]
void _blurs(BuildFrame f, List<int> layers, TextureRef cascadesTex) {
  final c = f.context;
  final temp = c.target(
    'cascadeMomentTemp',
    const TargetSpec(
      _cascadeSide,
      _cascadeSide,
      'R16G16B16A16_UNORM',
      storage: true,
    ),
  );
  final progs = _blurProgs[f.index] ??= _newBlurProgs(f);
  for (var cascade = 0; cascade < layers.length; cascade++) {
    final layer = layers[cascade];
    // sIndex is the cascade, the copy offset its column of the cascade
    // map; the vertical pass writes the view of its atlas layer.
    // [formats/s2/lighting.md "The key light's cascades"]
    final simple = _blurSimple(f, cascade);
    for (var j = 0; j < progs.length; j++) {
      final prog = progs[j];
      if (prog == null) continue;
      // With the frame's keep, each dispatch's inputs are kept and only its
      // blocks refilled, and a dispatch made only when it changed
      // (dispatchFrom reads them; perf: 32 dispatches' maps, references,
      // names and plans a frame).
      if (c.screens != null) {
        final k = _blurKept[cascade * 8 + j];
        final kept = k != null && k.holds(temp, layer, cascadesTex, prog)
            ? k
            : _blurKept[cascade * 8 + j] = _BlurInputs(
                cascade,
                j,
                temp,
                layer,
                cascadesTex,
                prog,
              );
        _declaredInto(
          f.index,
          prog,
          f.camera,
          simple,
          kept.resources.blocks..clear(),
        );
        final r = kept.resources;
        c.dispatchFrom(
          kept.name,
          prog,
          const [0, 0, 0],
          blocks: r.blocks,
          textures: r.textures,
          storage: r.storage,
          indirect: kept.indirect,
        );
        continue;
      }
      final i = _BlurInputs(cascade, j, temp, layer, cascadesTex, prog);
      _declaredInto(f.index, prog, f.camera, simple, i.resources.blocks);
      c.dispatch(
        i.name,
        prog,
        const [0, 0, 0],
        i.resources,
        indirect: i.indirect,
      );
    }
  }
}

/// The blur programs by index: four widths, horizontal then vertical.
final _blurProgs = Expando<List<Program?>>('cascade blur programs');

List<Program?> _newBlurProgs(BuildFrame f) => [
  for (var k = 1; k <= 4; k++)
    for (final v in const [false, true])
      f.context.programOrNull('CS_EnvLightMakeEVSM_Blur${k}_${v ? 'V' : 'H'}', [
        if (v) 'POST_TEXTURE_ARRAY',
        'POST_SHADOW_SDSM',
      ]),
];

/// A cascade's BufferSimple, made once per member table and cascade: sIndex
/// is the cascade, whose row of the cascades buffer gives the blur its
/// width, and the vertical pass stores into the first layer of the view it
/// is given, the cascade's own atlas layer. The two differ when a local
/// light keeps a low layer from a shot without cascades; the layer as
/// sIndex would read another cascade's row, or past the last one a zero
/// width, whose blur weights divide by zero. [LOCAL dxbc_disasm.py,
/// CS_EnvLightMakeEVSM_Blur1_V POST_TEXTURE_ARRAY POST_SHADOW_SDSM, shader
/// 35254 of MC2_pc_Shaders_mem: `imad r1.x, cb[1][6].x, l(13), l(7)`,
/// `store_uav_typed u0, (xy, 0, 0)`]
Uint8List _blurSimple(BuildFrame f, int cascade) {
  final members = f.index.members[11]!;
  return (_simples[members] ??= {})[cascade] ??= buildBufferSimple(
    SimpleParams(index: cascade, copyOffset: [cascade * _cascadeSide, 0]),
    members,
  ).bytes;
}

final _simples = Expando<Map<int, Uint8List>>('cascade blur simple');

/// One blur dispatch's inputs but its blocks, kept while its target, layer,
/// cascade texture and program are the same.
final class _BlurInputs {
  _BlurInputs(
    int cascade,
    int j,
    this.temp,
    this.layer,
    this.cascadesTex,
    this.prog,
  ) : name = 'cascadeBlur C$cascade ${j ~/ 2 + 1}${j.isOdd ? 'V' : 'H'}',
      resources = StageResources(
        blocks: KeptMap<String, Uint8List>(),
        textures: {
          'Sampler_sPostInput0': TargetTexture(j.isOdd ? temp : 'cascadeMap'),
          'sBufferShadowCascades': cascadesTex,
        },
        storage: {
          'u0': j.isOdd
              ? ImageRef(TargetNames.shadowAtlas, layer: layer)
              : ImageRef(temp),
        },
      ),
      indirect = BufferRef(
        _blurArgs,
        offset: (cascade * 24 + j * 3) * 4,
        size: 12,
      );
  final String temp;
  final int layer;
  final TextureRef cascadesTex;
  final Program prog;
  final String name;
  final StageResources resources;
  final BufferRef indirect;

  bool holds(String t, int l, TextureRef tex, Program p) =>
      t == temp &&
      l == layer &&
      identical(tex, cascadesTex) &&
      identical(p, prog);
}

/// The [camera] and [simple] blocks [prog] declares, into [out].
void _declaredInto(
  ShaderIndex index,
  Program prog,
  Uint8List camera,
  Uint8List simple,
  Map<String, Uint8List> out,
) {
  final blocks = index.shaders[prog.passes[0].compute!]!.blocks;
  for (var i = 0; i < blocks.length; i++) {
    final name = blocks[i].name;
    if (name == 'BufferCamera') {
      out[name] = camera;
    } else if (name == 'BufferSimple') {
      out[name] = simple;
    }
  }
}

final _blurKept = <int, _BlurInputs>{};

/// A caster set's cull dispatch with what it was made from.
final class _KeptCull {
  _KeptCull(
    this.agent,
    this.objectVersion,
    this.bounds,
    this.count,
    this.args,
    this.start,
    this.plan, {
    this.roles = false,
  });
  final String agent;

  /// Its BufferObject's version ([drawObjectVersion]).
  final int objectVersion;
  final Uint8List bounds;
  final int count;
  final String args, start;
  final DispatchPlan plan;

  /// Whether [plan] binds BufferObject by its slot's role.
  final bool roles;
}

/// Cull slot [k]'s BufferObject role, made once.
FrameRole _cullRole(int k) {
  while (_cullRoles.length <= k) {
    _cullRoles.add(FrameRole('BufferObject cascadeCull ${_cullRoles.length}'));
  }
  return _cullRoles[k];
}

final _cullRoles = <FrameRole>[];
