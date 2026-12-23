import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart'
    show SliceAgent, SliceIndex, lowerName;
import 'package:mcsm_particles/gameapp.dart' show ParticleCamera;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_assets/prismarine_assets.dart'
    show GltfDocument, readGlb;
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:prismarine_kept/prismarine_kept.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:vector_math/vector_math.dart';

import '../../frame/frames.dart';
import '../../frame/fscene_vertices.dart';
import '../../frame/glb_source.dart';
import '../../frame/look_frame.dart';
import '../../frame/scene_look.dart';
import '../../lighting/light.dart';
import '../../lighting/lighting.dart';
import '../../lighting/specular.dart';
import '../../materials/agent_look.dart';
import '../../materials/draw_constants.dart';
import '../../materials/materials.dart';
import '../../materials/outline.dart';
import '../../materials/pack.dart';
import '../../post/anti_aliasing.dart';
import '../../post/depth_of_field.dart';
import '../../post/extended_range.dart' show extendedFramePost;
import '../../post/glow.dart';
import '../../post/look_grade.dart';
import '../../post/middle_grey.dart';
import '../../post/post_color.dart';
import '../../shadows/gobo.dart';
import '../../shadows/occlusion_cells.dart';
import '../../shadows/occlusion_filter.dart';
import '../../shadows/shadows.dart';
import '../../text/text2_params.dart';
import '../../text/text_layout.dart';
import '../constant_block.dart' show RenderPrefs;
import '../ecs/agent_boxes.dart';
import '../frame_look.dart';
import '../frame_source.dart';
import '../lighting/lamp_places.dart';
import '../look_light.dart';
import '../msvc_sort.dart';
import '../overlay_source.dart';
import '../shader_index.dart';
import '../sky_paint.dart';
import '../surface_look.dart';
import '../tables/effect_table.g.dart';
import '../texture_file.dart';
import '../texture_range.dart';
import '../texture_texels.dart';
import 'agent_memo.dart';
import 'agent_reads.dart';
import 'caster_box_math.dart';
import 'effect_programs.dart';
import 'frame_builder.dart';
import 'frame_context.dart';
import 'joint_info_math.dart';
import 'lamp_budget.dart';
import 'mirrored_camera.dart';
import 'post_color_draws.dart' show postColorDraw;
import 'post_draws.dart' show PostDraws;
import 'role_pool.dart';
import 'screen_quads.dart';
import 'sky_disc.dart';
import 'sprite_draws.dart';
import 'ui_cursor.dart' show cursorRect;
import 'upscale_pass.dart' show upscaleDraws;

part 'look_agent_draws.dart';
part 'look_agent_keep.dart';
part 'look_agent_memo.dart';
part 'look_agent_sets.dart';
part 'look_agent_walk.dart';
part 'look_caster_boxes.dart';
part 'look_duplicates.dart';
part 'look_glb.dart';
part 'look_glow_keep.dart';
part 'look_joints.dart';
part 'look_kept.dart';
part 'look_lamps.dart';
part 'look_mod_passes.dart';
part 'look_outline_plan.dart';
part 'look_over.dart';
part 'look_particle_plan.dart';
part 'look_post_plan.dart';
part 'look_prepass_main.dart';
part 'look_programs.dart';
part 'look_render_textures.dart';
part 'look_screen_overlays.dart';
part 'look_shadow_keep.dart';
part 'look_shadow_masks.dart';
part 'look_shadow_plan.dart';
part 'look_steady.dart';
part 'look_sky.dart';
part 'look_sunlit.dart';
part 'look_text_plan.dart';
part 'look_textures.dart';
part 'look_views.dart';
part 'skin_once.dart';

/// S1's frame on the renderer (the renderer merge): built from the frame
/// source as S1's look draws it on flutter_scene, through S1's programs
/// (the app's effects, [LookPrograms]) and the same constants
/// (draw_constants.dart): the shown 3D scene's shadows, main pass and
/// display chain, then each UI scene and other 3D scene drawn over it as
/// its own layer (look_views.dart).
class LookPasses extends PassSet {
  LookPasses(this.slice, {super.width, super.height});

  /// The slice directory (meshes and textures).
  final String slice;

  /// The frame context's index, which holds no programs: S1's programs are
  /// the app's.
  late final _index = ShaderIndex.empty(OverlaySource(slice).at('shaders'));

  /// The context the frame being built goes into: its targets, passes and
  /// frame roles' bytes.
  late FrameContext _context;

  /// The skinned draws skinned once a frame (skin_once.dart).
  final _skins = _SkinOnce();

  /// The views' rows in the look store (look_caster_boxes.dart).
  final _rows = _AgentRows();

  /// The view's kept slots: the frame's passes published by comparison with
  /// the last frame's (the one builder's spec, fold 3).
  final _slots = FrameSlots();

  /// Whether skinned draws are skinned once a frame (skin_once.dart).
  /// Without it each skins in its vertex stage.
  bool skinOnce = true;

