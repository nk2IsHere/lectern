import 'dart:typed_data';

import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:prismarine_kept/prismarine_kept.dart';

import '../../frame/key_values.dart' show keySymName;
import '../../frame/scene_look.dart' show namesAgent;
import '../frame_source.dart';
import '../lighting/light_env.dart';
import '../materials/program_choice.dart';
import '../shader_index.dart' show programPixelName;
import 'effect_passes.dart';
import 'frame_targets.dart';
import 'local_shadow_passes.dart';
import 'mesh_draws.dart';
import 'mesh_order.dart';
import 'mesh_skinning.dart';
import 'particle_draws.dart';

/// CS_ApplySkinning for every skinned mesh the frame's passes draw, first
/// in the frame (mesh_skinning.dart).
void addSkinning(BuildFrame f) => markSkinning(f);

/// The camera's six frustum planes (frustumPlanes of BufferCamera's
/// sViewProjectionMatrix, its first 16 floats).
List<double> _cameraPlanes(BuildFrame f) =>
    _planes[f] ??= frustumPlanes(Float32List.sublistView(f.camera, 0, 64));

final _planes = Expando<List<double>>('s2 camera planes');

/// Whether the frame camera's `Exclude Agents` (`Set<Symbol>`) names agent
/// [a]: the exe leaves that agent's own render-list entry out of the
/// camera's views, not what hangs from it, and draws its shadow maps as
/// before (formats/telltale/visual/materials.md "Exclude Agents"), so its
/// batches leave the G-buffer, the main pass and the alpha meshes' depth.
/// [ORACLE2 ep204 Admin Cabin, cam_nav_cabin excludes
/// obj_cabinWindowsAdminCabinB: no draw of its 36 indices]
bool cameraExcludes(BuildFrame f, SceneAgent a) {
  // The camera's key once a frame: the draws of a pass each ask.
  if (!identical(f, _excludeFrame)) {
    _excludeFrame = f;
    _excludeKey = f.cameraState.keys('Exclude Agents');
  }
  final v = _excludeKey;
  if (v is! List || v.isEmpty) return false;
  final agents = f.source.agents;
  if (!identical(v, _excludeSet) || agents.length != _excludeCount) {
    // alloc: once per camera's set (the agents it names, resolved once)
    final names = <String>{};
    for (final e in v) {
      final n = keySymName(e);
      if (n == null) continue;
      for (var i = 0; i < agents.length; i++) {
        if (namesAgent(n, agents[i].name)) names.add(agents[i].name);
      }
    }
    _excludeSet = v;
    _excludeCount = agents.length;
    _excludeNames = names;
  }
  return _excludeNames.contains(a.name);
}

BuildFrame? _excludeFrame;
Object? _excludeKey;
Object? _excludeSet;
var _excludeCount = -1;
Set<String> _excludeNames = const {};

/// The opaque batches in the camera's view, culled once a frame for the
/// G-buffer and the main pass.
/// Gathered in scratch and kept per source by value (perf: a list a
/// frame, mostly the last one's draws).
List<MeshDraw> _opaque(BuildFrame f) => _opaques[f] ??= _opaqueOf(f);

List<MeshDraw> _opaqueOf(BuildFrame f) {
  final out = _gathered..clear();
  final draws = meshDraws(f), planes = _cameraPlanes(f);
  for (var i = 0; i < draws.length; i++) {
    final d = draws[i];
    if (!d.translucent &&
        !d.afterPost &&
        meshDrawInCameraView(d, planes) &&
        !cameraExcludes(f, d.agent)) {
      out.add(d);
    }
  }
  return _keptOpaque[f.source] = keptCopyOf(_keptOpaque[f.source], out);
}

final _opaques = Expando<List<MeshDraw>>('s2 opaque draws');
final _keptOpaque = Expando<List<MeshDraw>>('s2 kept opaque draws');
final _gathered = KeptList<MeshDraw>();

/// The G-buffer's stencil test: every drawn pixel takes the draw's
/// reference in its low seven bits. [ORACLE2 ep201 recap, cs_Enter_16
/// 49.277 s, passes 17 and 19: always, replace, compare mask 0, write mask
/// 0x7f]
const gBufferStencil = Stencil(passOp: 'replace', readMask: 0, writeMask: 0x7f);

