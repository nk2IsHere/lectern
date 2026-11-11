import 'dart:math' as math;
import 'dart:typed_data';

import '../camera_buffer.dart';
import '../constant_block.dart';
import '../frame_plan.dart';
import '../light_env.dart';
import '../msvc_sort.dart';
import 'frame_builder.dart';
import 'frame_source.dart';
import 'frame_targets.dart';
import 'mesh_draws.dart';
import 'mesh_order.dart';
import 'mesh_skinning.dart';
import 'post_draws.dart';
import 'ui_text.dart';

// The UI scenes' views (formats/s2/frame.md "UI scene views"): after SMAA's
// final pass and before FinalResolve, each drawn UI scene clusters its own
// lights into the light grid with its own camera and light environment,
// then draws its meshes and texts over the frame's post output against the
// 3D view's depth, sorted by the blended key. [ORACLE2 ep201 Treasure Room
// Intro, first choice: eids 3194–3382]

/// The light grid's depth parameters a UI view's clustering reads: one
/// texel (16 / log2 120, 16, 0, 0) where the 3D view's CS_LightDepthParameters
/// writes its own. [ORACLE2 first choice: every UI view's
/// sLightEnvDepthParameters] [INF the source of 120]
final Uint8List _uiDepthParameters = Uint32List.fromList([
  0x401441fb,
  0x41800000,
  0,
  0,
]).buffer.asUint8List();

/// The light grid's depth slices (formats/s2/lighting.md "Local lights:
/// the light grid").
const _slices = 16;

/// The exe's blended UI state: the colour blended by its alpha over the
/// post output with the target's alpha kept, tested against the 3D view's
/// reversed depth. [ORACLE2 first choice, eids 3285–3367]
/// A blended draw writes depth only with `Render Depth Write Alpha` (the
/// dialog timer's masks). [ORACLE2 first choice, eids 3312, 3314]
S2DrawState _uiState(S2DrawState s, S2MeshDraw d) => S2DrawState(
  cull: s.cull,
  frontCounterClockwise: s.frontCounterClockwise,
  depthTest: true,
  depthWrite:
      !d.translucent || d.agent.keys('Render Depth Write Alpha') == true,
  depthFunc: 'greaterEqual',
  blends: const [
    S2Blend(
      enabled: true,
      color: ['srcAlpha', 'invSrcAlpha', 'add'],
      alpha: ['zero', 'zero', 'add'],
      writeMask: 7,
    ),
  ],
);

/// A frame over one UI view's source: its camera's BufferCamera at the
/// render size, its scene keys and light environment; the 3D frame's plan,
/// builder and memory. Null when the view has no camera.
S2Frame? s2ViewFrame(S2Frame f, S2FrameSource source) {
  final cam = source.camera;
  if (cam == null) return null;
  final b = f.builder;
  final view = S2CameraView(
    rotation: cam.rotation,
    position: cam.position,
    fovY: cam.fovDegrees * math.pi / 240,
    near: cam.near,
    far: cam.far,
    aspect: b.width / b.height,
    width: b.width,
    height: b.height,
  );
  final (block, _) = buildS2BufferCamera(f.index.members[0]!, view);
  return S2Frame(b, source, f.context, view, block.bytes);
}

/// Every drawn UI view of [f]'s source over [target] (the post output).
void s2AddUiViews(S2Frame f, String target) {
  final src = f.source;
  if (src is! S2UiViews) return;
  for (final (k, view) in (src as S2UiViews).uiViews.indexed) {
    final u = s2ViewFrame(f, view);
    if (u == null) continue;
    // A view's skinned meshes (the notification's box, sized by its bones)
    // skin ahead of its passes. [ORACLE2 ep201 new game: the treasure
    // room's tutorial notification] [INF where the exe skins them]
    s2MarkSkinning(u);
    _clustering(u, k);
    _draws(u, k, target);
    s2FinishSkinning(u);
  }
}

/// CS_LightClustering of the view's lights into the light grid, with the
/// view's camera filled for the grid's size and its group 0 base light
/// buffers, as the 3D view's (shadow_passes.dart s2AddLightGrid).
void _clustering(S2Frame u, int k) {
  final c = u.context;
  final grid = c.targets[S2Targets.lightGrid]!;
  final d = S2PostDraws(u);
  d.dispatch(
    'uiLightClustering $k ${u.cameraState.agent}',
    d.program('CS_LightClustering'),
    [(grid.width + 3) ~/ 4, (grid.height + 3) ~/ 4, _slices ~/ 4],
    blocks: {
      'BufferCamera': d.camera(grid.width, grid.height),
      ...s2DrawLightBlocks(u, 0, 0),
    },
    textures: {
      'sLightEnvDepthParameters': S2BufferTexture(
        _uiDepthParameters,
        'R32G32B32A32_FLOAT',
      ),
    },
    storage: {'u0': const S2ImageRef(S2Targets.lightGrid)},
  );
}