  /// The tag on the targets of the scenes being built: none at the view's
  /// size, `@w` at a render scale's work size, so the 3D scenes and the UI
  /// scenes after them (the view's size) share no target in a frame, and
  /// `@rtt<w>x<h>` for a render texture's view (look_render_textures.dart).
  String _tag = '';

  /// The target [name] of the scenes being built.
  String _n(String name) => _tag.isEmpty
      ? name
      // alloc: once per target name and tag
      : (_tagged[_tag] ??= {})[name] ??= '$name$_tag';
  final _tagged = <String, Map<String, String>>{};

  /// The frame's next render pass named [name] with [draws]: its slot's
  /// scratch pass ([FrameSlots.slotPass]), placed in the frame by the
  /// caller. A pass the pulled layout draws (S1's, mcsm_look_scene's
  /// `ttPulledLayout`) takes its draws as rows, in their order, kept as one
  /// set while they hold ([keptRowSet]): the runner then reuses last
  /// frame's pulled forms of them instead of making each again.
  RenderPassPlan _pass(
    String name,
    List<Attachment> colors,
    Attachment? depth,
    List<DrawPlan> draws, {
    List<_DrawOnce>? onces,
  }) {
    final pass = _slots.slotPass(name, colors, depth);
    // A skinned draw's form skinned once a frame (skin_once.dart), from its
    // record at its place in [onces] when given.
    final once = _onceDraws..clear();
    if (!_rowPasses.contains(name) &&
        !name.startsWith('main ') &&
        !name.startsWith('rtt ')) {
      for (var i = 0; i < draws.length; i++) {
        final d = draws[i];
        once.add(_skinnedOnce(d, onces?[i] ?? _onceOf(d)));
      }
      return pass..draws.addAll(once);
    }
    final ids = _rowIds..clear();
    for (var i = 0; i < draws.length; i++) {
      final d = draws[i];
      final o = onces?[i] ?? _onceOf(d);
      final r = _skinnedOnce(d, o);
      once.add(r);
      ids.add(_rowIdOf(r, o));
    }
    return pass..rows = keptRowSet(name, ids, once);
  }

  /// The passes S1's pulled layout draws as rows (mcsm_look_scene's
  /// `ttPulledLayout.passes`; a UI scene's own main pass and a render
  /// texture's view by their prefixes). The depth of field's linear depth
  /// pulls too, but its draws are made each frame: it is in few shots.
  static final _rowPasses = {
    'main',
    _overPass,
    'occlusion',
    'shadow_maps',
    'glow_mask',
    'glow_over',
    ..._sunMaps,
    _sunGlass,
    ..._lampPasses,
  };
  final _rowIds = KeptList<int>();
  final _onceDraws = KeptList<DrawPlan>();

  /// The glow mask's and the glow over's draws by the main pass's draw
  /// (look_glow_keep.dart). The scratch of a glow block's values and of the
  /// camera's axis.
  final _glowMasks = Expando<_GlowKept>('glow mask');

  /// The particles' sprite blocks, plain and additive, for the exposure in
  /// [_particleExposure], and their atlas samplers by texture
  /// (look_particle_plan.dart).
  final _particleSprites = <Uint8List>[];
  final _particleExposure = Float64List(1);
  final _atlasSamplers = <String?, SamplerState>{};

  /// Each view's kept particle draws by emitter, by the view's FrameInfo
  /// role (look_particle_plan.dart).
  final _particleViews = HashMap<Uint8List, _ParticleView>.identity();
  final _glowOvers = Expando<_GlowKept>('glow over');

  /// Counts the glow passes built, the stamp of the draws that a pass took.
  int _glowPass = 0;
  final _glowValues = Float32List(8);
  late final _glowBits = Uint32List.view(_glowValues.buffer);
  late final _glowBits4 = Uint32List.view(_glowValues.buffer, 0, 4);
  final _glowAxis = Float32List(4);
  late final _glowAxisBytes = _glowAxis.buffer.asUint8List();
  final _glowAxisRoles = <String, FrameRole>{};
  var _nextRowId = 0;

  /// The target [name] of the scenes being built as a texture, one object
  /// per target.
  TargetTexture _tex(String name) {
    final n = _n(name);
    // alloc: once per target
    return _texes[n] ??= TargetTexture(n);
  }

  final _texes = <String, TargetTexture>{};

  /// [plain] (an attachment on a target by its plain name) on the target
  /// of the scenes being built.
  Attachment _on(Attachment plain) => _tag.isEmpty
      ? plain
      // alloc: once per tag
      : (_onTagged[_tag] ??= HashMap.identity())[plain] ??= _retarget(plain);
  final _onTagged = <String, HashMap<Attachment, Attachment>>{};

