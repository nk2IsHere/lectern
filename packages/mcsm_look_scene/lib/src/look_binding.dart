import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:mcsm_jobs/mcsm_jobs.dart' show lowerThreadQos, restoreThreadQos;
import 'package:mcsm_math/libm.dart' as libm;
import 'package:flutter_scene/fscene.dart';
import 'package:flutter_scene/gpu.dart' as gpu;
// The display-step format (flutter_scene P43) takes the engine's PixelFormat.
// ignore: implementation_imports
import 'package:flutter_scene/src/gpu/gpu.dart' as fgpu;
import 'package:flutter_scene/scene.dart';
// ignore: implementation_imports
import 'package:flutter_scene/src/render/pipeline_warm.dart';
// ignore: implementation_imports
import 'package:flutter_scene/src/render/render_scene.dart' show RenderItem;
// ignore: implementation_imports
import 'package:flutter_scene/src/render/viewport_camera.dart'
    show cullingFrustum;
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_slice_scene/mcsm_slice_scene.dart'
    show loadPace, telltaleCamera;
import 'package:vector_math/vector_math.dart';

import 'agent_bounds.dart';
import 'depth_of_field.dart';
import 'display_space.dart';
import 'glow.dart';
import 'gobo_color.dart';
import 'glow_mask.dart';
import 'materials.dart';
import 'outline.dart';
import 'post_color.dart';
import 'shadows.dart';
import 'tt_mesh_instancing.dart';
import 'shared_targets.dart';

part 'render_textures.dart';
part 'look_types.dart';
part 'look_attach.dart';
part 'look_textures.dart';
part 'look_variants.dart';
part 'look_update.dart';

/// A mesh node's alpha sort data: the sub field (set index + 2), whether it
/// draws a blended set, and whether it is a set split off its mesh.
final _sortKey = Expando<(int, bool, bool)>('alpha sort key');

/// Bumped by every write of [_sortKey] and change of a look's layered nodes
/// (LookBinding.update keeps each agent's blended nodes until it moves).
int _sortKeyVersion = 0;

/// Whether a TtMesh material draws on the alpha path (blend or add).
final _blendMaterial = Expando<bool>('TtMesh alpha path');

/// S1's look on a loaded slice: [attach] swaps every Telltale mesh material
/// for a TtMesh material before the root is mounted (flutter_scene picks up
/// no swap after mount); [update] feeds them GameApp.exe's per-frame
/// constants (lights, SH, exposure) after the scene binding has
/// applied the frame. The caller sets the scene up with [installTtLook]
/// (linear tone mapping, exposure 1, no environment, and the display-space
/// decode: S1 blends gamma values, research/2026-10-13/REPORT-crack-alpha.md).
class LookBinding {
  LookBinding._(
    this.frame,
    this._objects,
    this._nodes,
    this.shadows,
    this.glow,
    this._glowDraws,
    this._outlines,
    this._postScene,
    this._layered,
    this.bounds,
  );

  /// Every agent's render items and the box the exe bounds it by: the
  /// shadow maps' fits, and the view culling of skinned agents
  /// ([beforeRender]).
  final AgentBounds bounds;

  /// After `Scene.update`, before `Scene.render` (both on [scene], this
  /// look's): the agents' boxes for this frame; with [viewProjection] (the
  /// render camera's, flutter_scene frame), the skinned agents wholly out of
  /// its view leave the colour pass (flutter_scene can't bound a posed
  /// skinned mesh: unculledSkinned; such an agent draws no pixel), then the
  /// shadow maps and the occlusion buffer. Call [afterRender] once the scene
  /// rendered.
  ///
  /// [cameraAgent] is the camera agent the view renders with (default: the
  /// last [update]'s active camera): the agents in its `Exclude Agents`
  /// leave the view's passes too (AgentLook.excludeAgents).
  void beforeRender(
    Scene scene, {
    Matrix4? viewProjection,
    String? cameraAgent,
  }) {
    final sw = onLap == null ? null : (Stopwatch()..start());
    afterRender();
    bounds.beginFrame(scene.renderScene);
    _exclude(cameraAgent ?? _activeCamera);
    if (viewProjection != null) {
      final frustum = cullingFrustum(viewProjection);
      for (final b in bounds.bodies) {
        if (b.bounded.isEmpty || !bounds.outside(b, frustum)) continue;
        for (final it in b.bounded) {
          if (it.layers == 0) continue;
          _viewCulled.add((it, it.layers));
          // The colour pass skips an item off its view's layers.
          it.layers = 0;
        }
      }
    }
    if (onLap case final f? when sw != null) {
      f('look.viewCull', sw.elapsedMicroseconds / 1000);
      f('count.viewCulled', _viewCulled.length.toDouble());
    }
    glow?.beginFrame();
    if (shadows case final s?) {
      // With the depth prepass running this frame (depth of field), the
      // occlusion pass draws the prepass's linear depth too (flutter_scene
      // P15), as the exe's G-buffer holds it.
      scene.depthPrepassOverride ??= s.prepassOverride;
      s.mergeWithPrepass = scene.customPassesWantDepth;
      s.render(scene, viewProjection: viewProjection);
    }
  }

