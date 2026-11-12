import 'dart:typed_data';

import '../frame_plan.dart';
import '../light_env.dart';
import '../program_choice.dart';
import 'frame_builder.dart';
import 'frame_source.dart';
import 'frame_targets.dart';
import 'local_shadow_passes.dart';
import 'mesh_draws.dart';
import 'mesh_order.dart';
import 'mesh_skinning.dart';
import 'particle_draws.dart';

/// CS_ApplySkinning for every skinned mesh the frame's passes draw, first
/// in the frame (mesh_skinning.dart).
void s2AddSkinning(S2Frame f) => s2MarkSkinning(f);

/// The camera's six frustum planes (s2FrustumPlanes of BufferCamera's
/// sViewProjectionMatrix, its first 16 floats).
List<double> _cameraPlanes(S2Frame f) =>
    _planes[f] ??= s2FrustumPlanes(Float32List.sublistView(f.camera, 0, 64));

final _planes = Expando<List<double>>('s2 camera planes');

/// The opaque batches in the camera's view, culled once a frame for the
/// G-buffer and the main pass.
List<S2MeshDraw> _opaque(S2Frame f) => _opaques[f] ??= [
  for (final d in s2MeshDraws(f))
    if (!d.translucent && s2MeshDrawInCameraView(d, _cameraPlanes(f))) d,
];

final _opaques = Expando<List<S2MeshDraw>>('s2 opaque draws');

/// The G-buffer's stencil test: every drawn pixel takes the draw's
/// reference in its low seven bits. [ORACLE2 ep201 recap, cs_Enter_16
/// 49.277 s, passes 17 and 19: always, replace, compare mask 0, write mask
/// 0x7f]
const s2GBufferStencil = S2Stencil(
  passOp: 'replace',
  readMask: 0,
  writeMask: 0x7f,
);

/// The G-buffer pass (SceneGBuffer, material pass type 5): the opaque
/// batches' normals and motion into the G-buffer and their depth, cleared
/// to 0 (reversed depth), stencil 3 where a batch lit by a key light or a
/// cinematic rig drew and 1 elsewhere (the sky dome and the glass block,
/// environment-lit without a key light), which the depth reduction reads.
/// [ORACLE2 ep201 Treasure Room Intro, first choice] [INF]
void s2AddGBuffer(S2Frame f) {
  final pass = f.context.renderPass(
    'gbuffer',
    [
      const S2Attachment(S2Targets.gbuffer, clear: [0, 0, 0, 0]),
    ],
    depth: const S2Attachment(S2Targets.depth, clearDepth: 0, clearStencil: 0),
  );
  S2DrawPlan? plan(S2MeshDraw d) => s2MeshDrawPlan(
    f,
    d,
    passType: 5,
    keep: 'gbuffer',
    stencil: s2GBufferStencil,
    stencilRef:
        s2DrawLightBits(f, d.group, rig: d.cinRig) &
                (s2EnvKeyLight | s2CinLighting) !=
            0
        ? 3
        : 1,
  );
  if (!f.builder.rows) {
    for (final d in s2SortOpaque(f, _opaque(f))) {
      if (plan(d) case final draw?) pass.draws.add(draw);
    }
    return;
  }
  // Rows: every unskinned opaque batch, unculled and in collection order;
  // the skinned ones (their streams the frame's skinning output) and those
  // of agents that turn culling off stay culled and ordered draws.
  final ids = <int>[], rows = <S2DrawPlan>[];
  final records = <S2MeshDraw>[];
  // Each agent's row draws together (s2MeshDraws comes in agent runs), for
  // s2AgentRows to keep as a whole.
  var run = <S2MeshDraw>[];
  void flush() {
    if (run.isEmpty) return;
    s2AgentRows(f, run, 'gbuffer', plan, ids, rows);
    run = [];
  }

  for (final d in s2MeshDraws(f)) {
    if (d.translucent) continue;
    if (d.skinned || !d.viewCulled) {
      if (s2MeshDrawInCameraView(d, _cameraPlanes(f))) records.add(d);
      continue;
    }
    if (run.isNotEmpty && !identical(run.first.agent, d.agent)) flush();
    run.add(d);
  }
  flush();
  for (final d in s2SortOpaque(f, records)) {
    if (plan(d) case final draw?) pass.draws.add(draw);
  }
  pass.rows = S2RowSet(ids, rows);
}