  // alloc: once per attachment at a render scale
  Attachment _retarget(Attachment a) => Attachment(
    _n(a.target),
    mip: a.mip,
    layer: a.layer,
    clear: a.clear,
    clearDepth: a.clearDepth,
    clearStencil: a.clearStencil,
    srgb: a.srgb,
  );

  /// The frame's final anti-aliasing where its scene takes it: null as the
  /// prefs pick it, else this one (comparisons against captures).
  FinalAntiAliasing? antiAliasing;

  final _glbs = <String, _Glb?>{};
  final _textFonts = <String, TextFont?>{};

  /// Whether the slice has a texture's PNG, by lower-case name.
  final _inSlice = <String, bool>{};

  /// Each text agent's params, layouts and vertices (look_text_plan.dart).
  final _textMemos = <String, _TextMemo>{};

  /// Each texture's KTX2 head (sliceTextureInfo) by stem, read
  /// once: the slice's files never change while it plays.
  final _textureInfos = <String, Map<String, Object?>?>{};
  Map<String, Object?>? _textureInfo(String stem) =>
      _textureInfos.putIfAbsent(stem, () => sliceTextureInfo(slice, stem));

  /// Each texture's address modes (U, V, W) by lower-case stem.
  final _address = <String, List<String>>{};
  final _objects = <String, LookObject>{};

  /// Each set's kept state by view, agent and set (look_agent_draws.dart).
  final _setStates =
      HashMap<String, HashMap<String, HashMap<String, _SetState>>>();

  /// Each agent's S1Object by view and agent (look_agent_draws.dart).
  final _agentObjects = HashMap<String, HashMap<String, _AgentObject>>();

  /// The view's skinned FrameInfo (an identity model matrix and the
  /// camera): one role a view and frame for every skinned set's draw.
  Uint8List? _skinnedInfo;

  /// Each set's occlusion draw as last made, by the set's draw, and the
  /// shadow passes' blocks kept while their bytes hold
  /// (look_shadow_plan.dart).
  final _occlusionMemos = Expando<_OcclusionMemo>();
  final _shadowInfoRoles = <String, FrameRole>{},
      _prepassRoles = <String, FrameRole>{};
  final _steady = _SteadyParams();
  final _jointRoles = KeptMap<Uint8List, _JointState>.identity();
  final _zeroInfos = <int, Uint8List>{};
  final _goboTextures = <String, FileTexture>{};
  final _shadowScratch = _ShadowScratch();

  /// Each set's caster draws by the set's params (its set state's), then
  /// the view and the map (look_shadow_keep.dart).
  final _casterMemos = Expando<Map<String, List<_CasterMemo?>>>();
  final _casterInfos = <String, HashMap<Uint8List, List<_CasterInfo?>>>{};
  int _casterRoles = 0;

  /// The frame's draws kept from frame to frame (look_kept.dart), by place:
  /// a full-screen draw by its pass and position, a mesh draw by its pass,
  /// the pass's occurrence in the frame, its label and the label's
  /// occurrence in the pass (each place's key made once).
  final _keep = DrawKeep();
  final _screenKeys = <String, List<String>>{};
  final _placeKeys = HashMap<String, List<HashMap<String, List<String>>>>();

  /// This frame's count of each pass name, and of each label in the pass
  /// being kept.
  final _keptPassCount = KeptMap<String, int>();
  final _keptLabelCount = KeptMap<String, int>();

  /// Each set's constants block (defaults and ttDrawConstants) with what
  /// made it, by agent and set, the look's texture epoch among it.
  final _constants =
      <
        (String, String),
        ({
          AgentLook look,
          int textureEpoch,
          SceneLook scene,
          double exposure,
          bool specOn,
          int mode,
          Vector4 plane,
          Float32List base,
          SurfaceLook? surfaces,
        })
      >{};

  /// Writes [m]'s MaterialParams members into [params].
  static void _put(Float32List params, Map<String, Vector4> m) {
    for (final key in m.keys) {
      if (_paramAt[key] case final i?) params.setAll(i * 4, m[key]!.storage);
    }
  }

  /// The mesh draws' pieces that hold from frame to frame, one object each
  /// (allocated once; the kept draws compare them by identity first).
  final _states = <(bool, bool, bool, DrawBlend, bool), DrawState>{};
  final _preDepthStates = <(bool, bool), DrawState>{};
  final _samplers = Expando<Map<int, SamplerState>>();
  final _textureMapsBy =
      <String, Expando<Map<TextureRef, Map<String, TextureRef>>>>{};
  List<double> get _viewport =>
      _viewportOf.$1 == width && _viewportOf.$2 == height
      ? _viewportOf.$3
      : (_viewportOf = (
          width,
          height,
          [0, 0, width.toDouble(), height.toDouble(), 0, 1],
        )).$3;
  (int, int, List<double>) _viewportOf = (0, 0, const []);

