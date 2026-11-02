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

/// A mesh node's alpha sort data: the sub field (set index + 2), whether it
/// draws a blended set, and whether it is a set split off its mesh.
final _sortKey = Expando<(int, bool, bool)>('alpha sort key');

/// Bumped by every write of [_sortKey] and change of a look's layered nodes
/// (LookBinding.update keeps each agent's blended nodes until it moves).
int _sortKeyVersion = 0;

/// Whether a TtMesh material draws on the alpha path (blend or add).
final _blendMaterial = Expando<bool>('TtMesh alpha path');

class _Draw {
  _Draw(
    this.node,
    this.material,
    this.tt,
    this.statics,
    this.spec, {
    required this.agent,
    required this.group,
    required this.asset,
  }) {
    variants[asset] = material;
  }

  /// The depth layer that settles exact ties with a stage duplicate of its
  /// agent ([LookBinding._assignCoplanarLayers]); 0 for most draws.
  int coplanarLayer = 0;
  final Node node;
  final String agent, group;

  /// The render-to-texture keys of its texture instance under [renderKeysOf]
  /// (an AgentLook's answers never change; perf: two keyed lookups per draw
  /// per frame, render_textures.dart).
  AgentLook? renderKeysOf;
  TextureRenderKeys? renderKeys;

  /// The primitive drawn: hidden while its diffuse texture's `- Visible`
  /// key is false (AgentLook.textureVisible).
  MeshPrimitive? prim;

  /// `Render 3D Alpha`'s depth pre-draw of [prim] (AgentLook.predrawsDepth):
  /// a second mesh component on [node], made the first time the set needs
  /// it and shown while it does; [preDepthWanted] is this update's answer.
  MeshComponent? preDepth;
  MeshPrimitive? preDepthPrim;
  Future<void>? preDepthLoading;
  bool preDepthWanted = false;

  /// The TtMesh material the set draws with now ([asset]); the set swaps
  /// between [variants] as its alpha mode moves between the opaque, blend
  /// and add paths (drawAlphaMode: the texture instance's Alpha Mode key,
  /// forced alpha).
  PreprocessedMaterial material;
  String asset;
  final variants = <String, PreprocessedMaterial>{};
  final loading = <String, Future<void>>{};
  final TtMaterial tt;

  /// The alpha mode it drew with last update (drawAlphaMode).
  int mode = 0;

  /// In the look's glow draws.
  bool inGlow = false;

  /// A variant finished loading: the next update swaps it in if it is
  /// still the one wanted.
  bool variantLoaded = false;

  /// The material constants last written (agent and scene keys, exposure).
  Map<String, Vector4> statics;

  /// The specular constants (agent keys × material) and whether the
  /// VAR_SPECULAR_LIGHT variant is on (it depends on the frame's slots).
  SpecParams spec;
  bool specOn = false;

  /// The emissive and diffuse maps (the glow mask's emissive variants), and
  /// the lightmap (a material swap binds them again).
  gpu.Texture? emissiveMap, diffuseMap, lightMap;

  /// The environment, normal or detail map (TtMesh's `aux_map`).
  gpu.Texture? auxMap;

  /// The diffuse sampler, and the texture stem the Shader* calls put on
  /// this set's instance (null: its own).
  gpu.SamplerOptions? diffuseSampler;
  String? shownTexture;

  /// The set's outline hull material, when the hull reads the diffuse
  /// alpha (VAR_ALPHA or ALPHA_TEST): it samples the texture the set shows.
  PreprocessedMaterial? hull;

  /// The texture stem the Shader* calls put on this set (null: its own).
  String? overrideTexture;

  /// ShaderHideTexture hid this set's instance.
  bool textureHidden = false;

  /// The render target its texture instance samples this frame
  /// (LookBinding.renderTextures), or null.
  RenderTexture? renderTarget;

  /// The agent look this set's texture keys were last read from, and what
  /// they were: an [AgentLook] is rebuilt when the agent's properties change
  /// and caches each key itself, so for the same look they can't differ.
  AgentLook? keysOf;
  int uvEpoch = 0, instanceEpoch = 0, emissiveEpoch = 0;

  /// The emissive texture's file name (null: none).
  late final String? emissiveFile = tt.emissive == null
      ? null
      : _file(tt.emissive!);

  /// [readKeys] read the texture instance's keys again for the same look
  /// (their epoch moved) since the update last looked.
  bool instanceRead = false;
  late Vector4 uvKeys;

  /// The diffuse texture matrix's 2×2 with [uvKeys] (`uv_rot`; identity
  /// without Rotate or Shear keys).
  late Vector4 uvRot;
  late Vector3 tintKeys;
  late bool visibleKey;
  late TextureInstanceKeys instanceKeys;
  late double emissiveKey;

  /// The detail map's texture matrix and `- Alpha` (sDetailAlpha) under
  /// [keysOf] ([detailParams]); identity and 0 without a detail map.
  int detailUvEpoch = 0, detailInstanceEpoch = 0;
  TextureMatrix detailMatrix = TextureMatrix.identity;
  double detailAlpha = 0;

  /// [readKeys] read new keys since the update last looked.
  bool keysRead = false;

  /// `<stem> - Texture` on the look (null: the set's own or its Shader*
  /// override, [overrideTexture], which changes on its own).
  String? lookTexture;

  /// Reads [look]'s texture keys for this set unless they were read from it.
  void readKeys(AgentLook look) {
    if (identical(keysOf, look)) {
      // The look stayed but this texture's UV keys or instance keys moved
      // (LookFrame.refresh).
      final epoch = look.textureTransformEpochOf(tt.diffuseTexture);
      if (uvEpoch != epoch) {
        uvEpoch = epoch;
        keysRead = true;
        uvKeys = look.textureTransform(tt.diffuseTexture);
        uvRot = look.textureRotation(tt.diffuseTexture);
      }
      final ie = look.textureInstanceEpochOf(tt.diffuseTexture);
      if (instanceEpoch != ie) {
        instanceEpoch = ie;
        instanceRead = true;
        instanceKeys = look.textureInstance(tt.diffuseTexture);
      }
      final ee = look.textureInstanceEpochOf(emissiveFile);
      if (emissiveEpoch != ee) {
        emissiveEpoch = ee;
        instanceRead = true;
        emissiveKey = look.emissiveIntensity(emissiveFile);
      }
      if (tt.detailTexture case final detail?) {
        // The glint's Move V moves every frame (written below without a
        // rebuild, as uv_xform); its Alpha goes through the inputs.
        final de = look.textureTransformEpochOf(detail);
        if (detailUvEpoch != de) {
          detailUvEpoch = de;
          keysRead = true;
          detailMatrix = look.textureMatrix(detail);
        }
        final di = look.textureInstanceEpochOf(detail);
        if (detailInstanceEpoch != di) {
          detailInstanceEpoch = di;
          instanceRead = true;
          detailAlpha = look.textureInstance(detail).alpha;
        }
      }
      return;
    }
    keysOf = look;
    uvEpoch = look.textureTransformEpochOf(tt.diffuseTexture);
    instanceEpoch = look.textureInstanceEpochOf(tt.diffuseTexture);
    emissiveEpoch = look.textureInstanceEpochOf(emissiveFile);
    keysRead = true;
    uvKeys = look.textureTransform(tt.diffuseTexture);
    uvRot = look.textureRotation(tt.diffuseTexture);
    tintKeys = look.textureDiffuse(tt.diffuseTexture);
    visibleKey = look.textureVisible(tt.diffuseTexture);
    instanceKeys = look.textureInstance(tt.diffuseTexture);
    emissiveKey = look.emissiveIntensity(emissiveFile);
    if (tt.detailTexture case final detail?) {
      detailUvEpoch = look.textureTransformEpochOf(detail);
      detailInstanceEpoch = look.textureInstanceEpochOf(detail);
      detailMatrix = look.textureMatrix(detail);
      detailAlpha = look.textureInstance(detail).alpha;
    }
    lookTexture =
        look.textureKey(tt.diffuseTexture) ?? look.textureKey(tt.diffuseFile);
  }

  // The last `/` or `\` separated part (perf: a split by a RegExp per draw
  // whenever a look was re-read).
  static String _file(String path) {
    final i = math.max(path.lastIndexOf('/'), path.lastIndexOf('\\'));
    return i < 0 ? path : path.substring(i + 1);
  }

  /// The set's glow this frame: the instance's Glow Intensity when ≥ 0, else
  /// mGlowIntensity (0x6a1fd0), × sVertexAlpha (the agent's × the
  /// instance's Alpha; REPORT-glow §2.1).
  double glow(AgentLook look) =>
      (instanceKeys.glow >= 0 ? instanceKeys.glow : tt.glowIntensity) *
      look.vertexAlpha *
      instanceKeys.alpha;
}

/// A triangle set's outline hull (converter 3g-r2) and its material.
/// An agent's bounds centre (LookBinding._agentMid) and what it was
/// computed from: each node's world transform version and mesh.
class _KeptMid {
  _KeptMid(List<Node> nodes, this.mid)
    : versions = Int64List.fromList([
        // ignore: invalid_use_of_internal_member
        for (final n in nodes) n.worldTransformVersion,
      ]),
      meshes = [for (final n in nodes) n.mesh];
  final Vector3 mid;
  final Int64List versions;
  final List<Mesh?> meshes;

  bool matches(List<Node> nodes) {
    if (nodes.length != versions.length) return false;
    for (var i = 0; i < nodes.length; i++) {
      final n = nodes[i];
      // ignore: invalid_use_of_internal_member
      if (n.worldTransformVersion != versions[i] ||
          !identical(n.mesh, meshes[i])) {
        return false;
      }
    }
    return true;
  }
}

class _Outline {
  _Outline(this.agent, this.material, this.tt, this.prim, {this.set});
  final String agent;
  final PreprocessedMaterial material;
  final TtMaterial tt;

  /// Its set's draw, when the hull reads the diffuse alpha: the hull takes
  /// the set's sTextureMatrix (the VS's c12/c13) and texture.
  final _Draw? set;
  final uvXform = Vector4(1, 1, 0, 0), uvRot = Vector4(1, 0, 0, 1);

  /// The hull's primitive: hidden while the outline isn't drawn (perf: its
  /// vertex stage then collapses every vertex behind the camera, so it drew
  /// nothing, in every pass that took it).
  final MeshPrimitive prim;