  /// The items [beforeRender] took out of the colour pass get their layers
  /// back (the scene's pre-pass refreshes them each update as well).
  void afterRender() {
    bounds.live = false;
    for (final (it, layers) in _viewCulled) {
      it.layers = layers;
    }
    _viewCulled.clear();
  }

  final _viewCulled = <(RenderItem, int)>[];

  /// The last [update]'s active camera agent.
  String? _activeCamera;

  /// The texture instances' render targets by `agent|stem`
  /// (render_textures.dart).
  final _renderTargets = <String, _RenderTarget>{};
  final _renderWarned = <String>{};

  /// Renders this frame's render-to-texture targets (render_textures.dart:
  /// texture instances with a `Render Camera`), each into its texture
  /// through this look's passes, and binds them to the sets that sample
  /// them. Call after `Scene.update` and before the frame's own
  /// [beforeRender]; [aspect] is the window's (the frame viewport's), the
  /// exe's default camera aspect; [sceneName] is this look's scene (a target
  /// naming another scene isn't drawn).
  void renderTextures(
    Scene scene, {
    required double aspect,
    String? sceneName,
  }) => _renderTextures(scene, aspect: aspect, sceneName: sceneName);

  /// Takes the agents [camera]'s `Exclude Agents` names out of the view's
  /// passes until [afterRender] (their items' layers to 0, as the view
  /// culling does): the exe appends a view to every render-list entry but
  /// those its camera excludes (0x481860 → 0x5f9d90), one entry per agent.
  void _exclude(String? camera) {
    if (camera == null) return;
    final names = frame.agent(camera).excludeAgents;
    if (names.isEmpty) return;
    for (final n in names) {
      final b = bounds.byAgent[n] ?? _bodyBySymbol(n);
      if (b == null) continue;
      for (final it in b.items) {
        if (it.layers == 0) continue;
        _viewCulled.add((it, it.layers));
        it.layers = 0;
      }
    }
  }

  AgentBody? _bodyBySymbol(String name) {
    for (final b in bounds.bodies) {
      if (namesAgent(name, b.agent)) return b;
    }
    return null;
  }

  /// Builds every render pipeline [scene] (this look's) can draw with
  /// before it is shown: the cost lands at the scene switch, under the
  /// game's black-out, where S1 pays its loading (INFERRED: a D3D9 game
  /// creates its shaders when it loads their resources; not traced). Metal compiles a shader library the first
  /// time a pipeline uses it and a pipeline state the first time a draw
  /// uses it, each blocking the UI thread (tens to hundreds of ms on a cold
  /// shader cache): one offscreen frame, thrown away (flutter_scene P6),
  /// draws every item wherever it is, the shadow maps and occlusion buffer,
  /// the glow mask, and each TtMesh set also in the variants its alpha mode
  /// may switch it to (opaque, blend, blend with depth write, add), once
  /// per vertex shader and culling. Nothing it draws reaches a shown frame:
  /// its region is smaller than any view, so no paced frame re-presents it.
  Future<void> prewarm(
    Scene scene, {
    double width = 0,
    double height = 0,
  }) async {
    final byMaterial = Map<Material, _Draw>.identity();
    for (final o in _objects) {
      for (final d in o.draws) {
        byMaterial[d.material] = d;
      }
    }
    final protos = <(String, bool), PreprocessedMaterial>{};
    for (final d in byMaterial.values) {
      for (final asset in _ttAssets) {
        final k = (asset, d.material.doubleSided);
        if (asset == d.asset || protos.containsKey(k)) continue;
        protos[k] = await _warmPrototype(asset, d.material.doubleSided);
      }
    }
    final seen = <(Object, String, bool, String)>{};
    Iterable<Material> alternates(RenderItem item, Material material) sync* {
      final d = byMaterial[material];
      if (d == null) return;
      final g = item.geometry;
      for (final asset in _ttAssets) {
        if (asset == d.asset) continue;
        final sided = d.material.doubleSided;
        // ignore: invalid_use_of_internal_member
        final variant = g.materialVertexVariant;
        if (!seen.add((g.vertexShader, variant, sided, asset))) {
          continue;
        }
        yield protos[(asset, sided)]!;
      }
    }

    // A scene whose every item draws through pipelines an earlier warm-up
    // built (the same vertex stage, variant, culling, and fragment shader;
    // a TtMesh draw's alternates go with its vertex stage) has nothing to
    // build: its warm-up frame would only encode (perf: tens of ms at each
    // scene switch, the recap's Ep101 copies sharing their materials).
    scene.update(0.0);
    (Object, Object?, bool, Object, bool, bool) keyOf(RenderItem it) => (
      it.geometry.vertexShader,
      // ignore: invalid_use_of_internal_member
      it.geometry.materialVertexVariant,
      it.material.doubleSided,
      byMaterial.containsKey(it.material)
          ? _ttAssets
          : it.material.fragmentShader,
      it.material.isOpaque(),
      it.instanceTransforms != null,
    );
    final keys = {for (final it in scene.renderScene.items) keyOf(it)};
    final camera = PerspectiveCamera();
    final size = ui.Size(width > 0 ? width : 1280, height > 0 ? height : 720);
    // The occlusion buffer's targets come with the first render size.
    if (_screenWidth <= 0) setScreen(size.width, size.height);
    if (keys.isNotEmpty && _warmedKeys.containsAll(keys)) return;
    // FX_PostColor runs once the scene's first update gives it a pass.
    final post = postColor;
    final postWas = post?.warm();
    final dofWas = dof?.warm();
    PipelineWarm.alternates = alternates;
    try {
      await scene.warmUp(
        [RenderView(camera: camera)],
        includeOffscreen: true,
        beforeRender: () {
          // Only the items with pipelines no warm-up built yet draw (the
          // frame's update refreshed the items; the next one restores them).
          for (final it in scene.renderScene.items) {
            if (_warmedKeys.contains(keyOf(it))) it.primitiveVisible = false;
          }
          shadows?.render(
            scene,
            viewProjection: camera.getViewTransform(size),
            cullToView: false,
          );
        },
      );
    } finally {
      PipelineWarm.alternates = null;
      if (post != null && postWas == false) post.enabled = false;
      if (dofWas == false) dof!.enabled = false;
    }
    _warmedKeys.addAll(keys);
  }