  /// A set's textures with [diffuse] (its own, a swap or a render texture),
  /// one map per target tag: the shadow passes bind each view's occlusion
  /// buffer into it (look_shadow_plan.dart), so views of other sizes in a
  /// frame (a render texture's, a render scale's) keep their own.
  Map<String, TextureRef> _texturesOf(TtMaterial tt, TextureRef diffuse) =>
      // alloc: once per tag
      ((_textureMapsBy[_tag] ??= Expando())[tt] ??= {})[diffuse] ??= {
        'diffuse_map': diffuse,
        'light_map': _file(tt.lightmap),
        'emissive_map': _file(tt.emissive),
        'aux_map': _file(tt.environment ?? tt.normalMap ?? tt.detail),
        'tt_occlusion': _black,
      };

  /// Each agent's sets, bounds and draws as last made, by agent, look frame
  /// and view (look_agent_draws.dart): a scene's render textures draw it from
  /// other cameras in the same frame.
  final _agentMemos = <String, HashMap<LookFrame, AgentMemo>>{};

  /// The agent memos of the view being built, by agent number.
  AgentMemo _memos = AgentMemo();

  /// Each view's camera as last built, and the view being built's stamp,
  /// which moves when its camera moves.
  final _viewCameras = <String, _ViewCamera>{};
  int _viewStamp = -1;

  /// The records of the view's walk of its agents (look_agent_walk.dart).
  final _walks = _AgentWalks();

  final _cullSphere = Sphere.centerRadius(Vector3.zero(), 0);
  final _toMid = Vector3.zero();

  /// The label of the view being built (its main pass's).
  String _view = 'main';

  /// The view's rigid agents so far, each agent's duplicate shape by its
  /// sets, and the view's FrameInfo roles by duplicate level
  /// (look_duplicates.dart).
  final _duplicatesSeen = _DuplicatesSeen();
  final _duplicateShapes = Expando<_DuplicateShape>();
  final _duplicateInfos = List<Uint8List?>.filled(_maxDuplicateLevel + 1, null);

  /// The render texture whose view is being built, or null
  /// (look_render_textures.dart).
  _RenderTexture? _rtt;

  /// The render textures of the scene being built: those its shown draws
  /// sample, in the order they first do, then the rest of its agents'.
  final _rttWanted = <_RenderTexture>[];

  /// Every render texture by `agent|stem` (lower-case stem), and by look and
  /// material the one a set samples (null: none).
  final _renderTextures = <String, _RenderTexture>{};
  final _rttOf = Expando<HashMap<TtMaterial, _RenderTexture?>>();
  final _rttsOn = Expando<List<_RenderTexture>>();
  final _materialsBy = Expando<List<TtMaterial>>();

  /// A render texture view's target tag by its size.
  final _rttTags = <(int, int), String>{};

  /// The window's width over its height (the view's size before a render
  /// scale): a render camera's aspect when its own is 0.
  double _windowAspect = 16 / 9;

  /// Whether each plan draws all that it reads, also what the last frame's
  /// target still holds. A tool that draws one plan alone sets it.
  static bool wholePlans = false;

  /// The look's light on the shown scene (look_sunlit.dart), null for a
  /// scene that keeps its baked light and in the other views.
  _Sunlit? _sunlit;
  final _sunlitState = _SunlitState();
  final _over = _OverState();

  /// The look's sky for the shown scene (look_sky.dart), null for a scene that
  /// keeps its own and in the other views.
  SkyPaint? _sky;

  /// The constants of the shown dome, which the builder rewrites in place.
  Float32List? _domeParams;

  /// What the builder could not draw as the game asks, each message once.
  @override
  final Set<String> warnings = <String>{};

  /// Whether [a] and [b] hold the same bits (−0 is not 0 here: what is
  /// made from them is reused only when it would come out the same).
  static bool _sameBits(Float32List a, Float32List b) => sameFloat32Bits(a, b);

  /// Each manifest entry's meshes as its scene loads them (shown or not).
  final _loaded = Expando<Map<String, bool>>();

  /// This frame's role bytes (FramePlan.frameBlocks), from _framePlan on.
  Map<Uint8List, Uint8List> _frameBlocks = HashMap.identity();

  /// [name]'s role, its bytes [bytes] this frame.
  /// [block]'s bytes this frame: a frame role's from the frame's role map.
  Uint8List _blockBytes(Uint8List block) => _frameBlocks[block] ?? block;

  Uint8List _role(String name, Uint8List bytes) {
    final r = FrameRole(name);
    giveRole(_frameBlocks, r, bytes);
    return r.block;
  }

  /// The agents a camera's `Exclude Agents` [names] name among [source]'s
  /// (namesAgent: a name, or the Symbol's hex), resolved once per key value
  /// and agent count: a frame's views (the shown camera's and its render
  /// textures' cameras) each keep theirs.
  Set<String> _excluded(List<String> names, FrameSource source) {
    if (names.isEmpty) return const {};
    final agents = source.agents;
    final had = _excludedBy[names];
    if (had != null && had.$1 == agents.length) return had.$2;
    // alloc: once per camera's set (the agents it names, resolved once)
    final out = <String>{};
    for (final n in names) {
      for (final a in agents) {
        if (namesAgent(n, a.name)) out.add(a.name);
      }
    }
    _excludedBy[names] = (agents.length, out);
    return out;
  }

