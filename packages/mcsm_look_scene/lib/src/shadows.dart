// The occlusion pass swaps TtMesh's shadow depth surface through
// flutter_scene's internals (0.24.3 is pinned), as materials.dart does.
// ignore_for_file: invalid_use_of_internal_member
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter_scene/scene.dart';
// Per-caster shadow maps reuse flutter_scene's own shadow-map encoder and
// frame transients (0.24.3 is pinned; research/2026-10-10/sp3e2/
// REPORT-shadow-feasibility.md §1c).
// ignore: implementation_imports
import 'package:flutter_scene/src/fmat/fmat_ast.dart' show DepthSurfaceKind;
// ignore: implementation_imports
import 'package:flutter_scene/src/gpu/gpu.dart' as gpu;
// ignore: implementation_imports
import 'package:flutter_scene/src/gpu/render_pass_compat.dart';
// ignore: implementation_imports
import 'package:flutter_scene/src/render/frame_transients.dart'
    show rendererSubmissions, uniformTransients;
// ignore: implementation_imports
import 'package:flutter_scene/src/render/render_scene.dart' show RenderItem;
// ignore: implementation_imports
import 'package:flutter_scene/src/render/shadow_encoder.dart'
    show ShadowEncoder;
// ignore: implementation_imports
import 'package:flutter_scene/src/scene_encoder.dart' show resolvePipeline;
// ignore: implementation_imports
import 'package:flutter_scene/src/shader_uniform_bindings.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:vector_math/vector_math.dart';

import 'materials.dart';

/// A receiving TtMesh material and its static shadow constants.
class _Receiver {
  _Receiver(this.agent, this.material, this.doublesided, this.intensity);
  final String agent;
  final PreprocessedMaterial material;
  final double doublesided, intensity;
}

/// One Cast-Shadow agent of the shadow light.
class _Caster {
  _Caster(this.agent, this.node, this.meshes);
  final String agent;
  final Node node;
  final List<MeshBounds> meshes;
  final items = <RenderItem>[];
  final skins = <Skin>[];

  /// Palette bone (name or Symbol hex) → (joint, inverse bind matrix).
  final bones = <String, (Node, Matrix4)>{};
}

/// S1's per-caster shadow maps (research/2026-10-10/sp3e2/
/// REPORT-shadows-specular.md §1a–1b): for the type-3 light, one 1024²
/// orthographic depth map per caster, fitted to that caster's box, rendered
/// into a tile of a 3×3 r32Float atlas between `Scene.update` and
/// `Scene.render`. [info] holds each caster's flutter_scene world → (tile u,
/// tile v, light depth − bias′) rows plus its tile, and the render camera.
///
/// Receivers don't sample the maps themselves: as the exe does, the
/// occlusion is computed per screen pixel into an occlusion buffer (RT10:
/// the G-buffer and the per-caster apply passes; here one forward pass of
/// the opaque TtMesh surfaces, `tt_shadow_occlusion.frag`), blurred by
/// FX_OcclusionFilter (post pass 22: `tt_shadow_filter.frag`, horizontal then
/// vertical), and read back by each receiver at its own pixel.
class TtShadows {
  TtShadows(
    this.light,
    Iterable<(String, Node, List<MeshBounds>)> casters, {
    Set<Node> agentNodes = const {},
    this.scaleOf,
    this.warn,
  }) : _agentNodes = agentNodes,
       _casters = [for (final (a, n, m) in casters) _Caster(a, n, m)],
       atlas = gpu.gpuContext.createTexture(
         gpu.StorageMode.devicePrivate,
         tiles * tile,
         tiles * tile,
         format: gpu.PixelFormat.r32Float,
         enableRenderTargetUsage: true,
         enableShaderReadUsage: true,
       ),
       _depth = gpu.gpuContext.createTexture(
         gpu.StorageMode.deviceTransient,
         tiles * tile,
         tiles * tile,
         format: gpu.gpuContext.defaultDepthStencilFormat,
         enableRenderTargetUsage: true,
         enableShaderReadUsage: false,
       ),
       _ring = [
         for (var i = 0; i < 3; i++)
           gpu.gpuContext.createTexture(
             gpu.StorageMode.hostVisible,
             4,
             16,
             format: gpu.PixelFormat.r32g32b32a32Float,
           ),
       ];

