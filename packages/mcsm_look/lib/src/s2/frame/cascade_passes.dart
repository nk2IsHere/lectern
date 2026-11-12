import 'dart:typed_data';

import 'package:mcsm_math/ucrt.dart' as ucrt;

import '../camera_buffer.dart';
import '../constant_block.dart';
import '../frame_plan.dart';
import '../light_env_buffers.dart';
import '../light_env_model.dart';
import '../program_choice.dart';
import '../shader_index.dart';
import '../shadow_buffers.dart';
import '../simple_buffers.dart';
import 'frame_builder.dart';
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
void s2AddCascades(S2Frame f) {
  final cells = s2ShadowCells(f);
  final key = cells.keyLight;
  if (key == null || cells.cascades.isEmpty) return;
  _cascadeSet(f, key, cells.keyDirection!, cells.cascades);
}

void _cascadeSet(
  S2Frame f,
  S2EnvLight light,
  List<double> dir,
  List<S2AtlasCell> cells,
) {
  final c = f.context;
  final count = cells.length;
  final lambda = s2CascadeSets[light.shadowQuality].$2;
  final layers = [for (final cell in cells) cell.layer];
  // The main pass's key-light block takes the cascades' atlas layers; the
  // matrices stay unfitted, the GPU fit's buffer holds them.
  f.keyShadow = S2KeyShadow(
    matrices: f.keyShadow.matrices.take(count).toList(),
    viewports: f.keyShadow.viewports.take(count).toList(),
    layers: layers,
    fadeDistance: f.keyShadow.fadeDistance,
    maxDistance: f.keyShadow.maxDistance,
    distanceUnit: f.keyShadow.distanceUnit,
  );
  final scene = s2ShadowScene(f);
  final view = _cascadeView(f, light, dir, scene, count, lambda);
  final camera = f.camera;
  c
    ..buffer(_cascades, (count * 13 + 1) * 16)
    ..buffer(_blurArgs, count * 24 * 4);
  const cascadesTex = S2BufferTextureRef(
    S2BufferRef(_cascades, format: 'R32G32B32A32_FLOAT'),
  );
  f.shadowCascades = cascadesTex;
  // The scene's `LightEnv Shadow Auto Depth Bounds` picks the fit: on, the
  // depth reduction's range (CS_ShadowCascades_Auto); off, the camera's and
  // the view's bounds alone (CS_ShadowCascades_Manual), so the cascades hold
  // still as the view moves. [formats/s2/lighting.md "The key light's
  // cascades"]
  final auto = s2Bool(
    f.source.sceneKeys,
    'LightEnv Shadow Auto Depth Bounds',
    true,
  );
  final fit = c.programOrNull(
    auto ? 'CS_ShadowCascades_Auto' : 'CS_ShadowCascades_Manual',
  );
  if (fit == null) return;
  c.dispatch(
    'cascadeFit',
    fit,
    [count, 1, 1],
    S2Resources(
      blocks: {'BufferCamera': camera, 'BufferShadow': view},
      textures: {
        if (auto)
          'sBufferDepthRange': S2BufferTextureRef(
            S2BufferRef(S2Targets.depthRange, format: 'R32G32B32A32_FLOAT'),
          ),
      },
      storage: {
        'u0': const S2BufferRef(_cascades, format: 'R32G32B32A32_FLOAT'),
        'u1': const S2BufferRef(_blurArgs, format: 'R32_UINT'),
      },
    ),
  );
  // With rows every caster is a row of the cascade pass (_cascadeRows):
  // none is culled or dispatched for here.
  final casters = f.builder.rows
      ? const <S2ShadowCaster>[]
      : scene.cascadeCasters;
  final cull = c.programOrNull('CS_CullShadowCasters');
  if (cull == null) return;
  final shader = cull.passes[0].compute!;
  final kept = f.memory.passMemo['cascadeCull'] ??= <_KeptCull?>[];
  kept as List<_KeptCull?>;
  for (final (k, cs) in casters.indexed) {
    final first = cs.draws.first;
    final object = s2DrawObjectBlock(f, first);
    final bounds = s2MeshBounds(cs);
    if (kept.length <= k) kept.add(null);
    // A caster set of the same agent, mesh batches and BufferObject in the
    // same place as last frame dispatches the same: its dispatch is kept,
    // so the plan codec and the runner take it as before.
    final had = kept[k];
    if (had != null &&
        identical(had.object, object) &&
        identical(had.bounds, bounds) &&
        identical(had.plan.shader, shader) &&
        had.count == cs.draws.length &&
        had.agent == first.agent.name) {
      c
        ..buffer(had.args, had.count * 20)
        ..buffer(had.start, had.count * 4)
        ..passes.add(had.plan);
      continue;
    }
    final args = 'casterArgs$k', start = 'casterStart$k';
    c
      ..buffer(args, cs.draws.length * 20)
      ..buffer(start, cs.draws.length * 4)
      ..dispatch(
        'cascadeCull ${first.agent.name}',
        cull,
        [cs.draws.length, 1, 1],
        S2Resources(
          blocks: {'BufferObject': object},
          textures: {
            'sBufferIndirectArgs': cascadesTex,
            'sBufferMeshBounds': S2BufferTexture(bounds, 'R32G32B32A32_UINT'),
          },
          storage: {
            'u0': S2BufferRef(args, format: 'R32_UINT'),
            'u1': S2BufferRef(start, format: 'R32_UINT'),
          },
        ),
      );
    kept[k] = _KeptCull(
      first.agent.name,
      object,
      bounds,
      cs.draws.length,
      args,
      start,
      c.passes.last as S2DispatchPlan,
    );
  }
  _casterPass(f, casters, count, cascadesTex);
  _blurs(f, layers, cascadesTex);
  for (final layer in layers) {
    s2AtlasMips(f, layer, const [s2WholeLayer]);
  }
}