  final _excludedBy = Expando<(int, Set<String>)>();

  /// This scene's view frustum and shadow-casting lights (_scenePasses).
  Frustum _frustum = Frustum();
  List<TtLight> _castLights = const [];

  /// The frame's final anti-aliasing run so far (look_views.dart).
  bool _aaOpen = true, _aaStarted = false;

  /// The plan for [source]'s frame lit by [frame] (S1's look: its lights,
  /// agents and scene keys over the same runtime) with [views] drawn over
  /// it in order; null when nothing draws (no camera and no view).
  /// The shown 3D scene (null: the main scene) and the scenes drawn over
  /// it, set before each [build].
  String? shown;
  List<LookView> views = const [];

  /// Each scene's look (its lights, agents and scene keys), made from the
  /// frame source when the scene is first drawn and kept: a look re-reads
  /// an agent as its property sets move.
  final _looks = <String?, LookFrame>{};
  LookSource? _lookSource;

  // alloc-cold: a scene's first frame.
  LookFrame _newLook(String? scene) =>
      _looks[scene] = lookFrameOf(_lookSource!, scene);

  LookFrame _lookOf(String? scene) => _looks[scene] ?? _newLook(scene);

  @override
  FramePlan? build(FrameSource source) {
    _lookSource = switch (source) {
      final LookSource s => s,
      _ => throw StateError("S1's look needs a LookSource"),
    };
    return _framePlan(source, _lookOf(shown), views);
  }