  /// The pipeline keys warm-ups built so far (every look's).
  static final _warmedKeys = <(Object, Object?, bool, Object, bool, bool)>{};

  static final _ttAssets = [
    for (final (blend, additive, depthWrite) in const [
      (false, false, false),
      (true, false, false),
      (true, false, true),
      (true, true, false),
    ])
      ttMeshMaterialAsset(
        blend: blend,
        additive: additive,
        depthWrite: depthWrite,
      ),
  ];

  /// A TtMesh material per variant and culling, shared by every look: only
  /// its shaders and states matter to a pipeline.
  static final _prototypes = <(String, bool), Future<PreprocessedMaterial>>{};
  static Future<PreprocessedMaterial> _warmPrototype(
    String asset,
    bool doubleSided,
  ) => _prototypes[(asset, doubleSided)] ??= () async {
    final m = await loadTtMaterial(
      blend: asset != ttMeshMaterialAsset(blend: false),
      additive: asset == ttMeshMaterialAsset(blend: true, additive: true),
      depthWrite: asset == ttMeshMaterialAsset(blend: true, depthWrite: true),
    );
    m.doubleSided = doubleSided;
    return m;
  }();

  /// Problems worth a log line (attach's `warn`).
  void Function(String)? warn;

  Future<List<_Object>> Function(Node sub, Iterable<String> glbFiles)?
  _attachMore;
  Future<List<_Object>> Function(
    Node sub,
    String agent,
    Node agentNode,
    Iterable<String> glbFiles,
  )?
  _attachUnder;

  /// A mesh subtree [sub] the game adds under an existing [agent]'s node at
  /// run time ("D3D Mesh" set to a mesh it didn't load): its meshes take
  /// S1's materials as the agent's. Call before [sub] is added to the
  /// mounted scene.
  Future<void> attachUnder(
    Node sub,
    String agent,
    Node agentNode,
    Iterable<String> glbFiles,
  ) async {
    final f = _attachUnder;
    if (f == null) return;
    _objects.addAll(await f(sub, agent, agentNode, glbFiles));
    _palettes = null;
  }

  /// An agent the game created at run time ([sub], realized the way the
  /// slice's scene documents realize theirs, under its `telltale.agent`
  /// node): its meshes take S1's materials, read from [glbFiles] (absolute
  /// paths), and its look is updated with the others. Call before [sub] is
  /// added to the mounted scene.
  Future<void> attachAgent(Node sub, Iterable<String> glbFiles) async {
    final more = _attachMore;
    if (more == null) return;
    _objects.addAll(await more(sub, glbFiles));
    _palettes = null;
  }

  /// A light agent the game created at run time (its node is [attachAgent]'s
  /// [sub]): it lights its groups' objects from now on (LookFrame.addLight).
  void addLight(String name) => frame.addLight(name);

  /// A runtime light destroyed.
  void removeLight(String name) => frame.removeLight(name);

  /// A runtime agent destroyed ([sub], as [attachAgent] took it): its
  /// objects, render-order nodes, glow draws and named nodes leave the look.
  void detachAgent(Node sub) {
    bool under(Node? n) {
      for (Node? c = n; c != null; c = c.parent) {
        if (identical(c, sub)) return true;
      }
      return false;
    }

    _objects.removeWhere((o) => under(o.agentNode));
    _palettes = null;
    for (final nodes in _layered.values) {
      nodes.removeWhere(under);
    }
    _layered.removeWhere((_, nodes) => nodes.isEmpty);
    _sortKeyVersion++;
    _glowDraws.removeWhere((e) => under(e.$2.node));
    _nodes.removeWhere((_, n) => under(n));
  }

  /// Each agent's mesh nodes, whose renderOrder is its Render Layer.
  final Map<String, List<Node>> _layered;

  /// What [update] last ordered each agent's [_layered] nodes from: the
  /// sort keys' version, the layer, the node count and its blended nodes
  /// with their sub keys.
  final _layerKept =
      <
        String,
        ({int version, double layer, int count, List<(Node, int)> blended})
      >{};