/// The G-buffer pass (SceneGBuffer, material pass type 5): the opaque
/// batches' normals and motion into the G-buffer and their depth, cleared
/// to 0 (reversed depth), stencil 3 where a batch lit by a key light or a
/// cinematic rig drew and 1 elsewhere (the sky dome and the glass block,
/// environment-lit without a key light), which the depth reduction reads.
/// [ORACLE2 ep201 Treasure Room Intro, first choice] [INF]
void addGBuffer(BuildFrame f) {
  final pass = f.context.renderPass(
    'gbuffer',
    [
      const Attachment(TargetNames.gbuffer, clear: [0, 0, 0, 0]),
    ],
    depth: const Attachment(TargetNames.depth, clearDepth: 0, clearStencil: 0),
  );
  DrawPlan? plan(MeshDraw d) => meshDrawPlan(
    f,
    d,
    passType: 5,
    keep: 'gbuffer',
    stencil: gBufferStencil,
    stencilRef:
        drawLightBits(f, d.group, rig: d.cinRig) &
                (envKeyLight | cinLighting) !=
            0
        ? 3
        : 1,
  );
  if (!f.builder.rows) {
    for (final d in sortOpaque(f, _opaque(f))) {
      if (plan(d) case final draw?) pass.draws.add(draw);
    }
    addAlphaMeshDepth(f);
    return;
  }
  // Rows: every unskinned opaque batch, unculled and in collection order;
  // the skinned ones (their streams the frame's skinning output) and those
  // of agents that turn culling off stay culled and ordered draws.
  // Gathered in kept lists, the pass's copied once at their length
  // (agentRows copies a run it keeps; perf: a list per agent run and the
  // row lists grown from empty each frame).
  final ids = _gIds..clear(), rows = _gRows..clear();
  final records = _gRecords..clear();
  // Each agent's row draws together (meshDraws comes in agent runs), for
  // agentRows to keep as a whole.
  final run = _gRun..clear();
  void flush() {
    if (run.isEmpty) return;
    agentRows(f, run, 'gbuffer', plan, ids, rows);
    run.clear();
  }

  for (final d in meshDraws(f)) {
    if (d.translucent || d.afterPost || cameraExcludes(f, d.agent)) continue;
    if (d.skinned || !d.viewCulled) {
      if (meshDrawInCameraView(d, _cameraPlanes(f))) records.add(d);
      continue;
    }
    if (run.isNotEmpty && !identical(run.first.agent, d.agent)) flush();
    run.add(d);
  }
  flush();
  for (final d in sortOpaque(f, records)) {
    if (plan(d) case final draw?) pass.draws.add(draw);
  }
  pass.rows = keptRowSet('gbuffer', ids, rows);
  addAlphaMeshDepth(f);
}

/// The alpha meshes' linear depth (FX_NewDepthOfFieldPrepareAndMerge's
/// `sAlphaMeshLinearDepth`), or null when no agent of the frame writes it.
String? alphaMeshDepth(BuildFrame f) => _alphaDepth[f];

final _alphaDepth = Expando<String>('s2 alpha mesh depth');
const _alphaDepthTarget = 'alphaMeshDepth';
TargetSpec? _alphaSpec;
// alloc: once
final _alphaColors = List<Attachment>.unmodifiable([
  const Attachment(_alphaDepthTarget, clear: [0, 0, 0, 0]),
]);

/// The batches of agents with `Force Write Linear Depth` in the camera's
/// view (the Admin Cabin's window glass), drawn by their material's pass
/// type 7 (SceneForceLinearDepth) after the G-buffer into an RGBA8 target
/// cleared to zero, untested and unblended: each writes its linear depth
/// in two bytes, 255 and its texture's alpha, which the depth of field
/// takes for the depth of what shows through the glass, so the room behind
/// a window blurs by the glass's distance. [ORACLE2 ep204 Admin Cabin, the
/// nav view inside: pass 29 after the G-buffer, one draw of the windows,
/// texels (4, 204–212, 255, 49) over a target of zeros]
void addAlphaMeshDepth(BuildFrame f) {
  RenderPassPlan? pass;
  final draws = meshDraws(f), planes = _cameraPlanes(f);
  for (var i = 0; i < draws.length; i++) {
    final d = draws[i];
    if (d.afterPost ||
        !d.forcesLinearDepth ||
        !meshDrawInCameraView(d, planes) ||
        cameraExcludes(f, d.agent)) {
      continue;
    }
    if (pass == null) {
      final w = f.context.width, h = f.context.height;
      var spec = _alphaSpec;
      if (spec == null || spec.width != w || spec.height != h) {
        // alloc: a size the frame had not drawn at
        spec = _alphaSpec = TargetSpec(w, h, 'R8G8B8A8_UNORM');
      }
      _alphaDepth[f] = f.context.target(_alphaDepthTarget, spec);
      pass = f.context.renderPass('alphaMeshDepth', _alphaColors);
    }
    if (meshDrawPlan(f, d, passType: 7, keep: 'alphaMeshDepth')
        case final draw?) {
      pass.draws.add(draw);
    }
  }
}