  /// What its outline buffer was last written from (the look and whether
  /// it was shown), and its material constants (look, scene look, exposure,
  /// FX plane): the same inputs write the same values (perf: every hull's
  /// constants were rewritten every frame).
  AgentLook? bufferLook;
  bool? bufferShown;
  AgentLook? constantsLook;
  int constantsInstance = -1;
  SceneLook? constantsScene;
  double constantsExposure = double.nan;
  final constantsPlane = Vector4.zero();
}

class _Object {
  _Object(this.look);
  final LookObject look;

  /// The debug key of its packed constants ([LookBinding.debugPacked]).
  late final String id = '${look.agent}|${look.group}|${look.lightmapped}';
  final draws = <_Draw>[];
  Node? agentNode, lightEnvNode;

  /// The material constants' inputs last frame (fog, colours, alpha,
  /// exposure).
  List<Object?>? inputs;

  /// The agent look and the draw count [inputs] were built from.
  AgentLook? inputsLook;
  int inputsDraws = -1;

  /// This object's lighting constants last packed (reused while its
  /// lighting is unchanged; per object — a re-created runtime agent of the
  /// same name has its own materials to fill).
  Map<String, Vector4>? packed;

  /// The light-group state whose sphere this object lights by (shared with
  /// the agent's other object of the same group, lightmapped or not).
  late final _GroupBound bound;

  /// What its last update read (LookBinding._unchanged).
  _ObjectInputs? last;
}

class _ObjectInputs {
  AgentLook? look;
  SceneLook? scene;
  int textures = -1, group = -1;
  Int64List versions = Int64List(0);
}

/// A render object's light-group state's bounding sphere (state +0x98
/// centre, +0xa4 radius): every triangle set of the agent in that light
/// group, lightmapped or not. 0x69d9c0 zeroes it and merges each
/// material's sphere into it with 0x999ff0 (the material's own sphere is its
/// sets' merged by 0x69b0c0); 0x688350 then places the centre by the agent's
/// transform for the light gather (0x6b8ee0). We merge the sets in set order,
/// which is the same when each set has its own material.
class _GroupBound {
  final draws = <_Draw>[];

  /// The frame [center]/[radius] were last merged for.
  int frame = -1;
  final center = Vector3.zero();
  double radius = 0;
  final _c = Vector3.zero();

  /// The render object holds a skinned mesh (render object +0x334, set by
  /// 0x69c080 when any of its meshes has D3DMesh flag 0x800000, which
  /// 0x6a0ce4 copies to the mesh entry's +0x197): 0x688350 then scales the
  /// radius by 1.1f (0x6acb9c–0x6acbfc) [ORACLE: 35 of the first 60 TownFair
  /// spheres have it].
  bool deformable = false;
}