  /// The scene whose FX_PostColor pass ([applyTtLook] adds it, before or
  /// after [attach]) this binding drives each [update].
  final Scene? _postScene;
  TtPostColor? _post;

  /// The FX_PostColor pass this binding drives (null until [applyTtLook]
  /// ran on the post scene, or without one).
  TtPostColor? get postColor {
    final s = _postScene;
    return _post ??= s == null ? null : ttPostColorOf(s);
  }

  /// FX Color's plane (sColorPlaneColor) as of the last [update]: the
  /// scene's, or the active camera's override.
  Vector4 colorPlaneNow = Vector4.zero();

  final List<_Outline> _outlines;

  /// The outline hulls carrying the outline material.
  int get outlines => _outlines.length;

  /// The hulls whose draw condition held in the last update (Render Color
  /// Write × Render Toon Outline × bit 21, REPORT-outline §2.2).
  int outlineDraws = 0;

  /// The render viewport's width / height (the outline's P00).
  double _aspect = 16 / 9;

  /// The render size: the shadow receivers' sRandomLookup step and the
  /// outline's aspect.
  void setScreen(double width, double height) {
    _aspect = width / height;
    _screenWidth = width;
    _screenHeight = height;
    shadows?.setScreen(width, height);
  }

  /// S1's depth of field (registered after [glow] on the 3D scene; null
  /// without one). [update] sets it from the render camera's / scene's keys.
  TtDepthOfField? dof;

  /// Passes of the frame's own views that a render-to-texture view doesn't
  /// run (the host's SMAA; with [glow] and [dof]): the exe renders a render
  /// texture with the main passes only (0x685150 renders passes 3–6 through
  /// 0x65a680; the glow pass, pass 8, and the post chain belong to the
  /// frame, 0x482ba0).
  final frameOnlyPasses = <CustomRenderPass>[];

  /// The exe's render quality level (0x46d100: 0 top, 1 the lower levels;
  /// docs/formats/visual.md "Render Quality"). The look applies the switches
  /// it models: the DOF chain's constants and target sizes.
  int get renderQuality => dof?.quality ?? 0;
  set renderQuality(int level) {
    dof?.quality = level;
  }

  /// S1's glow pass, registered on the scene when any material glows (null
  /// otherwise, or without a scene).
  final TtGlow? glow;
  final List<(String, _Draw)> _glowDraws;

  /// The type-3 light's per-caster maps (null without one).
  final TtShadows? shadows;

  final LookFrame frame;
  final List<_Object> _objects;

  /// Counts look updates: each group's sphere is merged once per update.
  int _boundFrame = 0;
  final Map<String, Node> _nodes;
  double _exposure = 1;

  /// The active camera's 2^Exposure as of the last [update].
  double get exposure => _exposure;

  /// The active camera's FX Color keys as of the last [update] (null before
  /// a camera).
  CameraFxColor? cameraFx;

  /// The scene's fog (what particles fog with; they have no mesh override).
  ({bool enabled, double near, double far, Vector4 color}) get sceneFog {
    final s = frame.scene;
    return (
      enabled: s.fogEnabled,
      near: s.fogNear,
      far: s.fogFar,
      color: s.fogColor,
    );
  }

  int get objects => _objects.length;

  /// The light/SH parameters last packed for [agent]'s group [group] (tests).
  Map<String, Vector4>? debugPacked(
    String agent,
    String group, {
    bool lightmapped = false,
  }) => _packed['$agent|$group|$lightmapped'];

  /// The material constants last written to [agent]'s first draw (tests).
  Map<String, Vector4>? debugMaterialParams(String agent) {
    for (final o in _objects) {
      if (o.look.agent == agent && o.draws.isNotEmpty) {
        return o.draws.first.statics;
      }
    }
    return null;
  }

  final _packed = <String, Map<String, Vector4>>{};

  /// [update]'s per-object scratch: this frame's packing and the keys that
  /// changed.
  final _scratch = packLighting(
    ObjectLighting(
      const [],
      [for (var k = 0; k < 9; k++) Vector3.zero()],
      Vector3.zero(),
      null,
      false,
    ),
  );
  final _changed = <String>[];
  int get draws => _objects.fold(0, (n, o) => n + o.draws.length);

  /// Every look object as of the last [update], for the player's frame
  /// recorder (debug only; nothing is computed until it is iterated).
  Iterable<LookObjectView> debugObjects() sync* {
    for (final o in _objects) {
      yield LookObjectView(
        o.look,
        o.agentNode,
        o.packed,
        [for (final d in o.draws) d.material],
        shown: o.draws.any((d) {
          if (d.prim?.visible == false) return false;
          for (Node? n = d.node; n != null; n = n.parent) {
            if (!n.visible) return false;
          }
          return true;
        }),
      );
    }
  }