  /// The map size (S2 §1a: 1024 at quality level 0) and the atlas grid.
  static const tile = 1024;
  static const tiles = 3;

  /// B = Scale(s, s, 1) of the sample matrix: the map fills texels
  /// [1, 1023)² (the viewport's 1-texel gutter, sp3e3 Q4), sampled over
  /// [0, s] (S2 §1a step 5).
  static const gutterScale = 1022 / 1024;

  final TtLight light;

  /// Every agent's node: a caster's subtree ends where another agent (an
  /// attached prop or camera) begins.
  final Set<Node> _agentNodes;

  /// The agent's render scale (Render Axis × Global Scale, sp3e3 Q1); 1 when
  /// null.
  final Vector3 Function(String agent)? scaleOf;
  final void Function(String)? warn;
  final _warnedDegenerate = <String>{};
  final List<_Caster> _casters;
  final _receivers = <_Receiver>[];
  Vector4? _lastShadow;
  Vector3? _lastToward;
  final gpu.Texture atlas;
  final gpu.Texture _depth;
  final List<gpu.Texture> _ring;
  var _cursor = 0;

  /// The render layer's structure revision the casters' items and skins were
  /// collected at (null: not yet).
  int? _collectedAt;
  var _warnedOverflow = false;
  final _rows = Float32List(4 * 16 * 4);

  /// tt_shadow_info's row with the render camera (the occlusion pass).
  static const cameraRow = 15;

  /// Every opaque TtMesh material: its own depth surfaces and the same with
  /// the occlusion pass in the shadow slot.
  final _opaque =
      <
        PreprocessedMaterial,
        (Map<DepthSurfaceKind, gpu.Shader>, Map<DepthSurfaceKind, gpu.Shader>)
      >{};
  gpu.Shader? _casterShader, _occlusionShader, _filterShader;

  /// The occlusion buffer at the render size: the pass's output (A), the
  /// horizontal filter's (B) and the vertical one's (C, what receivers read).
  _OcclusionTargets? _occ;

  /// Whether the last [render] drew the occlusion buffer (tests).
  bool occlusionDrawn = false;

  /// The casters drawn this frame.
  int count = 0;

  /// This frame's caster rows (sample matrix rows u, v, z; then the tile).
  gpu.Texture get info => _ring[_cursor];

  int get casters => _casters.length;

  /// Each caster's last local box (Telltale agent space; tests).
  final debugBoxes = <String, (Vector3, Vector3)>{};

  /// Each caster's last fit (tests).
  final debugFits = <String, ShadowFit>{};

  /// The casters the last [render] drew, in atlas tile order (the frame
  /// recorder's log).
  final drawn = <String>[];
  int get receivers => _receivers.length;

  /// Whether any of [agent]'s materials receive (tests).
  bool receives(String agent) => _receivers.any((r) => r.agent == agent);

  /// Registers an opaque TtMesh material of [agent] that receives this
  /// light's shadows (S2 §1d) with its doublesided flag and
  /// sMaterialShadowIntensity; [atlas] and [randomLookup] are bound now.
  void addReceiver(
    String agent,
    PreprocessedMaterial m, {
    required bool doublesided,
    required double intensity,
    required gpu.Texture randomLookup,
  }) {
    final nearest = gpu.SamplerOptions(
      minFilter: gpu.MinMagFilter.nearest,
      magFilter: gpu.MinMagFilter.nearest,
      mipFilter: gpu.MipFilter.nearest,
      widthAddressMode: gpu.SamplerAddressMode.clampToEdge,
      heightAddressMode: gpu.SamplerAddressMode.clampToEdge,
    );
    m.parameters
      ..setTexture('tt_shadow_atlas', atlas, sampler: nearest)
      ..setTexture(
        'random_lookup',
        randomLookup,
        sampler: gpu.SamplerOptions(
          minFilter: gpu.MinMagFilter.nearest,
          magFilter: gpu.MinMagFilter.nearest,
          mipFilter: gpu.MipFilter.nearest,
          widthAddressMode: gpu.SamplerAddressMode.repeat,
          heightAddressMode: gpu.SamplerAddressMode.repeat,
        ),
      );
    _receivers.add(_Receiver(agent, m, doublesided ? 1 : 0, intensity));
    if (_occ case final o?) {
      m.parameters.setTexture('tt_occlusion', o.c, sampler: _nearestClamp);
    }
  }