/// The main pass (Mesh programs, material pass type 0): the opaque batches
/// lit with an equal depth test against the G-buffer's depth, then the
/// translucent ones blended, into the HDR target and the glow mask
/// ([S2Frame.glowMask]), both cleared: the capture's glow mask after the pass
/// is black wherever no glowing draw wrote, and opaque draws write it with
/// mask 0, so the exe clears it first. [ORACLE2 ep201 Treasure Room Intro]
void s2AddMainPass(S2Frame f) {
  final pass = f.context.renderPass('main', [
    const S2Attachment(S2Targets.hdr, clear: [0, 0, 0, 0]),
    S2Attachment(f.glowMask, clear: const [0, 0, 0, 0]),
  ], depth: const S2Attachment(S2Targets.depth));
  final blended = [
    for (final d in s2MeshDraws(f))
      if (d.translucent && s2MeshDrawInCameraView(d, _cameraPlanes(f))) d,
  ];
  final particles = s2ParticleDraws(f);
  String program(S2MeshDraw d) =>
      s2DrawProgram(
        f,
        d,
        passType: 0,
        keep: 'main',
      )?.program?.passes.first.pixel ??
      '';
  for (final d in s2SortMain(f, _opaque(f), program)) {
    final draw = s2MeshDrawPlan(f, d, passType: 0, keep: 'main');
    if (draw != null) pass.draws.add(draw);
  }
  // The blended list: meshes and particle buckets sorted together.
  final translucent = particles.isEmpty
      ? s2SortTranslucent(f, blended)
      : s2SortBlendedWith(f, blended, particles);
  for (final d in translucent) {
    final draw = d is S2MeshDraw
        ? s2MeshDrawPlan(f, d, passType: 0, keep: 'main')
        : d as S2DrawPlan;
    if (draw != null) pass.draws.add(draw);
  }
  // Next frame's sPrevWorldMatrix: this frame's world of every drawn agent,
  // kept after its draws as the exe's render object keeps it
  // (formats/s2/shaders.md "BufferObject").
  S2SceneAgent? last;
  for (final d in s2MeshDraws(f)) {
    // Once per agent: its draws come together.
    if (identical(d.agent, last)) continue;
    last = d.agent;
    f.memory.keepWorld(d.agent);
  }
}

/// The draws [agents]' batches could make in this view's mesh passes, unculled
/// and whatever the lights: the G-buffer and main pass, a local light's
/// map, a rig's shadow and the cascades. Their programs, meshes and
/// textures are what a later frame of the scene may need first (a cut, an
/// agent turning into view), for the runner to make ready ahead. Meant for
/// a frame of its own: the draws register skinned buffers on its context.
/// The draws carry no constant blocks: the runner makes ready what a draw
/// needs ahead, and the blocks are a frame's (s2MeshDrawPlan's `needs`).
List<S2DrawPlan> s2PotentialDraws(S2Frame f, Set<String> agents) =>
    s2PotentialDrawsOf(
      f,
      [
        for (final d in s2MeshDraws(f))
          if (agents.contains(d.agent.name)) d,
      ],
      [
        for (final d in s2MeshDraws(f, shadow: true))
          if (agents.contains(d.agent.name)) d,
      ],
    );

/// [s2PotentialDraws] of the mesh [draws] and shadow-batch [shadows].
List<S2DrawPlan> s2PotentialDrawsOf(
  S2Frame f,
  List<S2MeshDraw> draws,
  List<S2MeshDraw> shadows,
) {
  final out = <S2DrawPlan>[];
  void add(int passType, S2MeshDraw d, [int passBits = 0]) {
    final p = s2MeshDrawPlan(
      f,
      d,
      passType: passType,
      passBits: passBits,
      needs: true,
    );
    if (p != null) out.add(p);
  }

  for (final d in draws) {
    if (!d.translucent) add(5, d);
    add(0, d);
    add(2, d, s2LocalShadowClipPlanes);
    if (d.cinRig != null && !d.translucent) add(1, d);
  }
  for (final d in shadows) {
    add(2, d, s2MeshShadowCascade);
  }
  return out;
}