final _gIds = KeptList<int>();
final _blended = KeptList<MeshDraw>();
final _mainColors = <String, List<Attachment>>{};
final _gRows = KeptList<DrawPlan>();
final _gRun = KeptList<MeshDraw>(), _gRecords = KeptList<MeshDraw>();

/// The main pass (Mesh programs, material pass type 0): the opaque batches
/// lit with an equal depth test against the G-buffer's depth, then the
/// translucent ones blended, into the HDR target and the glow mask
/// ([BuildFrame.glowMask]), both cleared: the capture's glow mask after the pass
/// is black wherever no glowing draw wrote, and opaque draws write it with
/// mask 0, so the exe clears it first. [ORACLE2 ep201 Treasure Room Intro]
void addMainPass(BuildFrame f) {
  final pass = f.context.renderPass(
    'main',
    _mainColors[f.glowMask] ??= List.unmodifiable([
      const Attachment(TargetNames.hdr, clear: [0, 0, 0, 0]),
      Attachment(f.glowMask, clear: const [0, 0, 0, 0]),
    ]),
    depth: const Attachment(TargetNames.depth),
  );
  // In scratch: the sort copies it (perf: a list a frame).
  final blended = _blended..clear();
  final all = meshDraws(f), planes = _cameraPlanes(f);
  for (var i = 0; i < all.length; i++) {
    final d = all[i];
    if (d.translucent &&
        !d.afterPost &&
        meshDrawInCameraView(d, planes) &&
        !cameraExcludes(f, d.agent)) {
      blended.add(d);
    }
  }
  final particles = particleDraws(f);
  String program(MeshDraw d) =>
      switch (drawProgram(f, d, passType: 0, keep: 'main')?.program?.key) {
        final k? => programPixelName(k),
        null => '',
      };
  if (f.builder.rows) {
    _mainRows(f, pass, program);
  } else {
    for (final d in sortMain(f, _opaque(f), program)) {
      final draw = meshDrawPlan(f, d, passType: 0, keep: 'main');
      if (draw != null) pass.draws.add(draw);
    }
  }
  // The blended list: meshes and particle buckets sorted together.
  final translucent = particles.isEmpty
      ? sortTranslucent(f, blended)
      : sortBlendedWith(f, blended, particles);
  for (final d in translucent) {
    final draw = switch (d) {
      MeshDraw() => meshDrawPlan(f, d, passType: 0, keep: 'main'),
      DepthPreDraw(:final draw) => _depthPreDraw(f, draw),
      _ => d as DrawPlan,
    };
    if (draw != null) pass.draws.add(draw);
  }
  // Next frame's sPrevWorldMatrix: this frame's world of every drawn agent,
  // kept after its draws as the exe's render object keeps it
  // (formats/s2/shaders.md "BufferObject").
  SceneAgent? last;
  for (final d in meshDraws(f)) {
    // Once per agent: its draws come together.
    if (identical(d.agent, last)) continue;
    last = d.agent;
    f.memory.keepWorld(d.agent);
  }
}

/// The main pass's opaque draws with rows. Every unskinned opaque batch is a
/// row, unculled and in the pass's opaque order ([sortMain] over all rows),
/// which is sorted again only when the rows are not last frame's. The
/// skinned batches and those of agents that turn culling off stay culled
/// and ordered draws.
void _mainRows(
  BuildFrame f,
  RenderPassPlan pass,
  String Function(MeshDraw) program,
) {
  _mainFrame = f;
  final ids = _mIds..clear(), rows = _mRows..clear();
  final drawn = _mDrawn..clear(), records = _mRecords..clear();
  // Each agent's row draws together (meshDraws comes in agent runs), for
  // agentRows to keep as a whole.
  final run = _mRun..clear();
  final draws = meshDraws(f), planes = _cameraPlanes(f);
  for (var i = 0; i < draws.length; i++) {
    final d = draws[i];
    if (d.translucent || d.afterPost || cameraExcludes(f, d.agent)) continue;
    if (d.skinned || !d.viewCulled) {
      if (meshDrawInCameraView(d, planes)) records.add(d);
      continue;
    }
    if (run.isNotEmpty && !identical(run.first.agent, d.agent)) {
      agentRows(f, run, 'main', _mainPlan, ids, rows, drawn);
      run.clear();
    }
    run.add(d);
  }
  if (run.isNotEmpty) agentRows(f, run, 'main', _mainPlan, ids, rows, drawn);
  run.clear();
  _mainRowOrder(f, ids, rows, drawn, program);
  for (final d in sortMain(f, records, program)) {
    if (_mainPlan(d) case final draw?) pass.draws.add(draw);
  }
  pass.rows = keptRowSet('main', _mOrderedIds, _mOrderedRows);
  _mainFrame = null;
}

