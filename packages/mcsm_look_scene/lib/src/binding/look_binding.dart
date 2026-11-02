import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_scene/fscene.dart';
import 'package:flutter_scene/gpu.dart' as gpu;
import 'package:flutter_scene/scene.dart';
// The display-step format (flutter_scene P43) takes the engine's PixelFormat.
// ignore: implementation_imports
import 'package:flutter_scene/src/gpu/gpu.dart' as fgpu;
// ignore: implementation_imports
import 'package:flutter_scene/src/render/pipeline_warm.dart';
// ignore: implementation_imports
import 'package:flutter_scene/src/render/render_scene.dart' show RenderItem;
// ignore: implementation_imports
import 'package:flutter_scene/src/render/viewport_camera.dart'
    show cullingFrustum;
import 'package:mcsm_jobs/mcsm_jobs.dart' show lowerThreadQos, restoreThreadQos;
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_math/libm.dart' as libm;
import 'package:mcsm_slice_scene/mcsm_slice_scene.dart'
    show loadPace, telltaleCamera;
import 'package:vector_math/vector_math.dart';

import '../draw/materials.dart';
import '../draw/outline.dart';
import '../draw/shared_targets.dart';
import '../instancing/tt_mesh_instancing.dart';
import '../post/depth_of_field.dart';
import '../post/display_space.dart';
import '../post/glow.dart';
import '../post/glow_mask.dart';
import '../post/post_color.dart';
import '../shadows/gobo_color.dart';
import '../shadows/shadows.dart';
import 'agent_bounds.dart';

part 'look_attach.dart';
part 'look_constants.dart';
part 'look_debug.dart';
part 'look_layers.dart';
part 'look_prewarm.dart';
part 'look_textures.dart';
part 'look_types.dart';
part 'look_update.dart';
part 'look_variants.dart';
part 'render_textures.dart';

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

  /// sRandomLookup, for receivers whose opaque variant loads after attach.
  gpu.Texture? _randomLookup;
  double _screenWidth = 0, _screenHeight = 0;

  final _depthKept = <String, _KeptMid>{};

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