/// One look object (agent × light group × lightmapped) as the frame
/// recorder reads it: its lighting inputs and result ([look]), the constants
/// last packed for its materials, the materials themselves and whether any
/// of its draws is shown.
class LookObjectView {
  LookObjectView(
    this.look,
    this.agentNode,
    this.packed,
    this.materials, {
    required this.shown,
  });
  final LookObject look;
  final Node? agentNode;
  final Map<String, Vector4>? packed;
  final List<PreprocessedMaterial> materials;
  final bool shown;
}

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
  static Future<LookBinding> attach(
    Node root,
    LookFrame frame, {
    required void Function(String) warn,
    Scene? scene,
    Scene? postScene,
    Iterable<String>? glbs,
  }) async {
    final slice = frame.slice.root;
    final mats = <String, TtMaterial>{};
    final bounds = <String, MeshBounds>{};
    // Skinned meshes' per-joint vertex boxes (the view culling's).
    final skinned = <String, SkinnedMeshBounds>{};
    final files = _glbFiles(slice, glbs);
    final (m, b, sk) = await _readGlbsOnWorker(files);
    mats.addAll(m);
    bounds.addAll(b);
    skinned.addAll(sk);
    final nodes = <String, Node>{};
    final objects = <String, _Object>{};
    final groupBounds = <String, _GroupBound>{};
    final agentGroups = <String, Set<String>>{};
    final receiving =
        <(String, PreprocessedMaterial, TtMaterial, AgentLook, String)>[];
    final agentNodes = <String, Node>{};
    final unsupported = <String, Set<String>>{};
    final outlines = <_Outline>[];
    final layered = <String, List<Node>>{};
    var kept = 0;
    final textures = <String, gpu.Texture>{};
    // One GPU copy per file across hosts (shared_targets.dart).
    Future<gpu.Texture> file(String path) async =>
        textures[path] ??= await sharedFileTexture(path);
    // A diffuse texture's shipped mip chain, when the slice carries it
    // (`mipFiles` in its sidecar): the exe uploads every stored level and
    // samples point textures with D3DTEXF_POINT mips [ORACLE 2026-10-31,
    // Wine apitrace, the treehouse's block textures: 16×16 3 levels,
    // 1024×1024 9 levels, POINT/POINT/POINT]; the GLB import's chain is
    // generated (a box filter), which the shipped levels are not.
    final shipped = <String, Future<gpu.Texture?>>{};
    Future<gpu.Texture?> shippedDiffuse(String? file) {
      if (file == null) return Future.value();
      final stem = file.replaceAll(RegExp(r'\.[^./]*$'), '');
      return shipped[stem.toLowerCase()] ??= () async {
        final n = textureMipFiles(slice, stem);
        if (n == 0) return null;
        return sharedFileTexture('$slice/textures/$stem.png', shippedMips: n);
      }();
    }

    final agentIndex = <String, int>{};
    Future<void> walk(Node n, String? agent, Node? agentNode) async {
      // A set split off below (already set up).
      if (_sortKey[n] case (_, _, true)) return;
      nodes.putIfAbsent(n.name.toLowerCase(), () => n);
      for (final c in n.getComponents<ForeignComponent>()) {
        if (c.spec.type == 'telltale.agent') {
          agent = n.name;
          agentNode = n;
          if (c.spec.properties['index'] case IntValue(:final value)) {
            agentIndex[n.name] = value;
          }
        }
      }
      final mesh = n.mesh;
      if (mesh != null && agent != null) {
        // Render Layer sorts the node's draws ahead of depth (REPORT-ui-
        // traces (c)); kept current in update. The exe's alpha key orders a
        // mesh's blended sets by set index after the object's depth (0x6a4704
        // passes index + 2 as the key's sub field, 0x6a37bb): an unskinned
        // mesh with a blended set gets one child node per set, so each set
        // has its own order (the hearts' background, outline, fill).
        final prims = [...mesh.primitives];
        // Whether a set draws on the alpha path now (drawAlphaMode: the set's
        // mode, its texture instance's Alpha Mode key, forced alpha).
        bool blended(MeshPrimitive p) {
          final tt = mats[p.material.name];
          if (tt == null) return false;
          if (tt.outlineHull) return tt.blend;
          return _blendOf(tt, frame.agent(agent!)) != DrawBlend.opaque;
        }

        final split = prims.length > 1 && n.skin == null && prims.any(blended);
        final drawNode = <MeshPrimitive, Node>{};
        if (split) {
          n.mesh = null;
          // A blended set's outline hull draws under the mesh's blended
          // sets: the exe's slime wall (Ep108 arena walls,
          // obj_wallSlimeBlocks: a translucent outer cube, set 1, with a grey
          // 0.5 hull, over an inner cube, set 0) shows the hull's colour
          // through the slime and the inner cube over it (with Toon Outline
          // Color red the whole cube turns orange, red at the rim, the inner
          // cube still green) [ORACLE 2026-11-02, Wine, ep108a,
          // cs_slimeTNTTrap_1 at 2.13 s]. Ordered after its set (its
          // primitive comes next), the port's opaque hull (alpha 1) covered
          // the slime with a flat grey panel (run 20261101-195923 dump 21).
          for (final (i, p) in prims.indexed) {
            final c = Node(mesh: Mesh.primitives(primitives: [p]));
            final hull = p.material.name.endsWith('#hull');
            _sortKey[c] = (hull ? 2 : i + 2, blended(p), true);
            if (hull && blended(p)) {
              for (final m in c.getComponents<MeshComponent>()) {
                m.renderOrderBias = -0.2 / 4194304;
              }
            }
            _sortKeyVersion++;
            n.add(c);
            drawNode[p] = c;
            (layered[agent] ??= []).add(c);
            c.renderOrder = frame.agent(agent).renderLayer.toDouble();
          }
        } else {
          _sortKey[n] = (2, prims.any(blended), false);
          _sortKeyVersion++;
          (layered[agent] ??= []).add(n);
          n.renderOrder = frame.agent(agent).renderLayer.toDouble();
        }
        // This mesh's set draws by material name: a hull follows its set.
        final setDraws = <String, _Draw>{};
        for (final prim in prims) {
          final dn = drawNode[prim] ?? n;
          final old = prim.material;
          final tt = mats[old.name];
          if (tt == null) {
            kept++;
            continue;
          }
          for (final u in tt.unsupported) {
            (unsupported[u] ??= {}).add(tt.name);
          }
          if (tt.outlineHull) {
            // SceneToonOutline2 on the set's hull (REPORT-outline §4.3); its
            // receivers get VAR_SHADOW like the mesh.
            final m = await loadTtOutline(
              blend: tt.blend,
              doubleSided: tt.flags & 0x10 != 0,
            );
            // A hull whose program reads the diffuse alpha (the set's
            // feature mask, REPORT-outline §2.2: ALPHA_TEST kills by it,
            // VAR_ALPHA writes it) samples what its set shows, through the
            // set's texture matrix: the exe binds the set's diffuse to s0
            // with its sampler and c12/c13 = the mesh draw's c25/c26 [ORACLE
            // 2026-11-02, Wine apitrace of Ep108 arena walls'
            // cs_slimeTNTTrap_1 at 2.133 s, ep108c]. Taken as alpha 1, the
            // slime wall's grey hull hid Mevia behind it (run
            // 20261101-195923 dump 21).
            final readsAlpha =
                modeAlphaTests(tt.alphaMode) || modeHasVarAlpha(tt.alphaMode);
            final set = readsAlpha
                ? setDraws[old.name.substring(0, old.name.length - 5)]
                : null;
            if (set != null && set.diffuseMap != null) {
              m.parameters.setTexture(
                'diffuse_map',
                set.diffuseMap!,
                sampler: set.diffuseSampler,
              );
              set.hull = m;
            } else if (readsAlpha && old is PhysicallyBasedMaterial) {
              final src = old.baseColorTexture;
              final t = src?.sampledTexture;
              if (src != null && t != null) {
                m.parameters.setTexture(
                  'diffuse_map',
                  t,
                  sampler: gpu.SamplerOptions(
                    minFilter: gpu.MinMagFilter.nearest,
                    magFilter: gpu.MinMagFilter.nearest,
                    mipFilter: gpu.MipFilter.nearest,
                    widthAddressMode: src.sampledSampler.widthAddressMode,
                    heightAddressMode: src.sampledSampler.heightAddressMode,
                  ),
                );
              }
            }
            prim.material = m;
            // The hull is our converter's primitive for effect 11; the exe's
            // caster pass draws the triangle set itself (SceneShadowMap), so
            // the hull casts nothing. In the caster pass its vertex hook
            // (built for the render camera) pushed it off the mesh: a
            // targeted (outlined) zombie took a dark band along its arm and
            // body from its own hull, popping as the target changed.
            prim.castsShadow = false;
            outlines.add(_Outline(agent, m, tt, prim, set: set));
            final look = frame.agent(agent);
            if (!tt.blend) {
              receiving.add((
                agent,
                m,
                tt,
                look,
                look.groupFor(tt.diffuseTexture),
              ));
            }
            continue;
          }
          final look = frame.agent(agent);
          final group = look.groupFor(tt.diffuseTexture);
          (agentGroups[agent] ??= {}).add(group);
          agentNodes[agent] = agentNode!;
          // One object per agent × group × lightmapped: a group that mixes
          // lightmapped and vertex-lit batches is solved per family (the
          // exe's lightmapped test is per batch, INFERRED; 3e review I2).
          final lightmapped = tt.family == Family.lightmapped;
          // Per agent node: a runtime agent re-created under the same name
          // (a menu's clones on reopening) gets its own object.
          final o = objects.putIfAbsent(
            '$agent|$group|$lightmapped|${identityHashCode(agentNode)}',
            () => _Object(LookObject(agent!, group, lightmapped: lightmapped))
              ..agentNode = agentNode
              ..bound = groupBounds.putIfAbsent(
                '$agent|$group|${identityHashCode(agentNode)}',
                _GroupBound.new,
              ),
          );
          // The alpha path writes depth when the agent's effDWA says so
          // (ui_mask; REPORT-ui-traces (c)), fixed at attach. Alpha modes 5
          // and 8 add (SRCALPHA/ONE): the skydomes' star sets.
          final kind = _blendOf(tt, look);
          final asset = _assetFor(kind, look);
          final m = await loadTtMaterial(
            blend: kind != DrawBlend.opaque,
            additive: kind == DrawBlend.add,
            depthWrite: kind == DrawBlend.blend && look.blendDepthWrite,
            blendEquation: ttBlendEquation(kind),
            depthTest: look.renderDepthTest,
          );
          _blendMaterial[m] = kind != DrawBlend.opaque;
          gpu.Texture? emissiveMap, diffuseMap;
          gpu.SamplerOptions? diffuseSampler;
          final spec = _spec(tt, look);
          final p = _constants(tt, look, frame.scene, 1, spec, false);
          gpu.Texture? lightMap;
          for (final MapEntry(:key, :value) in p.entries) {
            m.parameters.setVec4(key, value);
          }
          if (old is PhysicallyBasedMaterial) {
            final src = old.baseColorTexture;
            final t = src?.sampledTexture == null
                ? null
                : await shippedDiffuse(tt.diffuseFile) ?? src!.sampledTexture;
            if (src != null && t != null) {
              diffuseMap = t;
              diffuseSampler = gpu.SamplerOptions(
                minFilter: gpu.MinMagFilter.nearest,
                magFilter: gpu.MinMagFilter.nearest,
                mipFilter: gpu.MipFilter.nearest,
                // The T3Texture's own wrap (0x67def0): the fscene document
                // path drops the GLB's sampler, so its address modes come
                // back as repeat.
                widthAddressMode: tt.diffuseClampU
                    ? gpu.SamplerAddressMode.clampToEdge
                    : gpu.SamplerAddressMode.repeat,
                heightAddressMode: tt.diffuseClampV
                    ? gpu.SamplerAddressMode.clampToEdge
                    : gpu.SamplerAddressMode.repeat,
              );
              m.parameters.setTexture(
                'diffuse_map',
                t,
                sampler: diffuseSampler,
              );
            }
          }
          if (tt.lightmap case final lm?) {
            lightMap = await file(lm);
            m.parameters.setTexture(
              'light_map',
              lightMap,
              sampler: _lightMapSampler,
            );
          }
          if (tt.emissive case final em?) {
            emissiveMap = await file(em);
            m.parameters.setTexture(
              'emissive_map',
              emissiveMap,
              sampler: _emissiveSampler,
            );
          }
          gpu.Texture? auxMap;
          if (tt.environment ?? tt.normalMap ?? tt.detail case final path?) {
            auxMap = await file(path);
            m.parameters.setTexture('aux_map', auxMap, sampler: _auxSampler);
          }
          m.doubleSided = old.doubleSided;
          prim.material = m;
          final draw =
              _Draw(
                  dn,
                  m,
                  tt,
                  p,
                  spec,
                  agent: agent,
                  group: group,
                  asset: asset,
                )
                ..emissiveMap = emissiveMap
                ..diffuseMap = diffuseMap
                ..lightMap = lightMap
                ..auxMap = auxMap
                ..diffuseSampler = diffuseSampler
                ..prim = prim;
          o.draws.add(draw);
          o.bound.draws.add(draw);
          setDraws[old.name] = draw;
          if (kind == DrawBlend.opaque) {
            receiving.add((agent, m, tt, look, group));
          }
        }
      }
      // Paced: a scene built ahead of time lets frames through.
      if (loadPace() case final p?) await p;
      for (final c in n.children) {
        await walk(c, agent, agentNode);
      }
    }

    await walk(root, null, null);
    // Render object +0x334: the agent has a skinned mesh (see _GroupBound).
    final skinnedAgents = <Object?>{
      for (final o in objects.values)
        for (final d in o.draws)
          if (d.tt.family == Family.skinned) o.agentNode,
    };
    for (final o in objects.values) {
      if (skinnedAgents.contains(o.agentNode)) o.bound.deformable = true;
    }
    for (final o in objects.values) {
      final name = frame.agent(o.look.agent).lightEnvNode;
      o.lightEnvNode = _findLightEnvNode(o.agentNode, name);
    }
    _assignCoplanarLayers(objects.values, agentIndex);
    // Agents the game creates later (S1's menus clone their buttons): the same
    // material pass over their subtree; their objects join the update. No
    // shadow casters, receivers, glow or outlines are added (UI scenes have
    // none of them).
    Future<List<_Object>> attachMore(
      Node sub,
      Iterable<String> glbFiles,
    ) async {
      for (final f in glbFiles) {
        if (!File(f).existsSync()) continue;
        final (m, b, sk) = readLookGlb(f);
        mats.addAll(m);
        bounds.addAll(b);
        skinned.addAll(sk);
      }
      final before = {...objects.keys};
      await walk(sub, null, null);
      final added = [
        for (final MapEntry(:key, :value) in objects.entries)
          if (!before.contains(key)) value,
      ];
      for (final o in added) {
        final name = frame.agent(o.look.agent).lightEnvNode;
        o.lightEnvNode = _findLightEnvNode(o.agentNode, name);
      }
      return added;
    }

    // A mesh the game puts on an existing agent at run time ("D3D Mesh" to a
    // mesh the agent didn't load: Crafting.lua's item meshes): the same
    // pass with that agent; the agent's objects re-pack their lighting so
    // the new materials get it.
    Future<List<_Object>> attachUnder(
      Node sub,
      String agent,
      Node agentNode,
      Iterable<String> glbFiles,
    ) async {
      for (final f in glbFiles) {
        if (!File(f).existsSync()) continue;
        final (m, b, sk) = readLookGlb(f);
        mats.addAll(m);
        bounds.addAll(b);
        skinned.addAll(sk);
      }
      final before = {...objects.keys};
      await walk(sub, agent, agentNode);
      for (final o in objects.values) {
        if (identical(o.agentNode, agentNode)) {
          o
            ..packed = null
            ..inputs = null;
        }
      }
      final added = [
        for (final MapEntry(:key, :value) in objects.entries)
          if (!before.contains(key)) value,
      ];
      for (final o in added) {
        final name = frame.agent(o.look.agent).lightEnvNode;
        o.lightEnvNode = _findLightEnvNode(o.agentNode, name);
      }
      return added;
    }

    for (final MapEntry(:key, :value) in unsupported.entries) {
      final why = switch (key) {
        _ => 'not drawn',
      };
      warn('look: $key on ${value.length} materials: $why');
    }
    if (kept > 0) warn('look: $kept primitives keep their PBR material');

    // The camera light rig (`lightrig_rig`) is placed by the game: S1's
    // LightComposerCamera.lua runs in mcsm_game (moves it to the camera on
    // a cut, turns it by the clamp angles, restores it) and the scene
    // binding writes the agent's transform to the node like any other
    // agent's, so the rig also keeps what chores did to it (TownFair's
    // use_boothSlime_2 places it by an absoluteNode). The look only reads
    // the light nodes below.
    // The type-3 light's casters (S2 §1a: Cast Shadow + the cast-group test
    // against the agent's lighting groups).
    // Each agent's meshes (the manifest's list: hidden ones count).
    List<MeshBounds> meshesOf(String agent) => [
      for (final m in (frame.entry(agent)?.json['meshes'] as List?) ?? const [])
        if (m case {'mesh': final String name}) ?bounds[name],
    ];
    final agentBounds = AgentBounds(
      [
        for (final MapEntry(key: agent, value: node) in agentNodes.entries)
          (agent, node, meshesOf(agent)),
      ],
      agentNodes: agentNodes.values.toSet(),
      scaleOf: (agent) => frame.agent(agent).renderScaleValue,
      skinnedOf: (mesh) => skinned[mesh],
      // The outline hulls are pushed out in clip space: never culled.
      cullable: (item) =>
          !outlines.any((o) => identical(o.material, item.material)),
    );
    TtShadows? shadows;
    gpu.Texture? randomLookup;
    // Every type-3 and type-9 light draws its maps into the one occlusion
    // buffer (the dispatch 0x682e90 walks the scene's lights); the first
    // type-3 light that is on leads (the projectors' order is taken against
    // it).
    final mapLights = mapShadowLights(frame.lights);
    final lights = [
      ...shadowLights(frame.lights),
      for (final l in mapLights)
        if (!(l.type == 3 && l.on)) l,
    ];
    if (lights.isEmpty &&
        frame.lights.any((g) => g.type == 5 && g.spotTexture != null)) {
      warn(
        'look: type-5 projectors without a type-3 shadow light are not '
        'drawn (the port keeps them in its shadow buffer)',
      );
    }
    final noise = File('$slice/textures/random_lookup.png');
    if (lights.isNotEmpty && !noise.existsSync()) {
      warn(
        'look: the slice has no textures/random_lookup.png (converter < '
        '3e2): shadows are not drawn',
      );
    } else if (lights.isNotEmpty) {
      final l = lights.first;
      // Every agent that may cast into [l]: `Cast Shadow` is keyed at run
      // time (Ep108's lava race `amb_leapOverMoat_1` turns Em's and Nell's
      // off from 6.0 to 9.5 s, so in the exe only Jesse casts there [ORACLE
      // 2026-11-02, Wine apitrace, ep108a: one shadow map, Jesse's sets];
      // the port drew Em's shadow onto the final chamber's floor from the
      // light switch at 6.18 s on, run 20261101-195923 dump 12), and an
      // agent off at load may be turned on later: the lists take the
      // cast-group test only and [TtShadows.castNow] reads the agent's
      // current look each frame.
      List<(String, Node, List<MeshBounds>)> castersFor(TtLight l) => [
        for (final MapEntry(key: agent, value: groups) in agentGroups.entries)
          if (castsFor(frame.agent(agent), l, groups, ignoreCastShadow: true))
            (agent, agentNodes[agent]!, meshesOf(agent)),
      ];
      final s = shadows = TtShadows(
        l,
        castersFor(l),
        more: [for (final o in lights.skip(1)) (o, castersFor(o))],
        agentNodes: agentNodes.values.toSet(),
        scaleOf: (agent) => frame.agent(agent).renderScaleValue,
        warn: warn,
        bounds: agentBounds,
      )..castNow = (agent, l) =>
          castsFor(frame.agent(agent), l, agentGroups[agent] ?? const {});
      final lookup = randomLookup = await file(noise.path);
      await s.loadOcclusion();
      // The colour pass's instanced TtMesh draws (perf3), once per run.
      if (TtShadows.instancingDefault && TtMeshInstancer.enabled) {
        await TtMeshInstancer.install();
      }
      // Type-5 projectors (Gobo Shadows, 0x682100) draw into the same
      // occlusion buffer, after the shadow light's passes when they follow
      // it in the scene's light list (append, 0x4953f0). A light whose spot
      // texture doesn't load builds no pass (0x682194).
      final gobos = <TtLight, int>{};
      final shadowAt = frame.lights.indexOf(l);
      for (final (i, g) in frame.lights.indexed) {
        if (g.type != 5) continue;
        final tex = g.spotTexture;
        if (tex == null) continue;
        final stem = tex.replaceAll(
          RegExp(r'\.d3dtx$', caseSensitive: false),
          '',
        );
        final png = File('$slice/textures/$stem.png');
        if (!png.existsSync()) {
          warn('look: projector ${g.name}: no textures/$stem.png in the slice');
          continue;
        }
        final bit = s.addGobo(
          g,
          await file(png.path),
          tex,
          afterShadow: i > shadowAt,
        );
        if (bit != null) gobos[g] = bit;
      }
      // Sets without CastShadows (mFlags 0x100) stay out of every caster
      // map (0x6a3d18). No Ep101/102 set of a casting agent lacks it.
      for (final o in objects.values) {
        for (final d in o.draws) {
          if (d.tt.flags & 0x100 == 0 && d.prim != null) {
            s.nonCasting.add(d.prim!.geometry);
          }
        }
      }
      // Receivers (S2 §1d): Receive Shadows (or Decal) and the light in the
      // material's group (or the receive group); opaque materials only.
      // Every opaque TtMesh surface draws into the occlusion buffer. A
      // material in a projector's group receives that projector the same
      // way (the per-light stencil bit, 0x6830b0).
      for (final (agent, m, tt, look, group) in receiving) {
        s.addOpaque(m);
        final lightMask = s.lightMaskFor(look, group);
        var mask = 0;
        for (final MapEntry(key: g, value: bit) in gobos.entries) {
          if (receivesFor(look, g, group)) mask |= 1 << bit;
        }
        if (lightMask == 0 && mask == 0) continue;
        s.addReceiver(
          agent,
          m,
          doublesided: look.receiveShadowsDoublesided,
          // mReceiveShadowIntensity < 0: the agent's Receive Shadow
          // Intensity (LRE §2.3).
          intensity: tt.receiveShadowIntensity >= 0
              ? tt.receiveShadowIntensity
              : look.receiveShadowIntensity,
          randomLookup: lookup,
          lightMask: lightMask,
          goboMask: mask,
        );
      }
      final c = frame.scene.shadowColor;
      for (final (_, m, _, _, _) in receiving) {
        m.parameters.setVec4('shadow_color', Vector4(c.x, c.y, c.z, 0));
      }
    }
    // SceneGlow draws glow materials and, through its emissive variants,
    // emissive-mapped ones (the torch heads; ps 3949). A set's glow can
    // come from its texture instance's Glow Intensity key, which chores set
    // later (the potion's glow idle): sets join as they start to glow
    // (update).
    final glowDraws = <(String, _Draw)>[
      for (final o in objects.values)
        for (final d in o.draws)
          if (_glows(d, frame.agent(o.look.agent)))
            (o.look.agent, d..inGlow = true),
    ];
    // Type-6 projectors (Gobo Color, 0x682760): a colour pass per light
    // whose spot texture loads, after the scene and before the glow (the
    // exe draws them after Main_Alpha, before Glow). Ep101/102 have none
    // (their texture is not in the install).
    if (scene != null) {
      final primOf = Map<Object, MeshPrimitive>.identity();
      for (final o in objects.values) {
        for (final d in o.draws) {
          if (d.prim case final p?) primOf[d.material] = p;
        }
      }
      for (final g in frame.lights) {
        if (g.type != 6) continue;
        final tex = g.spotTexture;
        if (tex == null) continue;
        final stem = tex.replaceAll(
          RegExp(r'\.d3dtx$', caseSensitive: false),
          '',
        );
        final png = File('$slice/textures/$stem.png');
        if (!png.existsSync()) {
          warn('look: projector ${g.name}: no textures/$stem.png in the slice');
          continue;
        }
        final takes = Set<MeshPrimitive>.identity(),
            inBuffer = Set<MeshPrimitive>.identity();
        for (final (_, m, _, look, group) in receiving) {
          final p = primOf[m];
          if (p == null) continue;
          inBuffer.add(p);
          if (receivesFor(look, g, group)) takes.add(p);
        }
        bool any(Object n, Set<MeshPrimitive> s) =>
            n is Node && (n.mesh?.primitives.any(s.contains) ?? false);
        final pass = await TtGoboColor.load(g, await file(png.path))
          ..receives = ((n) => any(n, takes))
          ..opaque = ((n) => any(n, inBuffer));
        scene.addRenderPass(pass);
      }
    }
    TtGlow? glow;
    TtDepthOfField? dofPass;
    if (scene != null) {
      glow = await TtGlow.load(scene);
      // A Gobo Color pass composites onto the display image before the
      // glow; the glow then reads that image (clamped) to keep its light.
      glow.hdrInput = !scene.renderPasses.any((p) => p is TtGoboColor);
      glow.blended.addAll([
        for (final o in objects.values)
          for (final d in o.draws)
            if (!_isOpaqueAsset(d.asset)) d.material,
      ]);
      scene.addRenderPass(glow);
      // The mask over the frame's depth prepass, as the exe draws it over
      // its G-buffer's, where the occlusion pass draws that prepass.
      if (TtGlow.maskOverPrepassDefault &&
          shadows != null &&
          shadows.exeLayoutOcclusion) {
        glow.maskOverPrepass = true;
        shadows.afterPrepass = glow.onPrepass;
      }
      // The glow sets stay single in the G-buffer pass (perf3 instancing):
      // the Glow pass finds their depth from the vertex stage it uses.
      final g = glow;
      shadows?.keepSingle = (item) =>
          (g.glow[item.material] ?? 0) > 0 ||
          g.emissive.containsKey(item.material);
      // S1's DOF runs after the glow combine (0x66e040 after 0x66dfc0).
      dofPass = await TtDepthOfField.load();
      scene.addRenderPass(dofPass);
      // The exe's DOF and projected lights read the linear depth made right
      // after the opaque prepass: alpha draws that write depth (Render 3D
      // Alpha's pre-draw, Depth Write Alpha) never reach it (flutter_scene
      // P42; docs/formats/visual.md "Depth of field").
      scene.patchTranslucentDepth = false;
      // Within a frame LookBinding.beforeRender opened (its boxes are this
      // frame's).
      glow.viewCulled = (item, frustum) {
        if (!agentBounds.live) return false;
        // Left out of the view (LookBinding.beforeRender: its camera's
        // Exclude Agents).
        if (item.layers == 0) return true;
        final o = agentBounds.ownerOf(item);
        return o != null && agentBounds.outside(o, frustum);
      };
    }
    return LookBinding._(
        frame,
        objects.values.toList(),
        nodes,
        shadows,
        glow,
        glowDraws,
        outlines,
        postScene ?? scene,
        layered,
        agentBounds,
      )
      ..warn = warn
      .._randomLookup = randomLookup
      .._attachMore = attachMore
      .._attachUnder = attachUnder
      ..dof = dofPass;
  }

  /// The Shader* texture calls (docs/formats/visual.md): each set's slot-0
  /// instance draws [textureOf] its agent and own texture stem, and is
  /// hidden while [hidden]. Swapped textures load from the slice's
  /// `textures/<stem>.png` (a missing one is warned once and the set keeps
  /// its texture). Call when the game's overrides changed.
  void applyTextures(
    String Function(String agent, String stem) textureOf,
    bool Function(String agent, String stem) hidden,
  ) {
    _textureVersion++;
    for (final o in _objects) {
      final agent = o.look.agent;
      for (final d in o.draws) {
        final own = d.tt.diffuseTexture;
        if (own == null) continue;
        String stemOf(String t) {
          final dot = t.lastIndexOf('.');
          return dot < 0 ? t : t.substring(0, dot);
        }

        // The instance is named by the mesh's texture handle, which the
        // slice doesn't record: its stored name or its file's (Inventory.lua
        // names ui_inventory_icon, whose file stores ui_useIcon).
        final names = {
          stemOf(own),
          if (d.tt.diffuseFile case final f?) stemOf(f),
        };
        final hide = names.any((n) => hidden(agent, n));
        if (hide != d.textureHidden) {
          d.textureHidden = hide;
          d.prim?.visible = !hide && frame.agent(agent).textureVisible(own);
        }
        String? key;
        for (final n in names) {
          final want = textureOf(agent, n);
          if (want.toLowerCase() != n.toLowerCase()) {
            key = want;
            break;
          }
        }
        d.overrideTexture = key;
        _showTexture(d, _textureFor(frame.agent(agent), d));
      }
    }
  }

  /// The texture a set draws: its instance's `<stem> - Texture` key when a
  /// chore set it, else the Shader* override, else its own. Both writers
  /// end in the same callback (0x6a4790 → 0x6a0870), last one wins; a set
  /// key winning covers S1's data (INFERRED).
  static String? _textureFor(AgentLook look, _Draw d) =>
      look.textureKey(d.tt.diffuseTexture) ??
      look.textureKey(d.tt.diffuseFile) ??
      d.overrideTexture;

  void _showTexture(_Draw d, String? key) {
    if (key == d.shownTexture) return;
    d.shownTexture = key;
    if (key == null) {
      if (d.diffuseMap case final t?) {
        d.material.parameters.setTexture(
          'diffuse_map',
          t,
          sampler: d.diffuseSampler,
        );
        d.hull?.parameters.setTexture(
          'diffuse_map',
          t,
          sampler: d.diffuseSampler,
        );
      }
      return;
    }
    _swapTexture(d, key);
  }

  final _swapped = <String, Future<gpu.Texture?>>{};
  final _missing = <String>{};

  /// Waits for the texture swaps asked for so far (each loads its PNG
  /// asynchronously), so a capture shows them. Without it a capture showed
  /// a swap or not depending on how fast the machine loaded the file.
  Future<void> settleTextures() => Future.wait(_swapped.values.toList());

  void _swapTexture(_Draw d, String stem) {
    final path = '${frame.slice.root}/textures/$stem.png';
    (_swapped[stem.toLowerCase()] ??= () async {
      if (!File(path).existsSync()) return null;
      return sharedFileTexture(
        path,
        shippedMips: textureMipFiles(frame.slice.root, stem),
      );
    }()).then((t) {
      // A later call may have moved the set on meanwhile.
      if (d.shownTexture != stem) return;
      if (t == null) {
        if (_missing.add(stem)) {
          warn?.call('look: no texture $stem in the slice');
        }
        return;
      }
      d.material.parameters.setTexture(
        'diffuse_map',
        t,
        sampler: d.diffuseSampler,
      );
      d.hull?.parameters.setTexture(
        'diffuse_map',
        t,
        sampler: d.diffuseSampler,
      );
    });
  }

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

  /// [d]'s material for this frame's alpha mode [mode]: swapped in when its
  /// variant is loaded, else loaded now (async) and swapped in on a later
  /// update.
  void _useVariant(_Object o, _Draw d, AgentLook look, int mode) {
    final kind = _kindOf(d.tt, mode, look);
    final asset = _assetFor(kind, look);
    if (asset == d.asset) return;
    final have = d.variants[asset];
    if (have != null) {
      _swapTo(d, asset, have);
      return;
    }
    d.loading[asset] ??= _loadVariant(d, look, kind).then((m) {
      d.variants[asset] = m;
      d.loading.remove(asset);
      d.variantLoaded = true;
    });
  }

  Future<PreprocessedMaterial> _loadVariant(
    _Draw d,
    AgentLook look,
    DrawBlend kind,
  ) async {
    final m = await loadTtMaterial(
      blend: kind != DrawBlend.opaque,
      additive: kind == DrawBlend.add,
      depthWrite: kind == DrawBlend.blend && look.blendDepthWrite,
      blendEquation: ttBlendEquation(kind),
      depthTest: look.renderDepthTest,
    );
    m.doubleSided = d.material.doubleSided;
    _blendMaterial[m] = kind != DrawBlend.opaque;
    if (kind != DrawBlend.opaque) {
      glow?.blended.add(m);
      return m;
    }
    // A set turning opaque after attach: an occlusion writer and, as the
    // attach pass decides, a receiver.
    final s = shadows;
    final lookup = _randomLookup;
    if (s != null && lookup != null) {
      s.addOpaque(m);
      final lightMask = s.lightMaskFor(look, d.group);
      if (lightMask != 0) {
        s.addReceiver(
          d.agent,
          m,
          doublesided: look.receiveShadowsDoublesided,
          intensity: d.tt.receiveShadowIntensity >= 0
              ? d.tt.receiveShadowIntensity
              : look.receiveShadowIntensity,
          randomLookup: lookup,
          lightMask: lightMask,
        );
        if (_screenWidth > 0) s.setScreen(_screenWidth, _screenHeight);
      }
      final c = frame.scene.shadowColor;
      m.parameters.setVec4('shadow_color', Vector4(c.x, c.y, c.z, 0));
    }
    return m;
  }

  /// `Render 3D Alpha`'s depth pre-draw for [d] under [look]
  /// (AgentLook.predrawsDepth): the set drawn once more ahead of the
  /// render object's colour sets in the alpha pass, writing depth and no
  /// colour, so its colour draw (LESSEQUAL, no depth write) shows only the
  /// nearest surface [EXE 0x6a380f–0x6a389d]. The exe's pre-draw runs the
  /// set's G-buffer program, which writes no colour into the main target;
  /// here the blend fmat with depth write under a blend that keeps the
  /// target (ZERO, ONE), its alpha test and UV transform the colour
  /// draw's. Its sort key's sub is 0 (0x6a3895), the colour sets' the set
  /// index + 2: the component's order bias takes the node's sub off.
  void _usePreDepth(_Draw d, AgentLook look) {
    final kind = _kindOf(d.tt, d.mode, look);
    final want =
        kind != DrawBlend.opaque &&
        look.predrawsDepth(
          d.tt.flags,
          onAlphaPath: drawsOnAlphaPath(
            d.tt,
            instanceMode: look.textureInstance(d.tt.diffuseTexture).alphaMode,
            forced: look.alphaForced,
            agentAlphaPath: look.alphaPath,
          ),
        );
    d.preDepthWanted = want;
    if (want && d.preDepth == null && d.prim != null) {
      d.preDepthLoading ??= loadTtMaterial(
        blend: true,
        depthWrite: true,
        blendEquation: ttKeepTarget,
        depthTest: look.renderDepthTest,
      ).then((m) {
        final p = d.prim;
        if (p == null) return;
        m.doubleSided = d.material.doubleSided;
        _copyState(d, d.material, m);
        final prim = MeshPrimitive(p.geometry, m)..castsShadow = false;
        final sub = switch (_sortKey[d.node]) {
          (final sub, _, _) => math.min(sub, 1023),
          _ => 2,
        };
        final c = MeshComponent(Mesh.primitives(primitives: [prim]))
          ..renderOrderBias = -0.4 * sub / 4194304;
        d
          ..preDepthPrim = prim
          ..preDepth = c
          ..variantLoaded = true;
        d.node.addComponent(c);
      });
    }
    if (d.preDepthPrim case final p?) {
      if (want) _copyState(d, d.material, p.material as PreprocessedMaterial);
      p.visible = want && (d.prim?.visible ?? false);
    }
  }

  /// Copies [from]'s constants and [d]'s textures into [to].
  void _copyState(_Draw d, PreprocessedMaterial from, PreprocessedMaterial to) {
    final f = from.parameters, t = to.parameters;
    for (final name in f.parameterNames) {
      if (t.hasParameter(name)) t[name] = f.getParameter(name);
    }
    if (f.getTexture('diffuse_map') case final tex?) {
      t.setTexture('diffuse_map', tex, sampler: d.diffuseSampler);
    }
    if (d.lightMap case final tex?) {
      t.setTexture('light_map', tex, sampler: _lightMapSampler);
    }
    if (d.emissiveMap case final tex?) {
      t.setTexture('emissive_map', tex, sampler: _emissiveSampler);
    }
    if (d.auxMap case final tex?) {
      t.setTexture('aux_map', tex, sampler: _auxSampler);
    }
  }

  /// Swaps [d]'s set to [m] (variant [asset]) with the current material's
  /// state: its constants and textures.
  void _swapTo(_Draw d, String asset, PreprocessedMaterial m) {
    final from = d.material.parameters, to = m.parameters;
    for (final name in from.parameterNames) {
      if (to.hasParameter(name)) to[name] = from.getParameter(name);
    }
    if (from.getTexture('diffuse_map') case final t?) {
      to.setTexture('diffuse_map', t, sampler: d.diffuseSampler);
    }
    if (d.lightMap case final t?) {
      to.setTexture('light_map', t, sampler: _lightMapSampler);
    }
    if (d.emissiveMap case final t?) {
      to.setTexture('emissive_map', t, sampler: _emissiveSampler);
    }
    if (d.auxMap case final t?) {
      to.setTexture('aux_map', t, sampler: _auxSampler);
    }
    final old = d.material;
    glow?.glow.remove(old);
    glow?.emissive.remove(old);
    m.depthLayer = d.coplanarLayer;
    d
      ..material = m
      ..asset = asset;
    d.prim?.material = m;
    shadows?.noteMaterials();
    for (final c in d.node.getComponents<MeshComponent>()) {
      // ignore: invalid_use_of_internal_member
      c.refreshMaterials();
    }
    // The node's alpha sort key follows its sets' paths.
    if (_sortKey[d.node] case (final sub, _, final split)) {
      final blended =
          d.node.mesh?.primitives.any(
            (p) => _blendMaterial[p.material] ?? false,
          ) ??
          false;
      _sortKey[d.node] = (sub, blended, split);
      _sortKeyVersion++;
    }
  }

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

  /// The alpha key's view depth of [nodes] ([_agentMid]), each agent's
  /// bounds centre kept while its nodes' world transforms and meshes stay
  /// (perf: eight corner transforms per primitive per blended agent each
  /// frame; the camera moves, the agents mostly don't). The same centre, so
  /// the same depth.
  double _agentDepthKept(
    String agent,
    List<Node> nodes,
    Vector3 eye,
    Vector3 forward,
  ) {
    final k = _depthKept[agent];
    if (k != null && k.matches(nodes)) {
      return (k.mid - eye).dot(forward).clamp(0.0, 200.0);
    }
    final mid = _agentMid(nodes);
    if (mid == null) return 0;
    _depthKept[agent] = _KeptMid(nodes, mid);
    return (mid - eye).dot(forward).clamp(0.0, 200.0);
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

  Map<Node, ({String agent, LocalTransformEntry entry, Node agentNode})>
  _paletteDraws() => {
    for (final o in _objects)
      if (o.agentNode case final an?)
        for (final d in o.draws)
          if (d.tt.localTransform case final lt?)
            d.node: (agent: o.look.agent, entry: lt, agentNode: an),
  };

  /// 0x69d560: each frame a palette set's matrix is built from its entry
  /// instead of the agent's rotation. Type 0 faces the view camera: the
  /// vertex goes to `p + g·(R_face·(axis ⊙ v) + R·t)` (p, R the agent
  /// node's world position and rotation, g its Render Global Scale, axis its
  /// Render Axis Scale, t the entry's translation; R_face = q_cam ·
  /// q(180° about Y), 0x674b00, the camera's rotation times diag(−1, 1, −1)
  /// in either frame, as `Camera Facing`). Other types take the entry's
  /// transform as the set's own (0x672290; types 1 and 2, 0x674d10 and
  /// 0x674ed0, are untraced and S1 has none). The draw node's local
  /// transform is set so its world matrix is that one.
  void _placePaletteSets(Camera? camera) {
    final palettes = _palettes ??= _paletteDraws();
    if (palettes.isEmpty || camera is! PerspectiveCamera) return;
    final f = (camera.target - camera.position)..normalize();
    final right = camera.up.cross(-f)..normalize();
    final up = (-f).cross(right);
    final face = Matrix3.columns(-right, up, f);
    for (final MapEntry(key: n, value: (:agent, :entry, :agentNode))
        in palettes.entries) {
      if (n.parent == null) continue;
      final world = agentNode.globalTransform;
      final p = world.getTranslation();
      final r = world.getRotation();
      for (var i = 0; i < 3; i++) {
        final c = r.getColumn(i);
        final l = c.length;
        if (l > 0) r.setColumn(i, c / l);
      }
      final g = switch (frame.valueOf(agent, 'Render Global Scale')) {
        final num v => v.toDouble(),
        _ => 1.0,
      };
      final scale = renderScale(frame.valueOf, agent);
      // The Telltale frame's z is mirrored in flutter_scene's.
      final t = entry.translation;
      final Matrix4 m;
      if (entry.cameraFacing == 0) {
        final at = p + r.transformed(Vector3(t.x, t.y, -t.z) * g);
        m = Matrix4.identity()
          ..setTranslation(at)
          ..setRotation(face)
          ..scaleByVector3(scale);
      } else {
        final q = entry.rotation;
        final local = Matrix4.compose(
          Vector3(t.x, t.y, -t.z),
          Quaternion(-q.x, -q.y, q.z, q.w),
          Vector3.all(1),
        );
        m = world.clone()
          ..scaleByVector3(scale)
          ..multiply(local);
      }
      final parent = n.parent!.globalTransform.clone()..invert();
      n.localTransform = parent..multiply(m);
    }
  }

  void update({
    required String? activeCamera,
    required double dt,
    Camera? camera,
  }) {
    final sw = Stopwatch()..start();
    var mark = 0;
    final laps = List<int>.filled(4, 0);
    void lap(int i) {
      final now = sw.elapsedMicroseconds;
      timing[i] += now - mark;
      laps[i] += now - mark;
      mark = now;
    }

    timedFrames++;
    _preDone = true;
    _activeCamera = activeCamera;
    frame.refresh();
    _placePaletteSets(camera);
    // The alpha sort key (0x67a990: layer, then depth quantized to 12 bits,
    // then the set's sub field; ascending, back to front): a blended node's
    // renderOrder is its layer plus that fraction, so flutter_scene's own
    // depth only breaks exact ties. The depth is the render object's (the
    // per-view entry +0x6c), one per agent: every set of the agent shares
    // it, so its blended sets keep their set order (0x6a4704 passes the set
    // index + 2 as sub). +0x6c is the view depth, −(view matrix column 2 ·
    // the point) (0x6ac44c–0x6ac48b, the view matrix from 0x5f6fe0), not
    // the distance: here of the centre of the agent's nodes' bounds
    // (INFERRED: the point), quantized over 0–200 units. With the distance,
    // the dialog's timer masks (x ±5.5, z 0.07 toward the camera) sorted
    // before the fourth choice button and cut it (run 20261022-111436 dump
    // 4). Per node, a split mesh's sets (obj_blockSlime's outer and inner
    // cubes) could swap order whenever the camera crossed a quantization
    // step between their two centres.
    final eye = camera?.position;
    final forward = camera?.forward;
    for (final MapEntry(key: agent, value: nodes) in _layered.entries) {
      final look = frame.agent(agent);
      final layer = look.renderLayer.toDouble();
      // While the layer, the nodes and their sort keys stay, the nodes off
      // the alpha path keep the layer they were given and only the blended
      // ones (their depth follows the camera) are ordered again (perf: an
      // Expando lookup per node per frame).
      final kept = _layerKept[agent];
      if (kept != null &&
          kept.version == _sortKeyVersion &&
          kept.layer == layer &&
          kept.count == nodes.length) {
        if (kept.blended.isEmpty) continue;
        final d = eye == null
            ? 0.0
            : _agentDepthKept(agent, nodes, eye, forward!);
        final q = ((1 - d * 0.005) * 4095).floor();
        for (final (n, sub) in kept.blended) {
          final order =
              layer + 0.4 * (q * 1024 + math.min(sub, 1023)) / 4194304;
          if (n.renderOrder != order) n.renderOrder = order;
        }
        continue;
      }
      final blended = <(Node, int)>[];
      double? agentDepth;
      for (final n in nodes) {
        var order = layer;
        if (_sortKey[n] case (final sub, true, _)) {
          blended.add((n, sub));
          final d = agentDepth ??= eye == null
              ? 0.0
              : _agentDepthKept(agent, nodes, eye, forward!);
          final q = ((1 - d * 0.005) * 4095).floor();
          order = layer + 0.4 * (q * 1024 + math.min(sub, 1023)) / 4194304;
        }
        if (n.renderOrder != order) n.renderOrder = order;
      }
      _layerKept[agent] = (
        version: _sortKeyVersion,
        layer: layer,
        count: nodes.length,
        blended: blended,
      );
    }
    lap(0);
    final cam = activeCamera == null
        ? null
        : _nodes[activeCamera.toLowerCase()];
    if (cam != null) {
      double readNum(String key, double d) =>
          switch (frame.valueOf(activeCamera!, key)) {
            final num n => n.toDouble(),
            _ => d,
          };
      _exposure = libm.dpow(2, readNum('Exposure', 0).toDouble());
      // The active camera pushes its FX Color into the scene's override
      // slot (0x5f3990).
      cameraFx = CameraFxColor.read(frame.valueOf, activeCamera!);
    }
    for (final l in frame.lights) {
      final n = _nodes[l.name.toLowerCase()];
      if (n == null) continue;
      final t = telltaleTransform(n.globalTransform);
      l
        ..position = t.position
        ..rotation = t.rotation
        ..direction = exeRotate(t.rotation, Vector3(0, 0, 1));
    }
    // FX Color's plane (scene keys or the camera's override) and the post
    // pass follow the frame's keys (chores fade them: duskToNight).
    final plane = colorPlaneNow = colorPlane(frame.scene, camera: cameraFx);
    final post = postColorFor(frame.scene);
    // Depth of field: the render camera's keys when it has DOF on, else the
    // scene's FX DOF keys (0x659a28, 0x66e176).
    final d = dof;
    if (d != null) {
      final sc = frame.scene;
      d.set(
        dofFor(
          afterEffects: sc.afterEffectsEnabled,
          camera: activeCamera == null
              ? null
              : DofKeys.camera(frame.valueOf, activeCamera),
          scene: sc.dof,
          vignetteMax: sc.dofVignetteMax,
          clipFar: switch (activeCamera == null
              ? null
              : frame.valueOf(activeCamera, 'Clip Plane - Far')) {
            final num n => n.toDouble(),
            _ => 600,
          },
          width: _screenWidth.round(),
          height: _screenHeight.round(),
        ),
      );
    }
    // The frame's light state is final: unchanged objects reuse their
    // lighting (perf spec R3 A2).
    frame.beginSolve();
    // The frame-wide material inputs (scene fog, exposure): when they equal
    // the last update's, an object whose agent look is the same instance has
    // the same inputs as then (an AgentLook is immutable and re-read only
    // when the agent's properties move; its draws' keys come from it), so
    // its list isn't rebuilt.
    final sc0 = frame.scene;
    final frameInputs = <Object?>[
      sc0.fogEnabled,
      sc0.fogNear,
      sc0.fogFar,
      sc0.fogColor,
      _exposure,
    ];
    final frameSame = _sameInputs(_frameInputs, frameInputs);
    _frameInputs = frameInputs;
    // The FX Color plane is one scene-wide constant (BufferScene's
    // sColorPlaneColor) that only `color_plane` reads: chores fade it every
    // frame (magnusCourtyard's camera pulses its opacity), so a change of it
    // alone rewrites that constant and rebuilds nothing.
    final planeSame = _lastPlane == plane;
    if (!planeSame) _lastPlane.setFrom(plane);
    _rebuilt = 0;
    lap(1);
    final boundFrame = ++_boundFrame;
    var skipped = 0;
    for (final o in _objects) {
      if (_unchanged(o, frameSame, planeSame)) {
        skipped++;
        continue;
      }
      _updateObject(o, boundFrame, frameSame, planeSame, plane, lap);
      _recordInputs(o);
    }
    _updateGlow();
    // The glow combine hands FX_PostColor its unclamped colour when both
    // run (S1's RGBM target holds up to 16; PostColor saturates last), so a
    // vignette over a bloomed highlight starts above 1: the display steps go
    // float for the frame (flutter_scene P43). Only where this binding's
    // glow and PostColor share a scene.
    final g = glow;
    final s = g?.scene;
    final shared = s != null && identical(s, _postScene);
    final carry = post != null && g != null && g.enabled && shared;
    if (g != null) g.carryHdr = carry;
    if (shared) {
      s.displayStepFormat = carry ? fgpu.PixelFormat.r16g16b16a16Float : null;
    }
    postColor
      ?..quantise = carry
      ..set(post);
    _updateOutlines(camera);
    if (onLap case final f?) {
      for (var i = 0; i < 4; i++) {
        f(_lapNames[i], laps[i] / 1000);
      }
      // Diagnostics (perf): objects whose material inputs changed, and
      // whether the frame-wide ones did.
      f('count.look.rebuilt', _rebuilt.toDouble());
      f('count.look.skipped', skipped.toDouble());
      f('count.look.agentsReread', frame.agentsDropped.toDouble());
      if (!frameSame) f('count.look.frameChanged', 1);
    }
  }

  var _rebuilt = 0;

  /// Bumped by [applyTextures] (it moves sets' texture overrides and
  /// visibility, which [_updateObject] applies).
  int _textureVersion = 0;

  /// Whether nothing [_updateObject] reads for [o] moved since it last ran
  /// for it: the frame-wide inputs and FX plane, the scene look, the agent
  /// look (and its sets' UV keys), the texture overrides, its lighting
  /// version (LookFrame.lightingVersion), no variant waiting, and the world transforms of every node
  /// its group's sphere and LightEnv point come from. Then it would write
  /// nothing: most objects are static between camera cuts (perf).
  bool _unchanged(_Object o, bool frameSame, bool planeSame) {
    final last = o.last;
    if (last == null || !frameSame || !planeSame) return false;
    final look = frame.agent(o.look.agent);
    if (!identical(look, last.look) ||
        !identical(o.inputsLook, look) ||
        o.inputsDraws != o.draws.length ||
        !identical(frame.scene, last.scene) ||
        last.textures != _textureVersion) {
      return false;
    }
    for (final d in o.draws) {
      if (d.variantLoaded ||
          d.uvEpoch != look.textureTransformEpochOf(d.tt.diffuseTexture) ||
          d.instanceEpoch != look.textureInstanceEpochOf(d.tt.diffuseTexture) ||
          d.emissiveEpoch != look.textureInstanceEpochOf(d.emissiveFile)) {
        return false;
      }
    }
    final v = last.versions;
    final draws = o.bound.draws;
    if (v.length != draws.length + 1) return false;
    for (var i = 0; i < draws.length; i++) {
      // ignore: invalid_use_of_internal_member
      if (draws[i].node.worldTransformVersion != v[i]) return false;
    }
    final env = o.lightEnvNode ?? o.agentNode;
    // ignore: invalid_use_of_internal_member
    if ((env?.worldTransformVersion ?? -1) != v[draws.length]) return false;
    // Last: the sphere is the one its last update placed (the transforms
    // didn't move), which the lights' reach is taken against.
    return last.group == frame.lightingVersion(o.look);
  }

  void _recordInputs(_Object o) {
    final draws = o.bound.draws;
    final last = o.last ??= _ObjectInputs();
    final v = last.versions.length == draws.length + 1
        ? last.versions
        : last.versions = Int64List(draws.length + 1);
    for (var i = 0; i < draws.length; i++) {
      // ignore: invalid_use_of_internal_member
      v[i] = draws[i].node.worldTransformVersion;
    }
    final env = o.lightEnvNode ?? o.agentNode;
    // ignore: invalid_use_of_internal_member
    v[draws.length] = env?.worldTransformVersion ?? -1;
    last
      ..look = frame.agent(o.look.agent)
      ..scene = frame.scene
      ..textures = _textureVersion
      ..group = frame.lightingVersion(o.look);
  }

  /// [preApply]'s next object, and whether it finished.
  int _preCursor = 0;
  bool _preDone = false;

  /// Whether [preApply] (or an [update]) did the first update's work.
  bool get preApplied => _preDone;

  /// Before the look's first [update] (a preloaded scene not shown yet):
  /// spends up to [budget] of that update's per-object work (lighting and
  /// material constants, read from the frame as it is now), so the first
  /// shown frame applies only what changed since (perf: a new host's first
  /// update wrote every constant of every draw, 90 ms at the recap's
  /// switches). Returns whether it is done; a later [update] makes it so.
  /// Frame-wide inputs (fog, exposure, the FX Color plane) changing between
  /// two calls redo the objects done so far.
  bool preApply(Duration budget) {
    if (_preDone) return true;
    final sw = Stopwatch()..start();
    // The looks and lights are read once, at the first slice: a re-read in
    // every slice cost tens of ms in one frame (a hidden host's agents keep
    // moving; the recap). What later slices compute from them is a cache
    // the first update re-checks (it refreshes, and an object it skips must
    // match its record, which a slice doesn't leave).
    if (_preCursor == 0) frame.refresh();
    for (final l in frame.lights) {
      final n = _nodes[l.name.toLowerCase()];
      if (n == null) continue;
      final t = telltaleTransform(n.globalTransform);
      l
        ..position = t.position
        ..rotation = t.rotation
        ..direction = exeRotate(t.rotation, Vector3(0, 0, 1));
    }
    final plane = colorPlaneNow = colorPlane(frame.scene, camera: cameraFx);
    frame.beginSolve();
    final sc0 = frame.scene;
    final frameInputs = <Object?>[
      sc0.fogEnabled,
      sc0.fogNear,
      sc0.fogFar,
      sc0.fogColor,
      _exposure,
    ];
    final frameSame = _sameInputs(_frameInputs, frameInputs);
    _frameInputs = frameInputs;
    final planeSame = _lastPlane == plane;
    if (!planeSame) _lastPlane.setFrom(plane);
    if ((!frameSame || !planeSame) && _preCursor > 0) {
      // The objects done so far took the old frame-wide inputs: redone.
      for (var i = 0; i < _preCursor; i++) {
        _objects[i]
          ..inputs = null
          ..last = null;
      }
      _preCursor = 0;
    }
    final boundFrame = ++_boundFrame;
    while (_preCursor < _objects.length && sw.elapsed < budget) {
      // Done ahead with this moment's inputs: the first update redoes it
      // rather than skip it against an older record.
      final o = _objects[_preCursor++]..last = null;
      _updateObject(o, boundFrame, frameSame, planeSame, plane, null);
    }
    return _preDone = _preCursor == _objects.length;
  }

  /// One object's lighting and material constants for this frame (the body
  /// of [update]'s loop, also run by [preApply]).
  void _updateObject(
    _Object o,
    int boundFrame,
    bool frameSame,
    bool planeSame,
    Vector4 plane,
    void Function(int i)? lap,
  ) {
    _bound(o, boundFrame);
    // The LightEnv point (Telltale frame) only where the solve samples
    // the probes; it reads no point otherwise.
    final env = o.lightEnvNode ?? o.agentNode;
    final p =
        env == null ||
            frame.probes == null ||
            !frame.scene.lightEnvEnabled ||
            !frame.agent(o.look.agent).lightEnv
        ? null
        : mirrorTransform(env.globalTransform).getTranslation();
    final lighting = frame.solve(o.look, lightEnvPoint: p);
    final id = o.id;
    final last = o.packed;
    // Reused lighting packs to the same constants: nothing to write.
    final reuse = o.look.reused && last != null;
    // Only what changed reaches the materials (most objects are static
    // between camera cuts; each write costs CPU time per draw). The
    // object's map is packed once, then rewritten in place: no per-frame
    // maps that outlive the frame.
    final changed = _changed..clear();
    final Map<String, Vector4> packed;
    if (reuse) {
      packed = last;
    } else if (last == null) {
      packed = o.packed = packLighting(lighting);
      changed.addAll(packed.keys);
    } else {
      packed = last;
      final now = packLightingInto(_scratch, lighting);
      for (final k in lightingKeys) {
        final v = now[k]!;
        final was = last[k]!;
        if (was != v) {
          changed.add(k);
          was.setFrom(v);
        }
      }
    }
    _packed[id] = packed;
    lap?.call(2);
    // The material constants follow the agent's and the scene's keys each
    // frame (chores key fog, colours, constant alpha: 3e review I1); they
    // are rebuilt only when one of their inputs changed.
    final look = frame.agent(o.look.agent);
    final sc = frame.scene;
    final bool rebuild;
    // A texture instance's keys read again for the same look (their epoch
    // moved: the Wither cube's Glow Intensity pulse) go through the inputs
    // as a new look's would.
    var instancesRead = false;
    for (final d in o.draws) {
      d.readKeys(look);
      if (d.instanceRead) {
        d.instanceRead = false;
        instancesRead = true;
      }
    }
    if (frameSame &&
        o.inputs != null &&
        identical(o.inputsLook, look) &&
        o.inputsDraws == o.draws.length &&
        !instancesRead) {
      rebuild = false;
    } else {
      final inputs = [
        sc.fogEnabled,
        sc.fogNear,
        sc.fogFar,
        sc.fogColor,
        look.fogOverride,
        look.fogMeshEnabled,
        look.fogMeshNear,
        look.fogMeshFar,
        look.fogMeshColor,
        look.diffuseColor,
        look.emissionColor,
        look.alphaRef,
        look.vertexAlpha,
        look.specularColor,
        look.specularIntensity,
        _exposure,
        look.renderFxColorEnabled,
        look.renderColorCorrection,
        // Chores key the diffuse texture's Light Color Diffuse (the heart
        // outline's hit flash). Its Move/Scale keys (fx_blockBreak's crack,
        // the burning trees' fire flipbooks every frame) feed `uv_xform`
        // alone: written below without a rebuild.
        for (final d in o.draws) d.tintKeys,
        // The texture instance's draw keys and the alpha mode they give.
        for (final d in o.draws) d.instanceKeys,
        for (final d in o.draws) d.emissiveKey,
        // The detail map's Alpha (the enchanted items' glow chores).
        for (final d in o.draws) d.detailAlpha,
        look.alphaForced,
        look.alphaPath,
        look.blendDepthWrite,
        look.render3DAlpha,
      ];
      rebuild = !_sameInputs(o.inputs, inputs);
      if (rebuild) _rebuilt++;
      o
        ..inputs = inputs
        ..inputsLook = look
        ..inputsDraws = o.draws.length;
    }
    for (final d in o.draws) {
      if (rebuild) {
        // The alpha path follows the instance's Alpha Mode and forced
        // alpha; a set that starts to glow joins the glow draws.
        d.mode = _modeOf(d.tt, look);
        _useVariant(o, d, look, d.mode);
        _usePreDepth(d, look);
        if (!d.inGlow && glow != null && _glows(d, look)) {
          d.inGlow = true;
          _glowDraws.add((o.look.agent, d));
        }
      } else if (d.variantLoaded) {
        // A variant that finished loading since.
        d.variantLoaded = false;
        _useVariant(o, d, look, d.mode);
        _usePreDepth(d, look);
      }
      for (final k in changed) {
        d.material.parameters.setVec4(k, packed[k]!);
      }
      final keysRead = d.keysRead;
      d.keysRead = false;
      if (rebuild) {
        d.spec = _spec(d.tt, look);
      } else {
        // As materialParams writes them: the texture's UV keys (new only
        // when the keys were re-read), and the plane unless the agent
        // opts out.
        if (keysRead) {
          final uv = d.statics['uv_xform'];
          if (uv != null && uv != d.uvKeys) {
            uv.setFrom(d.uvKeys);
            d.material.parameters.setVec4('uv_xform', uv);
          }
          final rot = d.statics['uv_rot'];
          if (rot != null && rot != d.uvRot) {
            rot.setFrom(d.uvRot);
            d.material.parameters.setVec4('uv_rot', rot);
          }
          if (d.tt.detail != null) _writeDetail(d);
        }
        if (!planeSame) {
          final want = look.renderFxColorEnabled ? plane : _zero4;
          final was = d.statics['color_plane'];
          if (was != null && was != want) {
            was.setFrom(want);
            d.material.parameters.setVec4('color_plane', was);
          }
        }
      }
      // `<diffuse stem> - Visible` (0x6a1ed4: the mesh pass skips the set).
      d.prim?.visible = !d.textureHidden && d.visibleKey;
      if (d.preDepthPrim case final p?) {
        p.visible = d.preDepthWanted && d.prim!.visible;
        if (d.preDepthWanted && keysRead) {
          final uv = d.statics['uv_xform'];
          if (uv != null) {
            (p.material as PreprocessedMaterial).parameters.setVec4(
              'uv_xform',
              uv,
            );
          }
        }
      }
      // `<stem> - Texture` (0x6a4790): chores swap the texture.
      _showTexture(d, d.lookTexture ?? d.overrideTexture);
      // VAR_SPECULAR_LIGHT follows this frame's slots (S2 §2).
      final specOn = specularOn(d.spec, lighting);
      if (!rebuild && specOn == d.specOn) continue;
      d.specOn = specOn;
      final c = _constantsFor(
        d.tt,
        look,
        sc,
        _exposure,
        d.spec,
        specOn,
        plane,
        mode: d.mode,
        instance: d.instanceKeys,
        emissiveKey: d.emissiveKey,
      );
      for (final MapEntry(:key, :value) in c.entries) {
        if (d.statics[key] != value) {
          d.material.parameters.setVec4(key, value);
        }
      }
      d.statics = c;
    }
    lap?.call(3);
  }

  /// [d]'s detail matrix as `detail_xform` and the xy of `detail_move`
  /// (DETAIL_TEXTURE), when they moved.
  void _writeDetail(_Draw d) {
    final x = d.statics['detail_xform'], mv = d.statics['detail_move'];
    if (x == null || mv == null) return;
    final m = d.detailMatrix.m, t = d.detailMatrix.t;
    if (x != m) {
      x.setFrom(m);
      d.material.parameters.setVec4('detail_xform', x);
    }
    if (mv.x != t.x || mv.y != t.y) {
      mv
        ..x = t.x
        ..y = t.y;
      d.material.parameters.setVec4('detail_move', mv);
    }
  }

  static const _lapNames = [
    'look.refresh',
    'look.lights',
    'look.solve',
    'look.apply',
  ];

  /// Each frame's sub-laps (`look.refresh`, `look.lights`, `look.solve`,
  /// `look.apply`) in ms, for the player's profiler.
  void Function(String name, double ms)? onLap;

  /// Each hull's draw condition, BufferOutline, fog/exposure/alpha-test
  /// constants and the render camera for this frame (REPORT-outline §2.2–2.4).
  void _updateOutlines(Camera? camera) {
    var drawn = 0;
    for (final o in _outlines) {
      final look = frame.agent(o.agent);
      final on = outlineDrawn(
        o.tt.flags,
        colorWrite: look.renderColorWrite,
        toonOutline: look.toonOutline,
      );
      if (on) drawn++;
      final shown = on && camera is PerspectiveCamera;
      o.prim.visible = shown;
      if (!identical(o.bufferLook, look) || o.bufferShown != shown) {
        o
          ..bufferLook = look
          ..bufferShown = shown;
        setOutlineBuffer(
          o.material,
          outlineBuffer(
            o.tt.outline,
            override: look.overrideToonOutlineColor,
            color: look.toonOutlineColor,
          ),
          drawn: shown,
          alphaTest: o.tt.alphaTest,
        );
      }
      if (!shown) continue;
      setOutlineCamera(o.material, camera, _aspect);
      // The set's texture matrix (its Move/Scale/Rotate keys move it
      // without a constants rebuild).
      if (o.set case final d?) {
        if (d.statics['uv_xform'] case final uv? when uv != o.uvXform) {
          o.uvXform.setFrom(uv);
          o.material.parameters.setVec4('uv_xform', o.uvXform);
        }
        if (d.statics['uv_rot'] case final rot? when rot != o.uvRot) {
          o.uvRot.setFrom(rot);
          o.material.parameters.setVec4('uv_rot', o.uvRot);
        }
      }
      final plane = colorPlaneNow;
      // The alpha mode comes from the texture instance's keys, which can
      // move under the same look (LookFrame.refresh).
      final instance = look.textureInstanceEpochOf(o.tt.diffuseTexture);
      if (identical(o.constantsLook, look) &&
          o.constantsInstance == instance &&
          identical(o.constantsScene, frame.scene) &&
          o.constantsExposure == _exposure &&
          o.constantsPlane == plane) {
        continue;
      }
      o
        ..constantsLook = look
        ..constantsInstance = instance
        ..constantsScene = frame.scene
        ..constantsExposure = _exposure
        ..constantsPlane.setFrom(plane);
      final c = _materialConstants(
        o.tt,
        look,
        frame.scene,
        _exposure,
        plane,
      );
      // The hull takes the mesh draw's variant mask (REPORT-outline §2.2),
      // VAR_COLOR_CORRECTION included.
      for (final k in const [
        'lm',
        'misc',
        'fog_color',
        'fog_params',
        'color_plane',
      ]) {
        o.material.parameters.setVec4(k, c[k]!);
      }
    }
    outlineDraws = drawn;
  }

  /// The glow pass's g per material (mGlowIntensity or the texture
  /// instance's Glow Intensity, × sVertexAlpha, REPORT-glow §2.1) and its
  /// gate (§3.1, §3.6) for this frame. Sets on the alpha path draw the mask
  /// too (the Glow pass takes every glow draw, 0x6a3f2c: no translucency
  /// test), through SceneGlow's VAR_ALPHA variant (× tex.a) for modes with
  /// VAR_ALPHA.
  void _updateGlow() {
    final g = glow;
    if (g == null) return;
    final sc = frame.scene;
    final visible = <double>[];
    for (final (agent, d) in _glowDraws) {
      // A set hidden by its texture's Visible key doesn't glow either
      // (INFERRED: the glow pass's handling of +0x24 is untraced).
      var shown = d.prim?.visible ?? true;
      for (Node? n = d.node; n != null; n = n.parent) {
        if (!n.visible) shown = false;
      }
      final look = frame.agent(agent);
      d.readKeys(look);
      final v = shown ? d.glow(look) : 0.0;
      g.glow[d.material] = v;
      visible.add(v);
      final opaque = _isOpaqueAsset(d.asset);
      // ps 3949–3951: + emissive.r · I/2 (vertex alpha scales only the
      // constant term), × the alpha-test factor or tex.a.
      final em = d.emissiveMap;
      // An alpha-tested opaque set glows only where its texture passes the
      // test (SceneGlow's ALPHA_TEST variant); the plain mask covered the
      // whole set, a box of glow round Ep104's beacon fire
      // (fx_fireBlockFlames, run 20261025-082517 dump 11).
      if (em != null || !opaque || modeAlphaTests(d.mode)) {
        final scale = em != null && shown
            ? emissiveIntensity * d.emissiveKey / 2
            : 0.0;
        g.emissive[d.material] = GlowMaskEmissive(
          emissive: em,
          diffuse: d.diffuseMap,
          constant: v,
          emissiveScale: scale,
          alphaTest: opaque
              ? modeAlphaTests(d.mode)
              : modeAlphaTests(d.mode) && !modeHasVarAlpha(d.mode),
          variableAlpha: modeHasVarAlpha(d.mode) && !opaque,
          uvXform: d.uvKeys,
          diffuseSampler: d.diffuseSampler,
        );
        if (scale > 0) visible.add(1);
      }
    }
    g
      ..bloomThreshold = sc.bloomThreshold
      ..bloomIntensity = sc.bloomIntensity
      ..enabled = glowEnabled(
        sc.afterEffectsEnabled,
        visible,
        bloomIntensity: sc.bloomIntensity,
      );
  }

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

  /// The object's bounding sphere this frame (Telltale frame): its light
  /// group state's sphere ([_GroupBound]), the sets' mBoundingSpheres merged
  /// in set order (0x69d9c0 → 0x69bf00 → 0x999ff0). Each set's centre is
  /// placed by its node (the agent's transform; the exe merges in mesh space
  /// and places the merged centre, the same under a rigid transform); radii
  /// are not scaled (0x688350 scales only by its 1.0/1.1 factor).
  void _bound(_Object o, int frame) {
    final b = o.bound;
    if (b.frame != frame) {
      b.frame = frame;
      final c = b.center..setZero();
      var r = 0.0;
      final v = b._c;
      for (final d in b.draws) {
        final s = d.tt.sphereCenter;
        v.setValues(s.x, s.y, -s.z);
        d.node.globalTransform.transform3(v);
        v.setValues(v.x, v.y, -v.z);
        r = mergeSphere(c, r, v, d.tt.sphereRadius);
      }
      // 1.1f (0xc4b194) for a render object with a skinned mesh, else 1.0.
      b.radius = b.deformable ? _f32(_f32(r) * _f32(1.1)) : r;
    }
    if (o.draws.isEmpty) return;
    // A fresh center each frame: the look keeps the last one to compare.
    o.look
      ..center = b.center.clone()
      ..radius = b.radius;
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