  /// [scene], when given, gets the glow pass (REPORT-glow §5.4).
  /// [postScene] (default [scene]): the scene whose FX_PostColor pass
  /// (research/2026-10-14/postfx) follows this look's scene keys.
  /// [glbs]: the slice-relative GLBs the root instances (one scene of an
  /// episode slice); null: every GLB in `meshes/` and `rigs/`.
  /// (The body is in look_attach.dart.)
  static Future<LookBinding> attach(
    Node root,
    LookFrame frame, {
    required void Function(String) warn,
    Scene? scene,
    Scene? postScene,
    Iterable<String>? glbs,
  }) => _LookAttach.attach(
    root,
    frame,
    warn: warn,
    scene: scene,
    postScene: postScene,
    glbs: glbs,
  );

  /// The texture a set draws: its instance's `<stem> - Texture` key when a
  /// chore set it, else the Shader* override, else its own. Both writers
  /// end in the same callback (0x6a4790 → 0x6a0870), last one wins; a set
  /// key winning covers S1's data (INFERRED).
  static String? _textureFor(AgentLook look, _Draw d) =>
      look.textureKey(d.tt.diffuseTexture) ??
      look.textureKey(d.tt.diffuseFile) ??
      d.overrideTexture;

  final _swapped = <String, Future<gpu.Texture?>>{};
  final _missing = <String>{};

  /// The agent's `Render LightEnv Node` joint (0x6a8570 → 0x690710): looked
  /// up by name or Symbol (slice joints carry their Symbol as the name) in
  /// the agent's own rig, not in agents attached under it; null → the agent
  /// node (the exe's fallback, 0x6a864b).
  static Node? _findLightEnvNode(Node? agentNode, String name) {
    Node? find(Node n) {
      if (isLightEnvNode(n.name, name)) return n;
      for (final c in n.children) {
        final isAgent = c.getComponents<ForeignComponent>().any(
          (f) => f.spec.type == 'telltale.agent',
        );
        if (isAgent) continue;
        final f = find(c);
        if (f != null) return f;
      }
      return null;
    }

    return agentNode == null ? null : find(agentNode);
  }

  /// sMaterialEmissiveIntensity = 2 × the emissive texture instance's
  /// "Light Intensity Emissive" (default 1; 0x668b35, callback 0x69e1e0;
  /// research/2026-10-10/sp3e2/REPORT-shadows-specular.md "Texture fields").
  static const emissiveIntensity = 2.0;

  static final _lightMapSampler = gpu.SamplerOptions(
    minFilter: gpu.MinMagFilter.linear,
    magFilter: gpu.MinMagFilter.linear,
    widthAddressMode: gpu.SamplerAddressMode.clampToEdge,
    heightAddressMode: gpu.SamplerAddressMode.clampToEdge,
  );
  static final _emissiveSampler = gpu.SamplerOptions(
    minFilter: gpu.MinMagFilter.nearest,
    magFilter: gpu.MinMagFilter.nearest,
  );

  /// The environment and normal maps: point sampled and wrapping like the
  /// diffuse (every Ep101/102 one is a nearest, repeat T3Texture).
  static final _auxSampler = gpu.SamplerOptions(
    minFilter: gpu.MinMagFilter.nearest,
    magFilter: gpu.MinMagFilter.nearest,
    mipFilter: gpu.MipFilter.nearest,
    widthAddressMode: gpu.SamplerAddressMode.repeat,
    heightAddressMode: gpu.SamplerAddressMode.repeat,
  );

  /// The alpha mode [tt] draws with under [look]'s keys now.
  static int _modeOf(TtMaterial tt, AgentLook look) => drawAlphaMode(
    tt,
    instanceMode: look.textureInstance(tt.diffuseTexture).alphaMode,
    forced: look.alphaForced,
  );

  static DrawBlend _blendOf(TtMaterial tt, AgentLook look) =>
      _kindOf(tt, _modeOf(tt, look), look);

  /// The draw's blend for alpha [mode]. An opaque draw goes on the alpha
  /// path (alpha 1, the one flutter_scene pass sorted by Render Layer and
  /// depth, whose blend material writes alpha 1 without VAR_ALPHA) when the
  /// exe draws it in Main_Alpha ([drawsOnAlphaPath], draw builder
  /// 0x6a2005: a mode other than 0/3 before the demotion of modes 1–3, or
  /// the agent's alpha-path flag [AgentLook.alphaPath]: Render Constant
  /// Alpha set, or Force As Alpha), or with `Render Depth Test` false (the
  /// pass that draws a material with its own depth test). Ep102's Next
  /// Time On fill (layer 1) at Constant Alpha 1 hides the layer-0 logo; the
  /// Ep103 Witherstorm (Force As Alpha, layer −2) covers the clouds
  /// (layer −5) [ORACLE 2026-10-24].
  static DrawBlend _kindOf(TtMaterial tt, int mode, AgentLook look) {
    final k = drawBlendOf(mode);
    if (k != DrawBlend.opaque) return k;
    final alphaPath =
        !look.renderDepthTest ||
        drawsOnAlphaPath(
          tt,
          instanceMode: look.textureInstance(tt.diffuseTexture).alphaMode,
          forced: look.alphaForced,
          agentAlphaPath: look.alphaPath,
        );
    return alphaPath ? DrawBlend.blend : k;
  }