  /// [source]'s scene lit by [frame] (S1's look: its lights, agents and
  /// scene keys over the same runtime) into [output]: its shadows, main
  /// pass and display chain; null without a camera, or for a [view] (a
  /// scene drawn over the frame, cleared transparent) that draws nothing.
  /// A [ui] scene takes the look's simple path: no glow and no depth of
  /// field. The scene's render textures this frame draw first
  /// (look_render_textures.dart).
  List<PassPlan>? _scenePasses(
    FrameSource source,
    LookFrame frame,
    Map<String, TargetSpec> targets, {
    required String output,
    String label = 'main',
    bool view = false,
    bool ui = false,
  }) {
    final cam = source.camera;
    if (cam == null) return null;
    // A render texture's view (_rtt) draws the scene this call's caller
    // has refreshed, lit and placed, and steps no anti-aliasing run.
    final rtt = _rtt;
    if (rtt == null) {
      frame.refresh();
      for (final t in _rttWanted) {
        t
          ..shown = false
          ..listed = false;
      }
      _rttWanted.clear();
    }
    final aaRun = rtt == null && _aaStep(frame.scene);
    _view = label;
    final agents = _agentsByName(source);
    // The lights take their agents' placement (LookBinding.update).
    for (final l in rtt == null ? frame.lights : const <TtLight>[]) {
      final a = agents[lowerName(l.name)];
      if (a == null) continue;
      final q = Quaternion(
        a.rotation[0],
        a.rotation[1],
        a.rotation[2],
        a.rotation[3],
      );
      l
        ..position = Vector3(a.position[0], a.position[1], a.position[2])
        ..rotation = q
        ..direction = exeRotate(q, Vector3(0, 0, 1));
    }
    // The lights are placed: an object whose lights, place and look hold
    // keeps last frame's solved lighting (LookFrame.solve's cache).
    if (rtt == null) frame.beginSolve();
    final shows = rtt == null && !view && !ui;
    _sunlit = shows ? _takeSunlit(frame) : null;
    _sky = shows ? _takeSky(source, cam, _sunlit) : null;
    if (shows) _beginOver(source.step);
    _sunlitState
      ..step = source.step
      ..camera = source.camera;
    final MirroredCamera camera;
    if (rtt != null) {
      camera = _rttCamera(rtt, frame, agents);
    } else {
      final camAgent = agents[lowerName(cam.agent)];
      camera = MirroredCamera(
        camAgent?.rotation ?? cam.rotation,
        camAgent?.position ?? cam.position,
        fovDegrees: cam.fovDegrees,
        near: cam.near,
        far: cam.far,
        width: width,
        height: height,
      );
    }
    double readNum(String key, double d) =>
        switch (frame.valueOf(cam.agent, key)) {
          final num n => n.toDouble(),
          _ => d,
        };
    // The shown camera's exposure and FX Color in a render texture's view
    // too: only the active camera pushes them into the scene
    // (formats/telltale/visual/materials.md "FX Color stays the scene's").
    final exposure = libm.dpow(2, readNum('Exposure', 0));
    final plane = colorPlane(
      frame.scene,
      camera: CameraFxColor.read(frame.valueOf, cam.agent),
    );
    // The camera's blocks as frame roles (their bytes this frame's): a draw
    // kept from frame to frame binds them as they are now.
    final frameInfo = _role('S1 FrameInfo $label', _frameInfo(camera));
    _skinnedInfo = null;
    final viewInfo = _role(
      'S1 ViewInfo $label',
      _vec4s([
        Vector4(camera.forward.x, camera.forward.y, camera.forward.z, 0),
      ]),
    );
    final draws = <DrawPlan>[];
    final translucent = <(double, DrawPlan)>[];
    final shadowAgents = <_ShadowAgent>[];
    final glowSets = <_GlowSet>[];
    // The view's frustum (flutter_scene frame) and the lights that cast,
    // for the agents out of view (_agentDraws).
    _frustum = Frustum.matrix(camera.transform);
    // alloc: once per view
    _viewStamp = (_viewCameras[label] ??= _ViewCamera()).stampOf(camera);
    _memos = _agentMemosOf(frame);
    _castLights = [
      ...shadowLights(frame.lights),
      ...mapShadowLights(frame.lights),
    ];
    _shadowScratch.castMasks.update(_castLights);
    final excluded = _excluded(
      frame.agent(rtt?.view ?? cam.agent).excludeAgents,
      source,
    );
    _duplicatesSeen.clear();
    _duplicateInfos.fillRange(0, _duplicateInfos.length, null);
    // Room for an agent's entity and its lit objects, at most 7.
    var drawn = 0;
    for (final a in source.agents) {
      if (a.visible && a.meshes.isNotEmpty) drawn++;
    }
    _beginRows(drawn * 8);
    // The view's agents placed, then lit, then drawn, each pass in the view's
    // order of the agents.
    final walks = _walks..begin();
    for (final a in source.agents) {
      if (!a.visible || a.meshes.isEmpty) continue;
      _placeAgent(walks.next(), a, excluded.contains(a.name), frame);
    }
    for (var i = 0; i < walks.length; i++) {
      _solveLights(walks[i], frame);
    }
    for (var i = 0; i < walks.length; i++) {
      _agentDraws(
        walks[i],
        frame,
        exposure,
        plane,
        frameInfo,
        viewInfo,
        camera,
        draws,
        translucent,
        shadowAgents,
        glowSets,
      );
    }
    _casterBoxes();
    // The 3D scene's texts among the blended draws (by their render layer).
    translucent.addAll(_textDraws(source, camera, frameInfo, exposure));
    final particles = _particleDraws(source, camera, frameInfo, exposure);
    if (view && draws.isEmpty && translucent.isEmpty && particles.isEmpty) {
      return null;
    }
    targets
      ..[_n('hdr')] ??= TargetSpec(width, height, 'R16G16B16A16_FLOAT')
      ..[_n('depth')] ??= TargetSpec(width, height, 'D32_FLOAT_S8X24_UINT');
    if (rtt == null) {
      targets[_n(output)] ??= TargetSpec(width, height, _outputFormat);
    }
    final shadows = _shadowPasses(shadowAgents, frame, camera, targets);
    final sun = _sunPasses(shadowAgents, frame, camera, targets);
    // The occlusion pass draws the opaque depth prepass into `depth`, which
    // the main pass draws over (look_prepass_main.dart).
    final prepass = shadows.any((p) => p.name == 'occlusion');
    final opaque = prepass && !SliceIndex.artRender
        ? _overPrepass(draws, shadowAgents)
        : null;
    if (opaque == null) {
      targets[_n('scene_depth')] ??= TargetSpec(
        width,
        height,
        'D32_FLOAT_S8X24_UINT',
      );
    }
    // The alpha list sorted as both seasons' render lists are
    // (msvc_sort.dart, as S2's mesh_order.dart sorts): equal keys end in the
    // order MSVC's std::sort leaves them (formats/telltale/visual/
    // materials.md "Alpha draw order within a mesh"). [INF GameApp.exe's STL
    // sorts as Minecraft2.exe's]
    msvcSort(translucent, _alphaLess);
    final over = _overPasses(translucent, particles, camera, opaque != null);
    final main = _pass(
      label,
      [
        // A view keeps what it leaves undrawn transparent: the frame shows
        // through (premultiplied, as the look's layers composite). The shown
        // scene of an art render does too, for the layers of menu art. A
        // render texture's starts from its Render Clear Color.
        Attachment(
          _n('hdr'),
          clear:
              rtt?.clear ??
              (view || SliceIndex.artRender
                  ? const [0, 0, 0, 0]
                  : const [0, 0, 0, 1]),
        ),
      ],
      opaque != null
          ? _on(const Attachment('depth'))
          : _on(
              const Attachment('scene_depth', clearDepth: 1, clearStencil: 0),
            ),
      [
        // An art render draws the depth-only sets first, which hide what
        // is behind them.
        if (SliceIndex.artRender)
          for (final d in draws)
            if (_depthOnly(d)) d,
        if (opaque != null)
          ...opaque
        else
          for (final d in draws)
            if (!SliceIndex.artRender || !_depthOnly(d)) d,
        // Back to front by the look's sort key (Render Layer, then the
        // agent's view depth, then the set), sorted above.
        if (over == null) ...[
          for (final (_, d) in translucent) d,
          ...particles,
        ],
      ],
    );
    // A render texture takes the main passes alone: no glow, depth of field,
    // PostColor or anti-aliasing (formats/telltale/visual/materials.md
    // "Passes"), its picture resolved into its own target.
    if (rtt != null) return [...shadows, main, _rttResolve(rtt)];
    final mod = view || ui || SliceIndex.artRender ? null : look;
    final passes = [
      ...shadows,
      ...sun,
      if (mod != null) ..._modLookBefore(mod, source),
      main,
      ...?over,
      ..._displayPasses(
        frame,
        glowSets,
        targets,
        camera,
        cam.agent,
        cam.far,
        source.prefs,
        mod: mod,
        source: source,
        output: output,
        ui: ui,
        aaRun: aaRun,
        prepass: prepass,
      ),
    ];
    if (opaque != null) _TtPrepassMain._maskBeforeMain(passes, main);
    // The scene's render textures before its own view, as the exe renders
    // them (materials.md "Render").
    final textures = _renderTexturePasses(source, frame, targets);
    return textures.isEmpty ? passes : [...textures, ...passes];
  }

