import 'dart:math' as math;
import 'dart:typed_data';

import '../camera_buffer.dart';
import '../frame_plan.dart';
import '../light_env.dart';
import 'frame_builder.dart';
import 'frame_source.dart';
import 'frame_targets.dart';
import 'mesh_draws.dart';
import 'mesh_order.dart';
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
S2DrawState _uiState(S2DrawState s, bool translucent) => S2DrawState(
  cull: s.cull,
  frontCounterClockwise: s.frontCounterClockwise,
  depthTest: true,
  depthWrite: !translucent,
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
    s2BlendClassViews[u] = true;
    _clustering(u, k);
    _draws(u, k, target);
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

/// The view's mesh batches in its frustum and its texts, by the blended key
/// (a text's shadows and its glyphs as two draws of its Text Render Layer
/// and anchor depth). [INF the texts' sub-indices]
void _draws(S2Frame u, int k, String target) {
  final planes = s2FrustumPlanes(
    Float32List.sublistView(u.camera, 0, 64).toList(),
  );
  final items = <(int, int, S2DrawPlan)>[];
  var order = 0;
  for (final d in s2MeshDraws(u)) {
    if (!s2MeshDrawInView(d, planes)) continue;
    final draw = s2MeshDrawPlan(
      u,
      d,
      passType: 0,
      textures: {
        // No linear depth in a UI view: the engine's black texel.
        'Sampler_sAlphaMeshLinearDepth': (
          S2ConstantTexture('R8G8B8A8_UNORM', Uint8List(4)),
          null,
        ),
      },
    );
    if (draw == null) continue;
    final (key, _) = s2MeshBlendedKey(u, d);
    items.add((
      key,
      order++,
      _restate(draw, _uiState(draw.state, d.translucent)),
    ));
  }
  for (final a in u.source.agents) {
    final t = s2UiTextDraws(u, a);
    if (t == null) continue;
    for (final s in t.shadows) {
      items.add((s2BlendedKey(t.layer, t.depth, 0x3fe), order++, s));
    }
    for (final g in t.glyphs) {
      items.add((s2BlendedKey(t.layer, t.depth, 0x3ff), order++, g));
    }
  }
  if (items.isEmpty) return;
  items.sort(
    (a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2),
  );
  u.context
      .renderPass('ui $k ${u.cameraState.agent}', [
        S2Attachment(target, srgb: true),
      ], depth: const S2Attachment(S2Targets.depth))
      .draws
      .addAll([for (final i in items) i.$3]);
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