  /// The TtMesh variant for [kind] (the blend path's depth write follows
  /// the agent's effDWA).
  static String _assetFor(DrawBlend kind, AgentLook look) {
    final path = ttMeshMaterialAsset(
      blend: kind != DrawBlend.opaque,
      additive: kind == DrawBlend.add,
      depthWrite: kind == DrawBlend.blend && look.blendDepthWrite,
    );
    // The blend fmat under its own blend equation (multiply, subtract) or
    // with no depth test is a variant of its own.
    return '$path${ttBlendEquation(kind) == null ? '' : '#${kind.name}'}'
        '${look.renderDepthTest || kind == DrawBlend.opaque ? '' : '#nodepth'}';
  }

  /// Stage duplicates: two agents in the same place showing the same
  /// blocks (Ep104's `obj_redstoneMachineCowapultLauncherWitherCBlocks`, the
  /// build animation's 200 block meshes, and `obj_redstoneMachineLauncherWitherC`,
  /// the assembled launcher, both shown 583.8–598.9 s), whose faces are
  /// exactly coplanar. The exe's 24-bit depth makes such faces tie, and the
  /// tie settles the same way every frame: the agent first in the scene's
  /// agent list wins (ORACLE 2026-10-26, VM 1: the Blocks agent, index 184,
  /// over the launcher, 186, seen from the user's view and from above, so not
  /// by depth order). Our float depth interpolates the two triangulations
  /// to values a step apart, so the winner changed pixel by pixel as the
  /// camera moved: the obsidian pattern switched every frame (run
  /// 20261025-082517 dump 5). Each later duplicate's opaque sets draw one
  /// depth layer behind the one before it (a sub-pixel offset). Duplicates:
  /// rigid (unskinned) agents whose root transforms are equal, whose world
  /// boxes overlap by more than half, that share a diffuse texture but no
  /// mesh, skipping level-sized meshes (over 60 m across).
  static void _assignCoplanarLayers(
    Iterable<_Object> objects,
    Map<String, int> agentIndex,
  ) {
    final draws = <String, List<_Draw>>{};
    final roots = <String, Node>{};
    for (final o in objects) {
      for (final d in o.draws) {
        (draws[d.agent] ??= []).add(d);
        if (o.agentNode case final n?) roots[d.agent] = n;
      }
    }
    final boxes = <(String, int, Matrix4, Vector3, Vector3)>[];
    // Each agent's mesh stems and diffuse textures: a duplicate shows the
    // same blocks through other meshes (copies of one prop, which share
    // their meshes, are spawned together and moved apart).
    String stem(_Draw d) {
      final i = d.tt.name.indexOf('#');
      return i < 0 ? d.tt.name : d.tt.name.substring(0, i);
    }

    final meshes = {
      for (final MapEntry(key: a, value: ds) in draws.entries)
        a: {for (final d in ds) stem(d)},
    };
    final textures = {
      for (final MapEntry(key: a, value: ds) in draws.entries)
        a: {for (final d in ds) ?d.tt.diffuseTexture},
    };
    final c = Vector3.zero(), w = Vector3.zero();
    for (final MapEntry(key: agent, value: ds) in draws.entries) {
      final root = roots[agent];
      final index = agentIndex[agent];
      if (root == null || index == null || index < 0) continue;
      // Rigid props only: skinned agents (crowds, bats, endermen) often
      // share a spawn point and then move.
      if (ds.any((d) => d.tt.family == Family.skinned || d.node.skin != null)) {
        continue;
      }
      final lo = Vector3.all(double.infinity);
      final hi = Vector3.all(double.negativeInfinity);
      for (final d in ds) {
        final b = d.prim?.geometry.localBounds;
        if (b == null) continue;
        final m = d.node.globalTransform;
        for (var i = 0; i < 8; i++) {
          c.setValues(
            i & 1 == 0 ? b.min.x : b.max.x,
            i & 2 == 0 ? b.min.y : b.max.y,
            i & 4 == 0 ? b.min.z : b.max.z,
          );
          m.transformed3(c, w);
          Vector3.min(lo, w, lo);
          Vector3.max(hi, w, hi);
        }
      }
      if (!lo.x.isFinite || (hi - lo).length > 60) continue;
      boxes.add((agent, index, root.globalTransform.clone(), lo, hi));
    }
    boxes.sort((a, b) => a.$2.compareTo(b.$2));
    double volume(Vector3 lo, Vector3 hi) =>
        math.max(0.0, hi.x - lo.x) *
        math.max(0.0, hi.y - lo.y) *
        math.max(0.0, hi.z - lo.z);
    bool sameRoot(Matrix4 a, Matrix4 b) {
      for (var i = 0; i < 16; i++) {
        if ((a.storage[i] - b.storage[i]).abs() > 1e-4) return false;
      }
      return true;
    }

    final layer = <String, int>{};
    for (var j = 0; j < boxes.length; j++) {
      final (agent, _, root, lo, hi) = boxes[j];
      var l = 0;
      for (var i = 0; i < j; i++) {
        final (other, _, oRoot, oLo, oHi) = boxes[i];
        if (!sameRoot(root, oRoot)) continue;
        if (meshes[agent]!.any(meshes[other]!.contains)) continue;
        if (!textures[agent]!.any(textures[other]!.contains)) continue;
        final iLo = Vector3.copy(lo)
          ..setValues(
            math.max(lo.x, oLo.x),
            math.max(lo.y, oLo.y),
            math.max(lo.z, oLo.z),
          );
        final iHi = Vector3.zero()
          ..setValues(
            math.min(hi.x, oHi.x),
            math.min(hi.y, oHi.y),
            math.min(hi.z, oHi.z),
          );
        final inter = volume(iLo, iHi);
        final union = volume(lo, hi) + volume(oLo, oHi) - inter;
        if (union <= 0 || inter / union <= 0.5) continue;
        l = math.min(l, (layer[other] ?? 0) - 1);
      }
      if (l == 0) continue;
      layer[agent] = math.max(l, -8);
    }
    for (final MapEntry(key: agent, value: l) in layer.entries) {
      for (final d in draws[agent]!) {
        d.coplanarLayer = l;
        for (final m in d.variants.values) {
          m.depthLayer = l;
        }
        d.material.depthLayer = l;
      }
    }
  }