  static final _nearestClamp = gpu.SamplerOptions(
    minFilter: gpu.MinMagFilter.nearest,
    magFilter: gpu.MinMagFilter.nearest,
    mipFilter: gpu.MipFilter.nearest,
    widthAddressMode: gpu.SamplerAddressMode.clampToEdge,
    heightAddressMode: gpu.SamplerAddressMode.clampToEdge,
  );

  /// Loads the occlusion and filter passes' shaders; until then (or when they
  /// fail to load) receivers get no shadow.
  Future<void> loadOcclusion() async {
    _casterShader = await ttShadowCaster();
    _occlusionShader = await ttShadowOcclusion();
    _filterShader = await ttShadowFilter();
  }

  /// Registers an opaque material that draws into the occlusion buffer: a
  /// TtMesh one (its shadow depth surface is [ttShadowCaster]); others are
  /// ignored. Receivers among them get their occlusion there; the rest only
  /// hide what is behind them (the G-buffer's depth).
  void addOpaque(PreprocessedMaterial m) {
    final caster = _casterShader;
    final occlusion = _occlusionShader;
    if (caster == null || occlusion == null) return;
    if (!identical(m.depthSurfaceShader(DepthSurfaceKind.shadow), caster)) {
      return;
    }
    final own = {
      for (final kind in DepthSurfaceKind.values)
        kind: ?m.depthSurfaceShader(kind),
    };
    _opaque[m] = (own, {...own, DepthSurfaceKind.shadow: occlusion});
  }

  /// The render size: sRandomLookup is read at screen pixel × 20 / size.
  void setScreen(double width, double height) {
    final w = width.round(), h = height.round();
    if (w > 0 && h > 0 && (_occ?.width != w || _occ?.height != h)) {
      final o = _occ = _OcclusionTargets(w, h);
      for (final r in _receivers) {
        r.material.parameters.setTexture(
          'tt_occlusion',
          o.c,
          sampler: _nearestClamp,
        );
      }
    }
    for (final r in _receivers) {
      r.material.parameters.setVec4(
        'shadow_screen',
        Vector4(20 / width, 20 / height, tile.toDouble(), 0),
      );
    }
  }

  int itemsOf(int i) => _casters[i].items.length;
  int skinsOf(int i) => _casters[i].skins.length;

  /// One frame's maps; call after `Scene.update` (transforms and joints are
  /// final) and before `Scene.render`.
  /// CPU microseconds spent in [render] and the frames counted.
  int timedUs = 0, timedFrames = 0;

  /// [viewProjection]: the render camera's (flutter_scene frame), to skip
  /// casters out of its view ([cullToView]) and to draw the occlusion buffer
  /// the receivers read; null draws every visible caster and no shadow is
  /// received.
  void render(Scene scene, {Matrix4? viewProjection, bool cullToView = true}) {
    final sw = Stopwatch()..start();
    try {
      _render(scene, viewProjection, cullToView);
    } finally {
      timedUs += sw.elapsedMicroseconds;
      timedFrames++;
    }
  }