/// The cascade view's BufferShadow: the frame's camera, the light's view
/// from a camera at the scene's centre moved back along the light by 0.7 of
/// the scene box's diagonal, the scene box, the light's softness, the set's
/// lambda and count, the camera's clip range as the depth range, and the
/// cascade side. [formats/s2/frame.md]
Uint8List _cascadeView(
  S2Frame f,
  S2EnvLight light,
  List<double> dir,
  S2ShadowSceneBounds scene,
  int count,
  double lambda,
) {
  final lo = scene.min, hi = scene.max;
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
  final cam = f.view;
  final near = _f(cam.near), far = _f(cam.far);
  final (minDepth, maxDepth) = _depthRange(f, near, far);
  return buildS2BufferShadow(
    S2ShadowView.cascades(
      cameraView: s2ViewMatrix(cam.rotation, cam.position),
      cameraFar: far,
      lightView: s2ViewMatrix(light.rotation, pos),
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
(double, double) _depthRange(S2Frame f, double near, double far) {
  final keys = f.source.sceneKeys;
  final lo = _f(s2Float(keys, 'LightEnv Shadow Min Distance', 0));
  final hi = _f(s2Float(keys, 'LightEnv Shadow Max Distance', 0));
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
  S2Frame f,
  List<S2ShadowCaster> casters,
  int count,
  S2TextureRef cascadesTex,
) {
  final c = f.context;
  final map = c.target(
    'cascadeMap',
    S2TargetSpec(_cascadeSide * count, _cascadeSide, 'D16', samples: 2),
  );
  final pass = c.renderPass(
    'cascadeShadows',
    const [],
    depth: S2Attachment(map, clearDepth: 1, clearStencil: 0),
  );
  for (final (k, cs) in casters.indexed) {
    for (var b = cs.draws.length - 1; b >= 0; b--) {
      final d = cs.draws[b];
      final draw = s2MeshDrawPlan(
        f,
        d,
        passType: 2,
        passBits: s2MeshShadowCascade,
        textures: _casterTextures(k, cascadesTex),
        viewport: [0, 0, (_cascadeSide * count).toDouble(), 1024, 0, 1],
        indirect: S2BufferRef('casterArgs$k', offset: b * 20, size: 20),
        keep: 'cascades',
      );
      if (draw != null) pass.draws.add(draw);
    }
  }
  if (f.builder.rows) {
    _cascadeRows(f, pass, count, cascadesTex, s2ShadowScene(f).cascadeCasters);
  }
}

/// The unskinned casters as the cascade pass's rows (the own-renderer
/// design, R0d): every one drawn for every cascade the GPU's culling gives
/// it (the exe's caster test and the builder's reach, s2CasterReach), so
/// none is culled, grouped or dispatched for here; each row carries its
/// mesh's bounding sphere and box, the set the light's rotation rows, the
/// view's rectangle and the cascades' row count.
void _cascadeRows(
  S2Frame f,
  S2RenderPassPlan pass,
  int count,
  S2TextureRef cascadesTex,
  List<S2ShadowCaster> skinned,
) {
  final textures = _rowTextures[cascadesTex] ??= {
    'sBufferShadowCascades': (cascadesTex, null),
  };
  final viewport = <double>[
    0,
    0,
    (_cascadeSide * count).toDouble(),
    1024,
    0,
    1,
  ];
  S2DrawPlan? Function(S2MeshDraw) plan(String keep) =>
      (d) => s2MeshDrawPlan(
        f,
        d,
        passType: 2,
        passBits: s2MeshShadowCascade,
        textures: textures,
        viewport: viewport,
        keep: keep,
      );
  final ids = <int>[], plans = <S2DrawPlan>[], drawn = <S2MeshDraw>[];
  // Each agent's casters together, kept per agent (s2AgentRows): the
  // unskinned ones, then the skinned ones the reach kept on the CPU
  // (shadow_casters.dart: they pose only when they may cast), in a slot of
  // their own (an agent may have both).
  for (final (keep, draws) in [
    ('cascadeRows', s2CascadeRowDraws(f)),
    ('cascadeSkinned', [for (final cs in skinned) ...cs.draws]),
  ]) {
    final made = plan(keep);
    var run = <S2MeshDraw>[];
    void flush() {
      if (run.isEmpty) return;
      s2AgentRows(f, run, keep, made, ids, plans, drawn);
      run = [];
    }

    for (final d in draws) {
      if (run.isNotEmpty && !identical(run.first.agent, d.agent)) flush();
      run.add(d);
    }
    flush();
  }
  final bounds = Float32List(drawn.length * 10);
  for (var i = 0; i < drawn.length; i++) {
    final m = drawn[i].mesh;
    // The exe's caster test takes the mesh's sphere, none as zeros
    // (s2MeshBounds).
    bounds.setAll(i * 10, m.boundingSphere ?? const [0.0, 0.0, 0.0, 0.0]);
    bounds.setAll(i * 10 + 4, m.boundingBox!);
  }
  final (rot, rect) = s2CasterReach(f);
  pass.rows = S2RowSet(
    ids,
    plans,
    bounds: bounds,
    params: Float32List.fromList([
      rot[0], rot[4], rot[8], 0, //
      rot[1], rot[5], rot[9], 0,
      ...rect,
      (count * 13 + 1).toDouble(), 0, 0, 0,
    ]),
  );
}

final _rowTextures =
    <S2TextureRef, Map<String, (S2TextureRef, S2SamplerState?)>>{};

/// Caster set [k]'s textures: the cascades and its start instances, one
/// map per set for every frame, so its draws can be kept.
Map<String, (S2TextureRef, S2SamplerState?)> _casterTextures(
  int k,
  S2TextureRef cascadesTex,
) {
  while (_casterMaps.length <= k) {
    _casterMaps.add({
      'sBufferShadowCascades': (cascadesTex, null),
      'sBufferStartInstance': (
        S2BufferTextureRef(
          S2BufferRef('casterStart${_casterMaps.length}', format: 'R32_UINT'),
        ),
        null,
      ),
    });
  }
  return _casterMaps[k];
}

final _casterMaps = <Map<String, (S2TextureRef, S2SamplerState?)>>[];

/// Per cascade, the four moment blurs' horizontal and vertical passes, each
/// dispatched from the arguments the fit wrote (zero groups but for the
/// blur the cascade's filter width picks): horizontal from the cascade map
/// into a temporary, vertical into the cascade's atlas layer (an array
/// view from that layer). [ORACLE2 ep201 Treasure Room
/// Intro, eids 1806–1961] [formats/s2/frame.md]
void _blurs(S2Frame f, List<int> layers, S2TextureRef cascadesTex) {
  final c = f.context;
  final temp = c.target(
    'cascadeMomentTemp',
    const S2TargetSpec(
      _cascadeSide,
      _cascadeSide,
      'R16G16B16A16_UNORM',
      storage: true,
    ),
  );
  final progs = [
    for (var k = 1; k <= 4; k++)
      for (final v in const [false, true])
        c.programOrNull('CS_EnvLightMakeEVSM_Blur${k}_${v ? 'V' : 'H'}', [
          if (v) 'POST_TEXTURE_ARRAY',
          'POST_SHADOW_SDSM',
        ]),
  ];
  for (final (cascade, layer) in layers.indexed) {
    // The vertical pass writes the cascade's atlas layer by sIndex; the
    // copy offset is its column of the cascade map. [formats/s2/frame.md]
    final simple = buildS2BufferSimple(
      S2SimpleParams(index: layer, copyOffset: [cascade * _cascadeSide, 0]),
      f.index.members[11]!,
    ).bytes;
    for (final (j, prog) in progs.indexed) {
      if (prog == null) continue;
      final vertical = j.isOdd;
      c.dispatch(
        'cascadeBlur C$cascade ${j ~/ 2 + 1}${vertical ? 'V' : 'H'}',
        prog,
        const [0, 0, 0],
        S2Resources(
          blocks: _declared(f.index, prog, {
            'BufferCamera': f.camera,
            'BufferSimple': simple,
          }),
          textures: {
            'Sampler_sPostInput0': S2TargetTexture(
              vertical ? temp : 'cascadeMap',
            ),
            'sBufferShadowCascades': cascadesTex,
          },
          storage: {
            'u0': vertical
                ? S2ImageRef(S2Targets.shadowAtlas, layer: layer)
                : S2ImageRef(temp),
          },
        ),
        indirect: S2BufferRef(
          _blurArgs,
          offset: (cascade * 24 + j * 3) * 4,
          size: 12,
        ),
      );
    }
  }
}

Map<String, Uint8List> _declared(
  S2ShaderIndex index,
  S2Program prog,
  Map<String, Uint8List> offered,
) => {
  for (final b in index.shaders[prog.passes[0].compute!]!.blocks)
    b.name: ?offered[b.name],
};

/// A caster set's cull dispatch with what it was made from.
final class _KeptCull {
  _KeptCull(
    this.agent,
    this.object,
    this.bounds,
    this.count,
    this.args,
    this.start,
    this.plan,
  );
  final String agent;
  final Uint8List object, bounds;
  final int count;
  final String args, start;
  final S2DispatchPlan plan;
}