  static bool _isOpaqueAsset(String asset) =>
      asset == ttMeshMaterialAsset(blend: false);

  /// Whether [d] draws into the glow mask under [look]: a glow (the
  /// material's or its texture instance's) or an emissive map on the
  /// opaque path.
  static bool _glows(_Draw d, AgentLook look) {
    d.readKeys(look);
    return d.glow(look) > 0 ||
        (d.emissiveMap != null && _isOpaqueAsset(d.asset));
  }

  /// sRandomLookup, for receivers whose opaque variant loads after attach.
  gpu.Texture? _randomLookup;
  double _screenWidth = 0, _screenHeight = 0;

  /// The centre of [nodes]' world bounds (an agent's mesh nodes; their
  /// first node's origin when no mesh is bounded), null without nodes: the
  /// alpha key's depth is its view depth (along the camera's forward from
  /// the eye), clamped to 0–200 units.
  static Vector3? _agentMid(List<Node> nodes) {
    // The corners go through scratch vectors (the same float32 steps as a
    // new Vector3 per corner; perf: 8 allocations per primitive per blended
    // agent each frame).
    var lo = _depthLo..setValues(
          double.infinity,
          double.infinity,
          double.infinity,
        ),
        hi = _depthHi..setValues(
          double.negativeInfinity,
          double.negativeInfinity,
          double.negativeInfinity,
        );
    final corner = _depthCorner, c = _depthPoint;
    var any = false;
    for (final n in nodes) {
      final m = n.globalTransform;
      for (final p in n.mesh?.primitives ?? const <MeshPrimitive>[]) {
        final b = p.geometry.localBounds;
        if (b == null) continue;
        for (var i = 0; i < 8; i++) {
          corner.setValues(
            i & 1 == 0 ? b.min.x : b.max.x,
            i & 2 == 0 ? b.min.y : b.max.y,
            i & 4 == 0 ? b.min.z : b.max.z,
          );
          m.transformed3(corner, c);
          Vector3.min(lo, c, lo);
          Vector3.max(hi, c, hi);
          any = true;
        }
      }
    }
    if (!any) {
      if (nodes.isEmpty) return null;
      lo = nodes.first.globalTransform.getTranslation();
      hi = lo;
    }
    return (lo + hi)..scale(0.5);
  }

  final _depthKept = <String, _KeptMid>{};

  static final _depthLo = Vector3.zero(),
      _depthHi = Vector3.zero(),
      _depthCorner = Vector3.zero(),
      _depthPoint = Vector3.zero();

  /// Microseconds spent in [update] phases (refresh, lights,
  /// solve, apply) and the frames counted.
  final timing = List<int>.filled(4, 0);
  int timedFrames = 0;

  /// One frame, after the scene binding applied the runtime's state.
  /// [camera] is the camera the frame renders with (the outline's push
  /// needs its projection).
  /// [dt] is not read (the light composer runs in the game).
  /// Draw nodes whose sets go through a D3DMesh local transform palette
  /// entry (TtMaterial.localTransform), with their agent and its node;
  /// rebuilt from the objects after an attach or detach.
  Map<Node, ({String agent, LocalTransformEntry entry, Node agentNode})>?
  _palettes;

  var _rebuilt = 0;

  /// Bumped by [applyTextures] (it moves sets' texture overrides and
  /// visibility, which [_updateObject] applies).
  int _textureVersion = 0;

  /// [preApply]'s next object, and whether it finished.
  int _preCursor = 0;
  bool _preDone = false;

  /// Whether [preApply] (or an [update]) did the first update's work.
  bool get preApplied => _preDone;

  static const _lapNames = [
    'look.refresh',
    'look.lights',
    'look.solve',
    'look.apply',
  ];

  /// Each frame's sub-laps (`look.refresh`, `look.lights`, `look.solve`,
  /// `look.apply`) in ms, for the player's profiler.
  void Function(String name, double ms)? onLap;

  /// The last update's frame-wide material inputs.
  List<Object?>? _frameInputs;

  /// The FX Color plane the materials' `color_plane` was last written from.
  final _lastPlane = Vector4.zero();
  static final _zero4 = Vector4.zero();