  void _render(Scene scene, Matrix4? viewProjection, bool cullToView) {
    // Items come and go as agents attach props, swap meshes or are created
    // at run time (each mount and unmount bumps the render layer's revision),
    // so the casters' items and skins follow it rather than the first frame.
    final revision = scene.renderScene.structureRevision;
    if (_collectedAt != revision) {
      _collectedAt = revision;
      _collect(scene.renderScene.items);
    }
    count = 0;
    drawn.clear();
    if (!light.on) {
      _push();
      return;
    }
    // Every skin this frame's tick posed uploads now, before any pass here
    // reads it: the occlusion pass draws skinned non-casters too (grass,
    // characters outside the cast group), and flutter_scene uploads the rest
    // only once Scene.render commits to the frame, after these passes were
    // submitted (they read the ring slot's previous pose, or race the
    // upload). Call [render] only for frames that draw ([sceneHoldsFrame]).
    scene.renderScene.flushJointUploads();
    final cb = gpu.gpuContext.createCommandBuffer();
    final pass = cb.createRenderPass(
      gpu.RenderTarget.singleColor(
        gpu.ColorAttachment(texture: atlas, clearValue: Vector4(1, 1, 1, 1)),
        depthStencilAttachment: gpu.DepthStencilAttachment(
          texture: _depth,
          depthClearValue: 1.0,
        ),
      ),
    );
    // The light's travel direction (its rotation·(0,0,1), S2 §1a step 2).
    final travel = light.direction;
    // The exe takes casters from the frame's render list (0x680450): Cast
    // Shadow set and visible (flag 0x10000 at 0x68049b; INFERRED: the
    // agent's visibility, the camera-culled list). `Runtime: Visible` hides
    // an agent's drawables, not its node, so a caster is its visible items;
    // hidden agents (Petra, Reuben off stage) took atlas slots and
    // self-shadowed the others, flickering with their idles' boxes.
    // A texture-hidden set (MeshPrimitive.visible false: an unused
    // mouth/eye variant, a toggled prop) isn't drawn by the mesh pass
    // (0x6a1ed4) and casts nothing here either.
    final visible = <(_Caster, List<RenderItem>)>[];
    for (final c in _casters) {
      if (!_visible(c.node)) continue;
      final items = [
        for (final it in c.items)
          if (!it.primitiveVisible ||
              (it.sourceNode is Node && !_visible(it.sourceNode! as Node)))
            ...const <RenderItem>[]
          else
            it,
      ];
      if (items.isEmpty) continue;
      if (cullToView &&
          viewProjection != null &&
          _outOfView(c, viewProjection)) {
        continue;
      }
      visible.add((c, items));
    }
    for (final (c, _) in visible) {
      if (count == tiles * tiles) {
        if (!_warnedOverflow) {
          _warnedOverflow = true;
          warn?.call(
            'look: more than ${tiles * tiles} shadow casters; the '
            'rest are not drawn',
          );
        }
        break;
      }
      final corners = _corners(c);
      if (corners == null) continue;
      final fit = debugFits[c.agent] = fitCaster(
        corners,
        travel,
        light.shadowBias,
      );
      final toNdc = lightNdc(fit);
      const s = gutterScale;
      // Sampled without the intended 1-texel offset (an integer division in
      // 0x680250): u, v ∈ [0, s], a 1-texel shift toward −u/−v.
      final sample = Matrix4.identity()
        ..setRow(0, Vector4(0.5 * s, 0, 0, 0.5 * s))
        ..setRow(1, Vector4(0, -0.5 * s, 0, 0.5 * s))
        ..setRow(2, Vector4(0, 0, 1, -fit.biasDepth));
      final tx = count % tiles, ty = count ~/ tiles;
      // The map is drawn by a viewport of texels [1, 1023)² (sp3e3 Q4): the
      // 1-texel gutter keeps the clear depth, so a saturated tap past the box
      // reads lit even where a neighbouring caster crosses the box edge.
      pass
        ..setViewport(
          gpu.Viewport(
            x: tx * tile + 1,
            y: ty * tile + 1,
            width: tile - 2,
            height: tile - 2,
          ),
        )
        ..setScissor(
          gpu.Scissor(
            x: tx * tile + 1,
            y: ty * tile + 1,
            width: tile - 2,
            height: tile - 2,
          ),
        );
      final eye = (corners[0] + corners[7]) * 0.5;
      final enc = ShadowEncoder(
        pass,
        uniformTransients,
        toNdc,
        Vector3(eye.x, eye.y, -eye.z),
        ShadowCasterFaces.front,
      );
      // Every Cast-Shadow object inside this caster's box goes into its map
      // (sp3e3 Q2; the encoder culls to the light frustum).
      for (final (_, items) in visible) {
        for (final it in items) {
          enc.submit(it);
        }
      }
      enc.flush();
      final m = sample * toNdc;
      for (var r = 0; r < 3; r++) {
        final row = m.getRow(r);
        _rows.setAll((count * 4 + r) * 4, [row.x, row.y, row.z, row.w]);
      }
      _rows.setAll((count * 4 + 3) * 4, [tx.toDouble(), ty.toDouble(), 0, 0]);
      drawn.add(c.agent);
      count++;
    }
    // A tracked submit: the transient arenas upload their staged blocks first.
    rendererSubmissions.submit(cb);
    final camera = viewProjection == null
        ? null
        : ScreenCamera.fromViewProjection(viewProjection);
    if (camera != null) {
      const r = cameraRow * 4;
      final d = camera.depthRow;
      _rows
        ..setAll(r * 4, [camera.right.x, camera.right.y, camera.right.z, 0])
        ..setAll((r + 1) * 4, [d.x, d.y, d.z, d.w])
        ..setAll((r + 2) * 4, [1 / camera.far, 0, 0, 0]);
    }
    _cursor = (_cursor + 1) % _ring.length;
    _ring[_cursor].overwrite(ByteData.sublistView(_rows));
    _push();
    occlusionDrawn = false;
    if (camera != null && count > 0) _occlusion(scene, camera);
    // Without this frame's buffer (no render camera, no render size or no
    // shaders), receivers take no shadow rather than a stale one.
    if (!occlusionDrawn && count > 0) _push(casters: 0);
  }

