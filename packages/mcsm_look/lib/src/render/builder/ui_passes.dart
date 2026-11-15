import 'dart:math' as math;
import 'dart:typed_data';

import '../buffers/camera_buffer.dart';
import '../constant_block.dart';
import '../frame_plan.dart';
import '../frame_source.dart';
import '../lighting/light_env.dart';
import '../msvc_sort.dart';
import 'frame_builder.dart';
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
DrawState _uiState(DrawState s, bool depthWrite) => DrawState(
  cull: s.cull,
  frontCounterClockwise: s.frontCounterClockwise,
  depthTest: true,
  depthWrite: depthWrite,
  depthFunc: 'greaterEqual',
  blends: const [
    Blend(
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
BuildFrame? viewFrame(BuildFrame f, FrameSource source) {
  final cam = source.camera;
  if (cam == null) return null;
  final b = f.builder;
  // The view and its camera block kept per view while its camera and the
  // render size hold (perf: a UI view's camera holds still, and its block
  // was made again each frame).
  final kept = _viewCameras[source];
  if (kept != null && kept.holds(cam, b.width, b.height)) {
    return BuildFrame(b, source, f.context, kept.view, kept.bytes);
  }
  final view = CameraBufferView(
    rotation: cam.rotation,
    position: cam.position,
    fovY: cam.fovDegrees * math.pi / 240,
    near: cam.near,
    far: cam.far,
    aspect: b.width / b.height,
    width: b.width,
    height: b.height,
  );
  final (block, _) = buildBufferCamera(f.index.members[0]!, view);
  _viewCameras[source] = _ViewCamera(cam, b.width, b.height, view, block.bytes);
  return BuildFrame(b, source, f.context, view, block.bytes);
}

/// A UI view's camera block and what it was made from ([viewFrame]).
final class _ViewCamera {
  _ViewCamera(CameraState cam, this.width, this.height, this.view, this.bytes)
    : rotation = Float64List.fromList(cam.rotation),
      position = Float64List.fromList(cam.position),
      fov = cam.fovDegrees,
      near = cam.near,
      far = cam.far;
  final Float64List rotation, position;
  final double fov, near, far;
  final int width, height;
  final CameraBufferView view;
  final Uint8List bytes;

  bool holds(CameraState c, int w, int h) =>
      w == width &&
      h == height &&
      _same(c.fovDegrees, fov) &&
      _same(c.near, near) &&
      _same(c.far, far) &&
      _sameAll(c.rotation, rotation) &&
      _sameAll(c.position, position);

  static bool _same(double a, double b) =>
      a == b && a.isNegative == b.isNegative;

  static bool _sameAll(List<double> a, Float64List b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < b.length; i++) {
      if (!_same(a[i], b[i])) return false;
    }
    return true;
  }
}

final _viewCameras = Expando<_ViewCamera>('ui view cameras');

/// Every drawn UI view of [f]'s source over [target] (the post output).
void addUiViews(BuildFrame f, String target) {
  final src = f.source;
  if (src is! UiViews) return;
  for (final (k, view) in (src as UiViews).uiViews.indexed) {
    final u = viewFrame(f, view);
    if (u == null) continue;
    // A view's skinned meshes (the notification's box, sized by its bones)
    // skin ahead of its passes. [ORACLE2 ep201 new game: the treasure
    // room's tutorial notification] [INF where the exe skins them]
    markSkinning(u);
    _clustering(u, k);
    _draws(u, k, target);
    finishSkinning(u);
  }
}

/// CS_LightClustering of the view's lights into the light grid, with the
/// view's camera filled for the grid's size and its group 0 base light
/// buffers, as the 3D view's (shadow_passes.dart addLightGrid).
void _clustering(BuildFrame u, int k) {
  final c = u.context;
  final grid = c.targets[TargetNames.lightGrid]!;
  final d = PostDraws(u);
  d.dispatch(
    (_clusterNames[k] ??= {})[u.cameraState.agent] ??=
        'uiLightClustering $k ${u.cameraState.agent}',
    d.program('CS_LightClustering'),
    [(grid.width + 3) ~/ 4, (grid.height + 3) ~/ 4, _slices ~/ 4],
    blocks: {
      'BufferCamera': d.camera(grid.width, grid.height),
      ...drawLightBlocks(u, 0, 0),
    },
    textures: _clusterTextures,
    storage: _clusterStorage,
  );
}

// Made once (perf: a name, texture and two maps per view a frame; the
// dispatch copies what it keeps).
final _clusterNames = <int, Map<String?, String>>{};
final _clusterTextures = {
  'sLightEnvDepthParameters': BufferTexture(
    _uiDepthParameters,
    'R32G32B32A32_FLOAT',
  ),
};
const _clusterStorage = {'u0': ImageRef(TargetNames.lightGrid)};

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
int _renderList(KeyValue keys) =>
    keyBool(keys, 'Render After Anti-Aliasing', false)
    ? 2
    : keyBool(keys, 'Render After Post-Effects', false)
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
void _draws(BuildFrame u, int k, String target) {
  final planes = frustumPlanes(
    Float32List.sublistView(u.camera, 0, 64).toList(),
  );
  final lists = [for (var i = 0; i < 3; i++) <String, List<(int, DrawPlan)>>{}];
  for (final d in meshDraws(u)) {
    if (!meshDrawInCameraView(d, planes)) continue;
    final draw = meshDrawPlan(u, d, passType: 0);
    if (draw == null) continue;
    final (key, _) = meshBlendedKey(u, d);
    (lists[_renderList(d.agent.keys)][d.agent.name] ??= []).add((
      key,
      _restated(draw, d),
    ));
  }
  for (final a in u.source.agents) {
    final t = uiTextDraws(u, a);
    if (t == null) continue;
    // A text goes to the blended list, or with `Text Render After
    // Post-Effects` to list 7, After Anti-Aliasing's (the pause menu's
    // button labels, over their buttons in After Post-Effects' list).
    // [formats/s2/frame.md "UI scene views"]
    final byAgent =
        lists[keyBool(a.keys, 'Text Render After Post-Effects', false) ? 2 : 0];
    final list = byAgent[a.name] ??= [];
    // The box at the shadows' key, ahead of them in the list: the exe draws
    // box, shadows, glyphs. [ORACLE2 ep201 recap, eids 3685–3699] [INF its
    // key]
    if (t.box case final b?) {
      list.add((blendedKey(t.layer, t.depth, _textSub), b));
    }
    for (final s in t.shadows) {
      list.add((blendedKey(t.layer, t.depth, _textSub), s));
    }
    for (final g in t.glyphs) {
      list.add((blendedKey(t.layer, t.depth, _textSub + 1), g));
    }
  }
  final items = <(int, DrawPlan)>[];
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
        [Attachment(target, srgb: true)],
        // Each view starts from a cleared (reversed) depth: its draws test
        // GreaterEqual and its masks write it, which against the 3D view's
        // depth would hide every UI mesh behind the scene. [INF]
        depth: const Attachment(
          TargetNames.depth,
          clearDepth: 0,
          clearStencil: 0,
        ),
      )
      .draws
      .addAll([for (final i in items) i.$2]);
}

/// [draw] in the UI state: the one made last for the same draw while its
/// depth write holds (perf: a draw and its state per UI mesh a frame, which
/// the codec then sent anew; the kept one goes by id).
DrawPlan _restated(DrawPlan draw, MeshDraw d) {
  final depthWrite =
      !d.translucent || d.agent.keys('Render Depth Write Alpha') == true;
  final had = _restatedOf[draw];
  if (had != null && had.depthWrite == depthWrite) return had.plan;
  final plan = _restate(draw, _uiState(draw.state, depthWrite));
  _restatedOf[draw] = (depthWrite: depthWrite, plan: plan);
  return plan;
}

final _restatedOf = Expando<({bool depthWrite, DrawPlan plan})>(
  'ui restated draws',
);

DrawPlan _restate(DrawPlan d, DrawState state) => DrawPlan(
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