  /// The main pass's program of a draw of [kind]: opaque, add or the
  /// blended kinds, as the look picks the `.fmat` (ttMeshMaterialAsset).
  /// The vertex stage and the pixel stage's ids.
  static (String, String) _programs(DrawBlend kind, bool skinned) {
    final p = LookPrograms.mesh(skinned, switch (kind) {
      DrawBlend.opaque => 0,
      DrawBlend.add => 1,
      _ => 2,
    });
    return (p.vertex, p.pixel);
  }

  /// The colour blend of a draw of [kind]: none when opaque; flutter_scene's
  /// premultiplied "over" (mcsm P26) for alpha blend and add (whose shader
  /// zeroes alpha); the material's own for the multiplies and subtract
  /// (look_scene's ttBlendEquation).
  static Blend _blend(DrawBlend kind) => switch (kind) {
    DrawBlend.opaque => const Blend(),
    DrawBlend.multiply => const Blend(
      enabled: true,
      color: ['dstColor', 'zero', 'add'],
      alpha: ['zero', 'one', 'add'],
    ),
    DrawBlend.invMultiply => const Blend(
      enabled: true,
      color: ['zero', 'invSrcColor', 'add'],
      alpha: ['zero', 'one', 'add'],
    ),
    DrawBlend.subtract => const Blend(
      enabled: true,
      color: ['one', 'one', 'revSubtract'],
      alpha: ['zero', 'one', 'add'],
    ),
    _ => const Blend(
      enabled: true,
      color: ['one', 'invSrcAlpha', 'add'],
      alpha: ['one', 'invSrcAlpha', 'add'],
    ),
  };

  /// A skinned draw's vertex stage (tt_skinned_body.glsl): its FrameInfo
  /// (an identity model matrix: the joints carry the placement) and its
  /// JointInfo block, a frame role per agent and palette, so the draw keeps
  /// while its joints move ([_TtJoints._skinnedJoints]).
  StageResources _skinnedResources(
    SceneAgent a,
    Vector3 scale,
    List<String> palette,
    List<Matrix4>? inverseBinds,
    MirroredCamera camera,
    Uint8List materialParams,
  ) {
    final joints = _skinnedJoints(a, scale, palette, inverseBinds);
    final info = Float32List(44)
      ..setAll(0, Matrix4.identity().storage)
      ..setAll(16, camera.transform.storage)
      ..[32] = camera.position.x
      ..[33] = camera.position.y
      ..[34] = camera.position.z
      ..[35] = 1;
    return StageResources(
      blocks: {
        'FrameInfo': info.buffer.asUint8List(),
        'MaterialParams': materialParams,
        'JointInfo': joints,
      },
    );
  }

  /// A number per palette list, for its joint role's name.
  final _paletteIds = HashMap<List<String>, int>.identity();

  static final _f32Scratch = Float32List(1);

  /// The world of the agent that [_TtAgentDraws._agentDraws] draws.
  final _agentWorld = Matrix4.zero();

  /// A set's sphere centre in the world of that agent.
  final _setCenter = Vector3.zero();

  @pragma('vm:prefer-inline')
  static double _f32(double x) {
    _f32Scratch[0] = x;
    return _f32Scratch[0];
  }