  /// The occlusion buffer for this frame's maps, seen by [camera]: every
  /// opaque TtMesh item's occlusion (receivers) or clear value (the rest)
  /// over its own depth, then FX_OcclusionFilter's two passes.
  void _occlusion(Scene scene, ScreenCamera camera) {
    final o = _occ;
    final filter = _filterShader;
    if (o == null || filter == null || _opaque.isEmpty) return;
    final cb = gpu.gpuContext.createCommandBuffer();
    final pass = cb.createRenderPass(
      gpu.RenderTarget.singleColor(
        gpu.ColorAttachment(texture: o.a, clearValue: Vector4.zero()),
        depthStencilAttachment: gpu.DepthStencilAttachment(
          texture: o.depth,
          depthClearValue: 1.0,
        ),
      ),
    );
    // The encoder draws each item's shadow depth surface with the camera in
    // place of the light, culled by the camera's frustum, with the
    // material's own culling (a depth-surface caster keeps it).
    for (final MapEntry(key: m, value: (_, occ)) in _opaque.entries) {
      m.setDepthSurfaceShaders(occ);
    }
    try {
      final enc = ShadowEncoder(
        pass,
        uniformTransients,
        camera.viewProjection,
        camera.eye,
        ShadowCasterFaces.front,
      );
      // The G-buffer holds what the mesh pass draws: hidden sets write no
      // occlusion (they would hide the receivers behind them).
      for (final it in scene.renderScene.items) {
        if (it.primitiveVisible && _opaque.containsKey(it.material)) {
          enc.submit(it);
        }
      }
      enc.flush();
    } finally {
      for (final MapEntry(key: m, value: (own, _)) in _opaque.entries) {
        m.setDepthSurfaceShaders(own);
      }
    }
    rendererSubmissions.submit(cb);
    // Post pass 22: horizontal (ps 5556) into B, vertical (ps 5557) into C.
    final w = o.width.toDouble(), h = o.height.toDouble();
    _filter(
      filter,
      o.a,
      o.b,
      1,
      0,
      occlusionFilterScale(w, camera.p00, camera.far),
    );
    _filter(
      filter,
      o.b,
      o.c,
      0,
      1,
      occlusionFilterScale(h, camera.p11, camera.far),
    );
    occlusionDrawn = true;
  }

  static final gpu.Shader _fullscreen = baseShaderLibrary['FullscreenVertex']!;
  static final gpu.BufferView _quad = gpu.BufferView(
    gpu.gpuContext.createDeviceBufferWithCopy(
      ByteData.sublistView(
        Float32List.fromList([
          -1, -1, 1, -1, -1, 1, //
          -1, 1, 1, -1, 1, 1, //
        ]),
      ),
    ),
    offsetInBytes: 0,
    lengthInBytes: 6 * 2 * 4,
  );

  /// One FX_OcclusionFilter pass along (ax, ay) from [source] into [target]
  /// with that axis's [occlusionFilterScale].
  void _filter(
    gpu.Shader fragment,
    gpu.Texture source,
    gpu.Texture target,
    double ax,
    double ay,
    double scale,
  ) {
    final cb = gpu.gpuContext.createCommandBuffer();
    final pass = cb.createRenderPass(
      gpu.RenderTarget.singleColor(gpu.ColorAttachment(texture: target)),
    );
    pass.bindPipeline(resolvePipeline(_fullscreen, fragment));
    pass.setColorBlendEnable(false);
    bindVertexBufferCompat(pass, _quad, 6);
    final b = ShaderUniformBindings()
      ..setUniformBlockFromFloats('OcclusionFilterInfo', [
        ax,
        ay,
        scale,
        0,
        target.width.toDouble(),
        target.height.toDouble(),
        1 / target.width,
        1 / target.height,
      ])
      ..setTexture('occlusion_in', source, sampler: _nearestClamp);
    b.bind(pass, fragment, uniformTransients);
    drawCompat(pass, 6);
    rendererSubmissions.submit(cb);
  }