  static bool _sameInputs(List<Object?>? a, List<Object?> b) {
    if (a == null || a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// [tt]'s material constants under the agent's [look] and the [scene]'s
  /// keys this frame.
  static SpecParams _spec(TtMaterial tt, AgentLook look) => specularParams(
    materialColor: tt.specularColor,
    power: tt.specularPower,
    reflectivity: tt.reflectivity,
    agent: look,
  );

  static Map<String, Vector4> _constants(
    TtMaterial tt,
    AgentLook look,
    SceneLook scene,
    double exposure,
    SpecParams spec,
    bool specOn, [
    Vector4? colorPlane,
  ]) => _constantsFor(
    tt,
    look,
    scene,
    exposure,
    spec,
    specOn,
    colorPlane,
    mode: _modeOf(tt, look),
    instance: look.textureInstance(tt.diffuseTexture),
    emissiveKey: 1,
  );

  static Map<String, Vector4> _constantsFor(
    TtMaterial tt,
    AgentLook look,
    SceneLook scene,
    double exposure,
    SpecParams spec,
    bool specOn,
    Vector4? colorPlane, {
    required int mode,
    required TextureInstanceKeys instance,
    required double emissiveKey,
  }) {
    final m = _materialConstants(
      tt,
      look,
      scene,
      exposure,
      colorPlane,
      mode,
      instance,
      emissiveKey,
    );
    final c = spec.color;
    // A specular variant lights per pixel, skinned or not (S2 §2); so does
    // BUMP_TEXTURE (ps 295: the lights take the bumped normal).
    if (specOn || tt.normalMap != null) m['mode']!.y = 1;
    m['aux'] = surfaceMapParams(tt);
    final detail = detailParams(tt, look);
    m['detail_xform'] = detail.xform;
    m['detail_move'] = detail.move;
    m['spec'] = Vector4(spec.a, spec.b, spec.intensity, specOn ? 1 : 0);
    m['spec_color'] = Vector4(c.x, c.y, c.z, 0);
    return m;
  }

  /// [tt]'s constants for alpha [mode] (drawAlphaMode; default the set's
  /// under [look]) with its texture [instance] keys and the emissive
  /// instance's Light Intensity Emissive [emissiveKey].
  static Map<String, Vector4> _materialConstants(
    TtMaterial tt,
    AgentLook look,
    SceneLook scene,
    double exposure, [
    Vector4? colorPlane,
    int? mode,
    TextureInstanceKeys? instance,
    double emissiveKey = 1,
  ]) {
    final m = mode ?? _modeOf(tt, look);
    return materialParams(
      family: tt.family,
      alphaTest: modeAlphaTests(m),
      vertexColor: tt.vertexColor,
      lightmapScale: tt.lightmapScale,
      lightmapOnUv1: tt.lightmapUvSet == 1,
      materialDiffuse: tt.diffuseColor,
      materialAmbient: tt.ambientColor,
      agent: look,
      diffuseTexture: tt.diffuseTexture,
      sceneFog: (
        enabled: scene.fogEnabled,
        near: scene.fogNear,
        far: scene.fogFar,
        color: scene.fogColor,
      ),
      emissiveIntensity: tt.emissive == null
          ? 0
          : emissiveIntensity * emissiveKey,
      exposure: exposure,
      colorPlane: colorPlane,
      varAlpha: modeHasVarAlpha(m),
      instance: instance ?? look.textureInstance(tt.diffuseTexture),
    );
  }
}

/// The materials, mesh bounds and skinned bounds of [files] (GLBs), read on
/// a worker isolate: pure Dart file parsing that would otherwise stall the
/// frames drawn while a scene loads ahead of time. Merged in file order, as
/// reading them in place did.
Future<
  (
    Map<String, TtMaterial>,
    Map<String, MeshBounds>,
    Map<String, SkinnedMeshBounds>,
  )
>
_readGlbsOnWorker(List<String> files) => Isolate.run(() {
  // At utility QoS: a scene preloaded during play reads them on the
  // efficiency cores.
  final qos = lowerThreadQos();
  try {
    final mats = <String, TtMaterial>{};
    final bounds = <String, MeshBounds>{};
    final skinned = <String, SkinnedMeshBounds>{};
    for (final f in files) {
      final (m, b, sk) = readLookGlb(f);
      mats.addAll(m);
      bounds.addAll(b);
      skinned.addAll(sk);
    }
    return (mats, bounds, skinned);
  } finally {
    restoreThreadQos(qos);
  }
}, debugName: 'look glbs');

/// The GLB files a look reads: [glbs] (slice-relative) that exist, or every
/// GLB in the slice's `meshes/` and `rigs/`.
List<String> _glbFiles(String slice, Iterable<String>? glbs) => glbs != null
    ? [
        for (final g in glbs)
          if (File('$slice/$g').existsSync()) '$slice/$g',
      ]
    : [
        for (final d in ['meshes', 'rigs'])
          if (Directory('$slice/$d').existsSync())
            for (final f in Directory('$slice/$d').listSync())
              if (f.path.endsWith('.glb')) f.path,
      ];

double _f32(double x) => (Float32List(1)..[0] = x)[0];