/// A text's sub-index in the blended key: past every batch's (its index
/// plus 2), its glyphs one more.
const _textSub = 0x3fe;

/// The render list a mesh draws in: the view's blended list (texts too),
/// then `Render After Post-Effects`'s, then `Render After Anti-Aliasing`'s.
/// Each is its own array, sorted alone and drawn after the one before, so
/// the dialog timer's fill draws after the texts and after the masks that
/// write depth over its ends, and the masks eat into it as they grow.
/// [formats/s2/frame.md "UI scene views"] [ORACLE2 first choice: eids
/// 3312, 3314 the masks, 3365, 3367 the fill] [INF After Anti-Aliasing's
/// list after After Post-Effects']
int _renderList(S2KeyValue keys) =>
    s2Bool(keys, 'Render After Anti-Aliasing', false)
    ? 2
    : s2Bool(keys, 'Render After Post-Effects', false)
    ? 1
    : 0;

/// The view's mesh batches in its frustum and its texts, sorted as render
/// lists ([_renderList]), each as the exe sorts one: the agents last
/// first, each agent's batches in order then its text's shadows and
/// glyphs, by the blended key (`std::sort`). A Screen text sorts at depth
/// 0, so after the view's meshes on its layer, its shadows before every
/// glyph; a WorldXYZ text at its anchor's depth sorts after the batches at
/// that depth, its sub-indexes past theirs (the notification's text over
/// its box). [ORACLE2 first choice: the dialog's draw order] [ORACLE2
/// ep201 new game: the tutorial notification] [INF the texts' key]
void _draws(S2Frame u, int k, String target) {
  final planes = s2FrustumPlanes(
    Float32List.sublistView(u.camera, 0, 64).toList(),
  );
  final lists = [
    for (var i = 0; i < 3; i++) <String, List<(int, S2DrawPlan)>>{},
  ];
  for (final d in s2MeshDraws(u)) {
    if (!s2MeshDrawInCameraView(d, planes)) continue;
    final draw = s2MeshDrawPlan(u, d, passType: 0);
    if (draw == null) continue;
    final (key, _) = s2MeshBlendedKey(u, d);
    (lists[_renderList(d.agent.keys)][d.agent.name] ??= []).add((
      key,
      _restate(draw, _uiState(draw.state, d)),
    ));
  }
  for (final a in u.source.agents) {
    final t = s2UiTextDraws(u, a);
    if (t == null) continue;
    // A text goes to the blended list, or with `Text Render After
    // Post-Effects` to list 7, After Anti-Aliasing's (the pause menu's
    // button labels, over their buttons in After Post-Effects' list).
    // [formats/s2/frame.md "UI scene views"]
    final byAgent =
        lists[s2Bool(a.keys, 'Text Render After Post-Effects', false) ? 2 : 0];
    final list = byAgent[a.name] ??= [];
    // The box at the shadows' key, ahead of them in the list: the exe draws
    // box, shadows, glyphs. [ORACLE2 ep201 recap, eids 3685–3699] [INF its
    // key]
    if (t.box case final b?) {
      list.add((s2BlendedKey(t.layer, t.depth, _textSub), b));
    }
    for (final s in t.shadows) {
      list.add((s2BlendedKey(t.layer, t.depth, _textSub), s));
    }
    for (final g in t.glyphs) {
      list.add((s2BlendedKey(t.layer, t.depth, _textSub + 1), g));
    }
  }
  final items = <(int, S2DrawPlan)>[];
  for (final list in lists) {
    // Agents in scene order, then the list's: last first.
    final names = [
      for (final a in u.source.agents)
        if (list.containsKey(a.name)) a.name,
    ];
    final sorted = [for (final n in names.reversed) ...list[n]!];
    msvcSort(sorted, (a, b) => a.$1 < b.$1);
    items.addAll(sorted);
  }
  if (items.isEmpty) return;
  u.context
      .renderPass(
        'ui $k ${u.cameraState.agent}',
        [S2Attachment(target, srgb: true)],
        // Each view starts from a cleared (reversed) depth: its draws test
        // GreaterEqual and its masks write it, which against the 3D view's
        // depth would hide every UI mesh behind the scene. [INF]
        depth: const S2Attachment(
          S2Targets.depth,
          clearDepth: 0,
          clearStencil: 0,
        ),
      )
      .draws
      .addAll([for (final i in items) i.$2]);
}

S2DrawPlan _restate(S2DrawPlan d, S2DrawState state) => S2DrawPlan(
  label: d.label,
  vertex: d.vertex,
  pixel: d.pixel,
  geometry: d.geometry,
  state: state,
  viewport: d.viewport,
  vertexResources: d.vertexResources,
  pixelResources: d.pixelResources,
  stencilRef: d.stencilRef,
);