  /// This frame's values to the receivers: the info texture always, the
  /// caster count, light intensity and direction when they change.
  void _push({int? casters}) {
    final shadow = Vector4(
      (casters ?? count).toDouble(),
      1,
      light.intensity,
      0,
    );
    final toward = -light.direction;
    final shadowChanged = _lastShadow != shadow;
    final towardChanged = _lastToward != toward;
    _lastShadow = shadow;
    _lastToward = toward;
    final nearest = gpu.SamplerOptions(
      minFilter: gpu.MinMagFilter.nearest,
      magFilter: gpu.MinMagFilter.nearest,
      mipFilter: gpu.MipFilter.nearest,
    );
    for (final r in _receivers) {
      final p = r.material.parameters
        ..setTexture('tt_shadow_info', info, sampler: nearest);
      if (shadowChanged) {
        p.setVec4(
          'shadow',
          Vector4(shadow.x, 1, light.intensity, r.doublesided),
        );
      }
      if (towardChanged) {
        p.setVec4(
          'shadow_light',
          Vector4(toward.x, toward.y, toward.z, r.intensity),
        );
      }
    }
  }

  /// The caster's box corners in the Telltale frame (sp3e3 Q1): skinned —
  /// every palette sphere with vertices through its bone's skinning matrix in
  /// the agent's root space, hidden meshes included; rigid (or no palette
  /// contributed) — the union of the stored mBoundingBoxes; then the 8
  /// corners in the exe's order through the agent's world transform.
  List<Vector3>? _corners(_Caster c) {
    final f = Matrix4.diagonal3Values(1, 1, -1);
    // The agent's render root: its world transform × the render scale
    // (diagonal, so the same in either frame).
    final agent =
        c.node.globalTransform *
        Matrix4.diagonal3(scaleOf?.call(c.agent) ?? Vector3(1, 1, 1));
    if (agent.determinant().abs() < 1e-12) {
      if (_warnedDegenerate.add(c.agent)) {
        warn?.call(
          'look: shadow caster ${c.agent} has a degenerate transform; '
          'its map is not drawn',
        );
      }
      return null;
    }
    (Vector3, Vector3)? box;
    if (c.bones.isNotEmpty) {
      final toAgent = Matrix4.inverted(agent);
      // Telltale mesh space → flutter mesh space (F) → skinned world →
      // the agent's root space (flutter frame) → Telltale (F).
      final b = paletteBox(
        [for (final m in c.meshes) ...m.palettes],
        (bone) => switch (c.bones[bone]) {
          (final j, final inv) => f * toAgent * j.globalTransform * inv * f,
          _ => null,
        },
      );
      box = b;
    }
    if (box == null) {
      Vector3? mn, mx;
      for (final m in c.meshes) {
        if (mn == null || mx == null) {
          mn = m.min.clone();
          mx = m.max.clone();
        } else {
          Vector3.min(mn, m.min, mn);
          Vector3.max(mx, m.max, mx);
        }
      }
      if (mn == null || mx == null) return null;
      box = (mn, mx);
    }
    debugBoxes[c.agent] = box;
    // The agent's world transform in the Telltale frame (F·M·F).
    return exeCorners(box.$1, box.$2, f * agent * f);
  }

  /// Whether [c]'s box is wholly outside one side of the camera's view
  /// (or behind it).
  bool _outOfView(_Caster c, Matrix4 vp) {
    final corners = _corners(c);
    if (corners == null) return false;
    var left = 0, right = 0, below = 0, above = 0, behind = 0;
    for (final t in corners) {
      // Telltale frame → flutter_scene's (z mirrored).
      final p = vp.transform(Vector4(t.x, t.y, -t.z, 1));
      if (p.w <= 0) {
        behind++;
        continue;
      }
      if (p.x < -p.w) left++;
      if (p.x > p.w) right++;
      if (p.y < -p.w) below++;
      if (p.y > p.w) above++;
    }
    final n = corners.length;
    return behind == n || left == n || right == n || below == n || above == n;
  }

  static bool _visible(Node n) {
    Node? c = n;
    while (c != null) {
      if (!c.visible) return false;
      c = c.parent;
    }
    return true;
  }