  /// Each agent's JointInfo state by palette (identity), with what made
  /// its current bytes. The agent asked for last is kept with its states.
  final _jointStates = HashMap<String, HashMap<List<String>, _JointState>>();
  String? _jointAgent;
  HashMap<List<String>, _JointState>? _jointByPalette;

  /// One palette list per node: the frame source keeps rows and joint
  /// indices per palette list, by identity (a list a call grew its tables
  /// by an entry per agent a frame).
  static final _nodePalettes = <String, List<String>>{};

  static final _lightEnvWorld = Matrix4.zero();

  /// An agent's world times its render scale, for its joints.
  final _jointWorld = Float32List(16);

  /// [a]'s LightEnv point (Telltale frame): its posed `Render LightEnv
  /// Node` joint through its world and render scale; a skeleton without it
  /// (or none) gives the root. The point is a scratch vector that the next
  /// call writes again.
  static Vector3 _lightEnvPoint(SceneAgent a, AgentLook look, Vector3 scale) {
    // The frame source keeps the agent's world for the whole frame, so the
    // scale goes into a copy.
    final w = _lightEnvWorld
      ..storage.setAll(0, a.world)
      ..scaleByVector3(scale);
    final t = a.jointTable;
    final idx = t?.poseJoints(
      // alloc: once per LightEnv node
      _nodePalettes[look.lightEnvNode] ??= [look.lightEnvNode],
    );
    // An agent without a skeleton, without a pose or without the joint
    // takes the root, the identity's origin.
    final i = idx == null || idx.isEmpty ? -1 : idx[0];
    final e = t?.joints, at = i < 0 ? 0 : t!.jointsAt + i * 16;
    final j = i < 0
        ? (_lightEnvJoint..setZero())
        : (_lightEnvJoint..setValues(e![at + 12], e[at + 13], e[at + 14]));
    return w.transformed3(j, _lightEnvAt);
  }

  static final _lightEnvJoint = Vector3.zero(), _lightEnvAt = Vector3.zero();

  /// S1Object: the model matrix's columns and the instance colour (white).
  /// [_objectBlock]'s floats written into [out] (20 floats).
  static void _objectBlockInto(Float32List out, Matrix4 m) {
    out.setRange(0, 16, m.storage);
    for (var i = 16; i < 20; i++) {
      out[i] = 1.0;
    }
  }

  static Uint8List _objectBlock(Matrix4 m) => _vec4s([
    for (var c = 0; c < 4; c++)
      Vector4(
        m.storage[c * 4],
        m.storage[c * 4 + 1],
        m.storage[c * 4 + 2],
        m.storage[c * 4 + 3],
      ),
    Vector4(1, 1, 1, 1),
  ]);

  /// The scene target into the back buffer as S1's look resolves it:
  /// flutter_scene's resolve in its display mode (mcsm P16: the scene holds
  /// display-space colour; un-premultiplied, × exposure 1, clamped, written
  /// without the sRGB encode).
  static final _quad = Float32List.fromList([
    -1, -1, 1, -1, -1, 1, //
    -1, 1, 1, -1, 1, 1, //
  ]).buffer.asUint8List();

  // The material's default_black and default_white hints: 1 × 1 texels.
  static final _black = ConstantTexture(
    'R8G8B8A8_UNORM',
    Uint8List.fromList([0, 0, 0, 0]),
  );
  static final _white = ConstantTexture(
    'R8G8B8A8_UNORM',
    Uint8List.fromList([255, 255, 255, 255]),
  );

  static TextureRef _file(String? path, {bool white = false}) {
    if (path == null) return white ? _white : _black;
    // One object per file: the plan codec and the runner key on identity.
    return _files[path] ??= () {
      final name = path.split('/').last;
      final dot = name.lastIndexOf('.');
      return FileTexture(dot < 0 ? name : name.substring(0, dot));
    }();
  }

  static final _files = <String, FileTexture>{};

  static Uint8List _frameInfo(MirroredCamera c) {
    final b = Float32List(28);
    b.setAll(0, c.transform.storage);
    b[16] = c.position.x;
    b[17] = c.position.y;
    b[18] = c.position.z;
    return b.buffer.asUint8List();
  }

  static Uint8List _vec4s(List<Vector4> vs) {
    final b = Float32List(vs.length * 4);
    for (final (i, v) in vs.indexed) {
      b.setAll(i * 4, v.storage);
    }
    return b.buffer.asUint8List();
  }

  /// Writes [s] through the world [w] into [out] and returns [out].
  static Vector3 _transformInto(Float32List w, Vector3 s, Vector3 out) =>
      out..setValues(
        w[0] * s.x + w[4] * s.y + w[8] * s.z + w[12],
        w[1] * s.x + w[5] * s.y + w[9] * s.z + w[13],
        w[2] * s.x + w[6] * s.y + w[10] * s.z + w[14],
      );
}

/// The alpha list's order: the lower sort key first.
bool _alphaLess((double, DrawPlan) a, (double, DrawPlan) b) => a.$1 < b.$1;