BuildFrame? _mainFrame;

DrawPlan? _mainPlan(MeshDraw d) =>
    meshDrawPlan(_mainFrame!, d, passType: 0, keep: 'main');

/// Fills [_mOrderedIds] and [_mOrderedRows] with the rows [ids] and [rows]
/// of the draws [drawn] in the main pass's opaque order. The order of last
/// frame holds while the rows are last frame's.
void _mainRowOrder(
  BuildFrame f,
  List<int> ids,
  List<DrawPlan> rows,
  List<MeshDraw> drawn,
  String Function(MeshDraw) program,
) {
  final lastIds = _mLastIds, lastRows = _mLastRows;
  var same = lastIds.length == ids.length;
  for (var i = 0; same && i < ids.length; i++) {
    same = lastIds[i] == ids[i] && identical(lastRows[i], rows[i]);
  }
  if (same) return;
  lastIds
    ..clear()
    ..addAll(ids);
  lastRows
    ..clear()
    ..addAll(rows);
  final at = _mAt..clear();
  for (var i = 0; i < drawn.length; i++) {
    at[drawn[i]] = i;
  }
  final orderedIds = _mOrderedIds..clear();
  final orderedRows = _mOrderedRows..clear();
  for (final d in sortMain(f, drawn, program)) {
    final i = at[d]!;
    orderedIds.add(ids[i]);
    orderedRows.add(rows[i]);
  }
}

final _mIds = KeptList<int>(), _mLastIds = KeptList<int>();
final _mOrderedIds = KeptList<int>();
final _mRows = KeptList<DrawPlan>(), _mLastRows = KeptList<DrawPlan>();
final _mOrderedRows = KeptList<DrawPlan>();
final _mDrawn = KeptList<MeshDraw>(), _mRecords = KeptList<MeshDraw>();
final _mRun = KeptList<MeshDraw>();
final _mAt = KeptMap<MeshDraw, int>.identity();

/// `Render 3D Alpha`'s depth pre-draw of [d] (MeshDraw.predrawsDepth):
/// material pass type 1 (ScenePreZ), depth only; with [needs], what the
/// runner makes ready ahead (meshDrawPlan).
DrawPlan? _depthPreDraw(BuildFrame f, MeshDraw d, {bool needs = false}) =>
    meshDrawPlan(
      f,
      d,
      passType: 1,
      keep: needs ? null : 'mainDepth',
      needs: needs,
      state: depthPreDrawState(
        doubleSided: d.doubleSided,
        mirrored: d.mirrored,
        depthTest: d.depthTest,
      ),
    );

/// The draws [agents]' batches could make in this view's mesh passes, unculled
/// and whatever the lights: the G-buffer and main pass, a local light's
/// map, a rig's shadow and the cascades. Their programs, meshes and
/// textures are what a later frame of the scene may need first (a cut, an
/// agent turning into view), for the runner to make ready ahead. Meant for
/// a frame of its own: the draws register skinned buffers on its context.
/// The draws carry no constant blocks: the runner makes ready what a draw
/// needs ahead, and the blocks are a frame's (meshDrawPlan's `needs`).
List<DrawPlan> framePotentialDraws(BuildFrame f, Set<String> agents) =>
    potentialDrawsOf(
      f,
      [
        for (final d in meshDraws(f))
          if (agents.contains(d.agent.name)) d,
      ],
      [
        for (final d in meshDraws(f, shadow: true))
          if (agents.contains(d.agent.name)) d,
      ],
    );

/// [framePotentialDraws] of the mesh [draws] and shadow-batch [shadows].
List<DrawPlan> potentialDrawsOf(
  BuildFrame f,
  List<MeshDraw> draws,
  List<MeshDraw> shadows,
) {
  final out = <DrawPlan>[];
  void add(int passType, MeshDraw d, [int passBits = 0, Stencil? stencil]) {
    final p = meshDrawPlan(
      f,
      d,
      passType: passType,
      passBits: passBits,
      stencil: stencil,
      needs: true,
    );
    if (p != null) out.add(p);
  }

  for (final d in draws) {
    // With the G-buffer pass's stencil, as it draws them: the runner makes
    // their pipeline states ahead with the draw's state.
    if (!d.translucent) add(5, d, 0, gBufferStencil);
    add(0, d);
    if (d.predrawsDepth) {
      final p = _depthPreDraw(f, d, needs: true);
      if (p != null) out.add(p);
    }
    add(2, d, localShadowClipPlanes);
    if (d.cinRig != null && !d.translucent) add(1, d);
  }
  for (final d in shadows) {
    add(2, d, meshShadowCascade);
  }
  return out;
}