  /// Each caster's render items (those in its own subtree, not under another
  /// agent), skins and palette bones, from the render layer's [items].
  void _collect(List<RenderItem> items) {
    final byNode = <Node, _Caster>{};
    for (final c in _casters) {
      c.items.clear();
      c.skins.clear();
      c.bones.clear();
      byNode[c.node] = c;
    }
    for (final it in items) {
      var n = it.sourceNode is Node ? it.sourceNode! as Node : null;
      while (n != null) {
        if (byNode[n] case final c?) {
          c.items.add(it);
          break;
        }
        if (_agentNodes.contains(n)) break;
        n = n.parent;
      }
    }
    for (final c in _casters) {
      _skins(c.node, c.node, _agentNodes, c.skins);
      for (final sk in c.skins) {
        for (final (i, j) in sk.joints.indexed) {
          if (j == null) continue;
          final entry = (j, sk.inverseBindMatrices[i]);
          c.bones[j.name] = entry;
          c.bones[symbolOf(j.name)] = entry;
        }
      }
    }
  }

  static void _skins(Node n, Node root, Set<Node> agents, List<Skin> out) {
    if (!identical(n, root) && agents.contains(n)) return;
    final s = n.skin;
    if (s != null && !out.contains(s)) out.add(s);
    for (final c in n.children) {
      _skins(c, root, agents, out);
    }
  }
}

/// The occlusion buffer's targets at one render size: [a] the pass's output
/// (RGBA32F: depth, packed depth, n.x, occlusion), [b] the horizontal
/// filter's, [c] the vertical one's (RT10 as receivers read it: RGBA8).
class _OcclusionTargets {
  _OcclusionTargets(this.width, this.height)
    : a = _target(width, height, gpu.PixelFormat.r32g32b32a32Float),
      b = _target(width, height, gpu.PixelFormat.r32g32b32a32Float),
      c = _target(width, height, gpu.PixelFormat.r8g8b8a8UNormInt),
      depth = gpu.gpuContext.createTexture(
        gpu.StorageMode.deviceTransient,
        width,
        height,
        format: gpu.gpuContext.defaultDepthStencilFormat,
        enableRenderTargetUsage: true,
        enableShaderReadUsage: false,
      );
  final int width, height;
  final gpu.Texture a, b, c, depth;

  static gpu.Texture _target(int w, int h, gpu.PixelFormat f) =>
      gpu.gpuContext.createTexture(
        gpu.StorageMode.devicePrivate,
        w,
        h,
        format: f,
        enableRenderTargetUsage: true,
        enableShaderReadUsage: true,
      );
}

/// Whether `Scene.render(camera, canvas, viewport: [viewport], pixelRatio:
/// [pixelRatio])`, called next in this paint, re-presents the previous image
/// instead of drawing: flutter_scene's GPU pacing, with
/// [Scene.maxGpuFramesInFlight] frames still running (0.24.3's `holdFrame`,
/// scene.dart 2246–2258, for one screen view). Such a frame draws nothing new,
/// so its shadow maps would be wasted, and [TtShadows.render] would advance
/// the info ring and upload the skins' joint rings under frames still in
/// flight. Exact within one synchronous paint: completions arrive through the
/// event loop, and submissions made in between can't lower the count.
bool sceneHoldsFrame(Scene scene, ui.Rect viewport, {double? pixelRatio}) {
  if (scene.maxGpuFramesInFlight <= 0) return false;
  // The display-frame key renderViews will begin with (renders sharing it
  // pace together); setting it early changes nothing else.
  final scheduler = SchedulerBinding.instance;
  rendererSubmissions.beginFrame(
    scheduler.schedulerPhase == SchedulerPhase.persistentCallbacks
        ? scheduler.currentSystemFrameTimeStamp
        : null,
  );
  if (rendererSubmissions.priorFramesInFlight < scene.maxGpuFramesInFlight) {
    return false;
  }
  // It re-presents only a previous image of this frame's size.
  final dpr =
      pixelRatio ??
      ui.PlatformDispatcher.instance.implicitView?.devicePixelRatio ??
      1.0;
  final scale = dpr * scene.renderScale * scene.adaptiveRenderScale;
  final previous = scene.surface.lastSwapchainColorTexture(0);
  return previous != null &&
      previous.width == (viewport.width * scale).ceil() &&
      previous.height == (viewport.height * scale).ceil();
}
