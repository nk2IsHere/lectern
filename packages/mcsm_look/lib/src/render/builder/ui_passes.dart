import 'dart:math' as math;
import 'dart:typed_data';

import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:prismarine_kept/prismarine_kept.dart';

import '../buffers/camera_buffer.dart';
import '../constant_block.dart';
import '../frame_source.dart';
import '../lighting/light_env.dart';
import '../msvc_sort.dart';
import 'effect_passes.dart';
import 'frame_targets.dart';
import 'mesh_draws.dart';
import 'mesh_order.dart';
import 'mesh_skinning.dart';
import 'post_draws.dart';
import 'shadow_passes.dart' show lightBlocks, lightClusteringKernel;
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
/// A blended draw writes depth as on the 3D view's alpha path
/// ([uiDepthWrite]).
/// `Render Depth Test` false ([s]'s own test off) draws with no depth test
/// and no depth write, as every mesh submission does (the hint dots, drawn
/// after the post effects, over what stands in front of them).
/// (formats/s2/shaders.md "Draw states").
DrawState uiDrawState(DrawState s, bool depthWrite) => DrawState(
  cull: s.cull,
  frontCounterClockwise: s.frontCounterClockwise,
  depthTest: s.depthTest,
  depthWrite: depthWrite && s.depthTest,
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

/// Whether a UI view's draw writes depth: an opaque one does, a blended one
/// as the alpha path's effDWA has it ([MeshDraw.blendDepthWrite]): the
/// dialog timer's masks by `Render Depth Write Alpha`, and a `Render Force
/// As Alpha` mesh by `Render Depth Write`, so the crafting table's confirm
/// item (ui_crafting_objConfirm) hides its own far faces.
/// [ORACLE2 first choice, eids 3312, 3314] [ORACLE2 ep205 Beacon Town Night
/// - Heist, the firework's confirm item]
bool uiDepthWrite({required bool translucent, required bool blendDepthWrite}) =>
    !translucent || blendDepthWrite;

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
    return BuildFrame(
      b,
      source,
      f.context,
      kept.view,
      kept.bytes,
      overView: true,
    );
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
  return BuildFrame(b, source, f.context, view, block.bytes, overView: true);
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

/// Every drawn UI view of [f]'s source over [target] (the post output, of
/// the view's size), tested against [depth] of the same size.
void addUiViews(
  BuildFrame f,
  String target, {
  String depth = TargetNames.depth,
}) {
  final src = f.source;
  if (src is! UiViews) return;
  final views = (src as UiViews).uiViews;
  for (var k = 0; k < views.length; k++) {
    final u = viewFrame(f, views[k]);
    if (u == null) continue;
    // A view's skinned meshes (the notification's box, sized by its bones)
    // skin ahead of its passes. [ORACLE2 ep201 new game: the treasure
    // room's tutorial notification] [INF where the exe skins them]
    markSkinning(u);
    _clustering(u, k);
    _draws(u, k, target, depth);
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
  // The dispatch reads the groups and blocks without keeping them.
  final groups = _clusterGroups
    ..[0] = (grid.width + 3) ~/ 4
    ..[1] = (grid.height + 3) ~/ 4
    ..[2] = _slices ~/ 4;
  final blocks = _clusterBlocks
    ..clear()
    ..['BufferCamera'] = d.camera(grid.width, grid.height)
    ..addAll(drawLightBlocks(u, 0, 0));
  d.dispatchEffect(
    (_clusterNames[k] ??= {})[u.cameraState.agent] ??=
        'uiLightClustering $k ${u.cameraState.agent}',
    lightClusteringKernel,
    groups,
    uses: lightBlocks,
    blocks: blocks,
    textures: _clusterTextures,
    storage: _clusterStorage,
  );
}

// alloc: once
final _clusterGroups = [0, 0, 0];
final _clusterBlocks = KeptMap<String, Uint8List>();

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
void _draws(BuildFrame u, int k, String target, String depth) {
  // The view's planes once per camera block (a UI view's holds still).
  final planes = _planesOf[u.camera] ??= frustumPlanes(
    Float32List.sublistView(u.camera, 0, 64).toList(),
  );
  // Each agent's items per render list in kept slots, stamped with this
  // call (perf: three maps, a list and a record per item, the name and
  // sorted lists and the items list, per view a frame).
  final stamp = ++_uiStamp;
  for (final d in meshDraws(u)) {
    if (!meshDrawInCameraView(d, planes)) continue;
    // Kept per batch (its BufferObject by role once it moves; perf: a UI
    // mesh that moves, scales or fades was a new draw each frame).
    final draw = meshDrawPlan(u, d, passType: 0, keep: _uiKeep);
    if (draw == null) continue;
    final (key, _) = meshBlendedKey(u, d);
    _itemsOf(_renderList(d.agent.keys), d.agent.name, stamp)
      ..keys.add(key)
      ..draws.add(_restated(draw, d));
  }
  final agents = u.source.agents;
  for (var ai = 0; ai < agents.length; ai++) {
    final a = agents[ai];
    final t = uiTextDraws(u, a);
    if (t == null) continue;
    // A text goes to the blended list, or with `Text Render After
    // Post-Effects` to list 7, After Anti-Aliasing's (the pause menu's
    // button labels, over their buttons in After Post-Effects' list).
    // [formats/s2/frame.md "UI scene views"]
    final items = _itemsOf(
      keyBool(a.keys, 'Text Render After Post-Effects', false) ? 2 : 0,
      a.name,
      stamp,
    );
    // The box at the shadows' key, ahead of them in the list: the exe draws
    // box, shadows, glyphs. [ORACLE2 ep201 recap, eids 3685–3699] [INF its
    // key]
    final under = blendedKey(t.layer, t.depth, _textSub);
    if (t.box case final b?) {
      items
        ..keys.add(under)
        ..draws.add(b);
    }
    for (var i = 0; i < t.shadows.length; i++) {
      items
        ..keys.add(under)
        ..draws.add(t.shadows[i]);
    }
    final over = blendedKey(t.layer, t.depth, _textSub + 1);
    for (var i = 0; i < t.glyphs.length; i++) {
      items
        ..keys.add(over)
        ..draws.add(t.glyphs[i]);
    }
  }
  // Per list: the agents last first (scene order reversed), each one's
  // items in order, sorted by key as std::sort sorts them (an index list
  // compared by the same keys: the same order).
  final keys = _flatKeys..clear(), draws = _flatDraws..clear();
  final out = _uiOut..clear();
  for (var l = 0; l < 3; l++) {
    final slots = _uiItems[l];
    final start = keys.length;
    for (var ai = agents.length - 1; ai >= 0; ai--) {
      final items = slots[agents[ai].name];
      if (items == null || items.stamp != stamp) continue;
      keys.addAll(items.keys);
      draws.addAll(items.draws);
    }
    final order = _order..clear();
    for (var i = start; i < keys.length; i++) {
      order.add(i);
    }
    msvcSort(order, _keyLess);
    for (var i = 0; i < order.length; i++) {
      out.add(draws[order[i]]);
    }
  }
  if (out.isEmpty) return;
  final agent = u.cameraState.agent;
  u.context
      .renderPass(
        (_uiPassNames[k] ??= {})[agent] ??= 'ui $k $agent',
        _uiColors[target] ??= List.unmodifiable([
          Attachment(target, srgb: true),
        ]),
        // Each view starts from a cleared (reversed) depth: its draws test
        // GreaterEqual and its masks write it, which against the 3D view's
        // depth would hide every UI mesh behind the scene. [INF]
        // alloc: once per depth target
        depth: _uiDepths[depth] ??= Attachment(
          depth,
          clearDepth: 0,
          clearStencil: 0,
        ),
      )
      .draws
      .addAll(out);
}

/// The 3D view's `Render After Post-Effects` batches (render list 6) into
/// [into], FX_PostColor's render pass, after its full-screen draw and the
/// scene's texts: in the camera's view, sorted by the blended key, in the
/// UI views' blended state against the scene's depth, so the depth of
/// field, the glow and the grading leave them as drawn. The damaged town's
/// in-world QTE prompt (`ui_quicktimeEventInWorld_promptLeft`, made in the
/// game scene by QTE_UI_Init from a prop that sets the key) draws sharp and
/// unbloomed under the cutscene's depth of field in Minecraft2.exe.
/// [ORACLE2 ep202 Beacon Town Damaged, the final punch's Q prompt] [INF the
/// pass and the order after the texts, as the scene's texts draw]
void addAfterPostMeshes(BuildFrame f, RenderPassPlan into) {
  List<double>? planes;
  final keys = _flatKeys..clear(), draws = _flatDraws..clear();
  for (final d in meshDraws(f)) {
    if (!d.afterPost) continue;
    // alloc: the planes once a frame, only while a list-6 batch is there.
    planes ??= frustumPlanes(Float32List.sublistView(f.camera, 0, 64).toList());
    if (!meshDrawInCameraView(d, planes)) continue;
    final draw = meshDrawPlan(f, d, passType: 0, keep: _afterPostKeep);
    if (draw == null) continue;
    keys.add(meshBlendedKey(f, d).$1);
    draws.add(_restated(draw, d));
  }
  if (draws.isEmpty) return;
  final order = _order..clear();
  for (var i = 0; i < keys.length; i++) {
    order.add(i);
  }
  msvcSort(order, _keyLess);
  for (var i = 0; i < order.length; i++) {
    into.draws.add(draws[order[i]]);
  }
}

/// One agent's items in one render list, and the call they were made in.
final class _UiItems {
  final keys = KeptList<int>();
  final draws = KeptList<DrawPlan>();
  int stamp = -1;
}

final _uiItems = [
  <String, _UiItems>{},
  <String, _UiItems>{},
  <String, _UiItems>{},
];
int _uiStamp = 0;

_UiItems _itemsOf(int list, String agent, int stamp) {
  final items = _uiItems[list][agent] ??= _UiItems();
  if (items.stamp != stamp) {
    items
      ..stamp = stamp
      ..keys.clear()
      ..draws.clear();
  }
  return items;
}

final _flatKeys = KeptList<int>(), _order = KeptList<int>();
final _flatDraws = KeptList<DrawPlan>(), _uiOut = KeptList<DrawPlan>();
bool _keyLess(int a, int b) => _flatKeys[a] < _flatKeys[b];
final _planesOf = Expando<List<double>>('ui view planes');
final _uiPassNames = <int, Map<String?, String>>{};
final _uiColors = <String, List<Attachment>>{};
final _uiDepths = <String, Attachment>{};

/// [draw] in the UI state: the one made last for the same draw while its
/// depth write holds (perf: a draw and its state per UI mesh a frame, which
/// the codec then sent anew; the kept one goes by id).
DrawPlan _restated(DrawPlan draw, MeshDraw d) {
  final depthWrite = uiDepthWrite(
    translucent: d.translucent,
    blendDepthWrite: d.blendDepthWrite,
  );
  final had = _restatedOf[draw];
  if (had != null && had.depthWrite == depthWrite) return had.plan;
  final plan = _restate(draw, uiDrawState(draw.state, depthWrite));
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

/// The pass slots of the kept draws of the UI views and of the meshes drawn
/// after the post effects.
final _uiKeep = KeepSlot('ui'), _afterPostKeep = KeepSlot('afterPost');
