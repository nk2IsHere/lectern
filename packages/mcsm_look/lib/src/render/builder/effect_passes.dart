import 'dart:collection';
import 'dart:typed_data';

import 'package:mcsm_math/ucrt.dart' as ucrt;
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:prismarine_kept/prismarine_kept.dart';

import '../../frame/look_frame.dart' show LookSource;
import '../buffers/camera_buffer.dart';
import '../buffers/hbao_buffers.dart';
import '../buffers/light_env_buffers.dart';
import '../buffers/scene_buffers.dart';
import '../constant_block.dart';
import '../frame_source.dart';
import '../lighting/light_env.dart';
import '../lighting/light_env_model.dart';
import '../shader_index.dart';
import '../sky_paint.dart';
import '../surface_look.dart';
import 'agent_memo.dart';
import 'agent_reads.dart' show meshVisibleKey;
import 'block_lights.dart';
import 'cascade_passes.dart';
import 'effect_look.dart';
import 'enlighten_dusters.dart';
import 'frame_builder.dart';
import 'frame_context.dart';
import 'frame_targets.dart';
import 'look_mirror.dart';
import 'mesh_draws.dart';
import 'mesh_passes.dart';
import 'mesh_skinning.dart';
import 'particle_state.dart';
import 'post_passes.dart';
import 'post_rules.dart';
import 'shadow_passes.dart';
import 'slice_assets.dart';
import 'view_occlusion.dart' show ViewOcclusion;

export 'agent_memo.dart';

part 'effect_passes_census.dart';
part 'effect_passes_forget.dart';
part 'effect_passes_lights.dart';
part 'effect_passes_memory.dart';
part 'effect_passes_warm.dart';

/// Whether two lists hold the same doubles, signs of zero included (a
/// float buffer keeps them).
bool _same(List<double> a, List<double> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i] || a[i].isNegative != b[i].isNegative) return false;
  }
  return true;
}

/// [make]'s value for agent [a] under [slot], computed again only when
/// the agent's keys may have changed (SceneAgent.keysVersion) or the
/// source can't tell; [make] must read nothing but [a]'s keys and data
/// that never change.
T agentMemo<T>(BuildFrame f, SceneAgent a, String slot, T Function() make) =>
    // alloc: a slot's first memo
    agentMemoIn(f.memory.agentMemo[slot] ??= AgentMemo(), a, make);

/// One frame being built: the source, the plan context, the camera view
/// and blocks every group binds, the render settings and the light
/// environment.
class BuildFrame {
  BuildFrame(
    this.builder,
    this.source,
    this.context,
    this.view,
    this.camera, {
    FrameMemory? memory,
    CameraState? cameraState,
    this.cameraVersion = -1,
    this.overView = false,
  }) : _memory = memory,
       _cameraState = cameraState;

  /// [camera]'s version among its source's frames when it comes from a
  /// ring of blocks (moved with each change; keeps compare it, as a ring's
  /// block comes back), else -1 (the block's identity tells).
  final int cameraVersion;
  final EffectPasses builder;
  final FrameSource source;
  final FrameContext context;
  final CameraBufferView view;

  /// Whether the mod Original Game Fixes applies.
  late final fixes = switch (source) {
    final LookSource s => s.lookSlice.fixes,
    _ => false,
  };

  /// BufferCamera at the render size, as the 3D passes bind it.
  final Uint8List camera;

  /// The size of the target this frame's view draws into when a draw names
  /// no viewport: the context's for the 3D view (its work size), the
  /// view's own for a UI view over the scaled-up picture (ui_passes.dart
  /// viewFrame).
  int get targetWidth => overView ? builder.width : context.width;
  int get targetHeight => overView ? builder.height : context.height;

  /// The look's surfaces, or null for the shipped light, which the UI views
  /// and scenes keep.
  SurfaceLook? get surfaces => overView ? null : builder.surfaces;

  /// Whether this is a UI view's frame, drawn at the view's size whatever
  /// the 3D view's work size.
  final bool overView;

  /// BufferCamera for other target sizes this frame, by width << 16 |
  /// height (PostDraws.camera; the atlas mips, glow and depth of field ask
  /// the same sizes many times a frame).
  late final camerasBySize = <int, Uint8List>{};

  Uint8List? _cameraRole, _sceneRole;

  /// What the mesh passes keep for this frame and ask for per draw (their
  /// caches, skinned meshes, engine textures, HBAO switch), in fields of
  /// the frame: an Expando lookup per draw was a weak table's hash.
  Object? meshCaches, skinnedMeshes, engineTextures;
  bool? hbaoOn;

  /// [camera] by role (FrameRole), as the mesh passes' kept draws bind it
  /// (meshDrawPlan's `keep`).
  Uint8List cameraRole() =>
      _cameraRole ??= context.role(viewRole('BufferCamera'), camera);

  /// [scene] by role, as the kept draws bind it.
  Uint8List sceneRole() =>
      _sceneRole ??= context.role(viewRole('BufferScene'), scene);

  /// This view's number among the sources built, in the order first built
  /// (0: the first, the 3D view's).
  late final int viewNumber = _viewNumbers[source] ??= _nextView++;

  /// The frame role [name] of this view: the views of a frame (the 3D view
  /// and the UI views) each bind their own camera, scene and lights by
  /// role, so each has roles of its own.
  FrameRole viewRole(String name) {
    final n = viewNumber;
    return n == 0
        ? FrameRole(name)
        : (_viewRoles[n] ??= {})[name] ??= FrameRole('$name @$n');
  }

  /// Whether the mesh draws take every agent with meshes, hidden ones and
  /// hidden meshes too (EffectPasses.sceneDraws); never for a drawn frame.
  bool everyAgent = false;

  ShaderIndex get index => builder.index;

  /// The builder's prefs at the view's size (RenderPrefs.atHeight:
  /// settings left to the size take its defaults; the view's, not the size
  /// a render scale works it out at, or a lower scale would bring the
  /// costlier settings back).
  late final RenderPrefs prefs = builder
      .prefsFor(source)
      .atHeight(builder.height);

  /// The builder's memory, or a frame's own (a background scene's
  /// warm-up, which must leave the drawn frames' memos alone).
  FrameMemory get memory => _memory ?? builder.memory;
  final FrameMemory? _memory;

  /// Which post passes run this frame (post_rules.dart), decided before
  /// the main pass since the glow mask's target depends on it.
  late final PostChoice postChoice = postChoiceFor(this);

  /// Where the main pass writes its glow mask: the G-buffer's target when
  /// nothing reads the G-buffer after the main pass, else a target of its
  /// own, since motion blur reads the G-buffer's motion vectors and a
  /// mod's look may read the G-buffer. The exe's
  /// render-target pool picks a free target of the same kind [ORACLE2 A2
  /// capture: the G-buffer's; the frame at cs_Enter_1 1.0 s, with motion
  /// blur: another 1280×720 RGBA8 target].
  String get glowMask {
    if (!postChoice.motionBlur && builder.look == null) {
      return TargetNames.gbuffer;
    }
    final w = context.width, h = context.height;
    var spec = _glowSpec;
    if (spec == null || spec.width != w || spec.height != h) {
      // alloc: once per work size
      spec = _glowSpec = TargetSpec(w, h, 'R8G8B8A8_UNORM');
    }
    return context.target('glowMask', spec);
  }

  static TargetSpec? _glowSpec;

  /// The source's camera, placed once: the world holds still while a frame
  /// is built, and the opaque sort asks for it per draw.
  late final CameraState cameraState = _cameraState ?? source.camera!;

  /// A UI-only frame's stand-in for the source's camera (EffectPasses
  /// .build): its first drawn UI view's.
  final CameraState? _cameraState;

  /// What the shadow and light-grid groups hand the main pass: the key
  /// light's cascades, each local light's shadow placement by name, and the
  /// texel buffers CS_LightDepthParameters and the cascade fit write
  /// (formats/s2/lighting.md "BufferLightEnv", "BufferLightEnvData"). The
  /// defaults are the treasure room's unfitted key light and no buffers.
  KeyShadow keyShadow = KeyShadow.unfitted();
  Map<String, LightShadow> lightShadows = {};
  TextureRef? lightDepthParameters, shadowCascades, glassShadow;

  /// The cinematic rigs' shadow: the moment map the cin-lit draws read
  /// (Sampler_sEVSMShadow1) and its world-to-shadow rows per rig agent.
  TextureRef? cinShadow;
  Map<String, List<double>> cinWorldToShadow = {};

  /// Each rig member agent's rig shadow texture (a frame can have several
  /// rigs, each with its own).
  Map<String, TextureRef> cinShadows = {};

  /// The glowing blocks of a look that light the frame, set before the first
  /// use of [lights].
  BlockLights? blockLights;

  /// The strength of the look's reflections (look_mirror.dart), set before
  /// the first use of [scene].
  double mirror = 0;

  /// BufferScene for the frame (the G-buffer, shadow, main and final
  /// resolve passes bind it; formats/s2/frame.md "BufferScene").
  late final Uint8List scene = _sceneBlock();

  // Filled in scratch, into the view's ring (its scene time moves each
  // frame; perf: a block, its gather and lists per view a frame).
  Uint8List _sceneBlock() {
    final b = ConstantBlock.scratch(index.members[1]!);
    buildBufferSceneInto(
      b,
      source.sceneKeys,
      cameraState.keys,
      memory.sceneTime,
      prefs,
    );
    if (surfaces != null) {
      builder.surfaceLight?.write(b.scalars);
      b.scalars[SurfaceLight.mirrorAt] = mirror;
    }
    final frame = context.slots?.frame;
    if (frame != null) {
      final ring = memory.sceneRings[source] ??= BlockRing();
      if (ring.give(b.bytes, frame, overwrite: false) case final bytes?) {
        return bytes;
      }
    }
    return Uint8List.fromList(b.bytes);
  }

  /// The scene's lights that [lights] was made from, in view or not.
  List<EnvLight> sceneLights = const [];

  /// The frame's light environment (formats/s2/lighting.md "The frame's
  /// light list"): EnvLights, Environments and EnvLightGroups of the
  /// scene's agents in scene order, against the view's frustum.
  late final LightFrame lights = () {
    // Gathered in scratch (a frame's lights are made once, the kept frame's
    // lists copied on a miss; perf: three lists per view a frame).
    final lights = _lightScratch..clear();
    final envs = _envScratch..clear();
    final groups = _groupScratch..clear();
    final agents = source.agents;
    // The agents of light kinds in the agents' order, kept by the source.
    final kinds = lightKindsOf(this, agents);
    final listed = kinds.listed, kindAt = kinds.kinds;
    for (var j = 0; j < listed.length; j++) {
      final at = listed[j], a = agents[at], kind = kindAt[at];
      if (kind & lightKind != 0) lights.add(_light(memory.lights, a));
      // Through helpers: closures here captured the loop's agent, which
      // made a context for every agent a frame (perf).
      if (kind & envKind != 0) envs.add(_environment(this, a));
      if (kind & groupKind != 0) groups.add(_lightGroup(this, a));
    }
    if (blockLights case final blocks?) {
      blocks.takeScene(lights);
      lights.addAll(blocks.shown);
    }
    // Last frame's for this view while its lights, environments, groups
    // and view-projection are the same (perf: a UI view's camera holds
    // still, and its frame was made again each frame).
    // A few per source: its views (the 3D view, a cinematic rig's shadow
    // cameras) share it, each with its own camera.
    final vp = Float32List.sublistView(camera, 0, 64);
    final keptAll = _keptLightFrames[source] ??= [];
    final look = builder.surfaceLight;
    final height = look?.sunHeight ?? 0.0, turn = look?.sunTurn ?? 0.0;
    // The view enters the frame only through which lights it sees: a kept
    // frame whose lights each fall in or out of view as before is the
    // same frame (perf: the frame made again each frame the camera moved).
    List<double>? planes;
    for (var i = 0; i < keptAll.length; i++) {
      final kept = keptAll[i];
      if (kept.height != height || kept.turn != turn) continue;
      if (!kept.sameLists(lights, envs, groups)) continue;
      // A point or spot light moved in place since: the frame holds while
      // every light falls in or out of view as before; another kind moved
      // (a key light's direction, a lobe's) makes it again.
      final moved = kept.moved();
      if (moved == _movedOther) continue;
      sceneLights = kept.lights;
      if (moved == _movedNone && sameFloat32Bits(kept.vp, vp)) {
        return kept.frame;
      }
      planes ??= frustumPlanes(vp);
      if (kept.sameInView(planes)) {
        kept.takeVersions();
        return kept.frame;
      }
    }
    planes ??= frustumPlanes(vp);
    final keptLights = sceneLights = List.of(lights, growable: false);
    final keptEnvs = List.of(envs, growable: false);
    final keptGroups = List.of(groups, growable: false);
    final frame = buildLightFrame(
      lights: keptLights,
      environments: keptEnvs,
      lightGroups: keptGroups,
      viewPlanes: [planes],
      sunHeight: height,
      sunTurn: turn,
    );
    final made = _KeptLightFrame(
      keptLights,
      keptEnvs,
      keptGroups,
      Float32List.fromList(vp),
      frame,
      _inView(keptLights, planes),
      height,
      turn,
    );
    if (keptAll.length < 6) {
      keptAll.add(made);
    } else {
      keptAll[_lightFrameNext++ % 6] = made;
    }
    return frame;
  }();
}

/// A view's light frame and what it was made from ([BuildFrame.lights]).
final class _KeptLightFrame {
  _KeptLightFrame(
    this.lights,
    this.envs,
    this.groups,
    this.vp,
    this.frame,
    this.inView,
    this.height,
    this.turn,
  ) : versions = Int32List.fromList([for (final l in lights) l.version]);
  final List<EnvLight> lights;
  final List<Environment> envs;
  final List<LightGroup> groups;
  final Float32List vp;
  final LightFrame frame;

  /// The place of the look's sun ([SurfaceLight.sunHeight]).
  final double height, turn;

  /// Each light's version as the frame was made or last held.
  final Int32List versions;

  /// Whether a light moved since ([EnvLight.version]): none, only point or
  /// spot lights, or another kind.
  int moved() {
    var out = _movedNone;
    for (var i = 0; i < lights.length; i++) {
      final l = lights[i];
      if (l.version == versions[i]) continue;
      if (l.type > LightType.spot) return _movedOther;
      out = _movedPoints;
    }
    return out;
  }

  void takeVersions() {
    for (var i = 0; i < lights.length; i++) {
      versions[i] = lights[i].version;
    }
  }

  /// Per light, whether the view saw it ([_inView]).
  final Uint8List inView;

  bool sameLists(List<EnvLight> l, List<Environment> e, List<LightGroup> g) =>
      _sameObjects(lights, l) &&
      _sameObjects(envs, e) &&
      _sameObjects(groups, g);

  /// Whether every light falls in or out of view [planes] as it did.
  bool sameInView(List<double> planes) {
    for (var i = 0; i < lights.length; i++) {
      if ((_sees(lights[i], planes) ? 1 : 0) != inView[i]) return false;
    }
    return true;
  }

  static bool _sameObjects(List<Object> a, List<Object> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!identical(a[i], b[i])) return false;
    }
    return true;
  }
}

final _keptLightFrames = Expando<List<_KeptLightFrame>>('kept light frames');

final _lightScratch = KeptList<EnvLight>();
final _envScratch = KeptList<Environment>();
final _groupScratch = KeptList<LightGroup>();

/// Whether the view of [planes] sees [l] as buildLightFrame tests it: a
/// point or spot light's sphere in the frustum (other lights never).
bool _sees(EnvLight l, List<double> planes) =>
    l.type <= LightType.spot && sphereInFrustum(planes, l.position, l.radius);

Uint8List _inView(List<EnvLight> lights, List<double> planes) {
  final out = Uint8List(lights.length);
  for (var i = 0; i < lights.length; i++) {
    out[i] = _sees(lights[i], planes) ? 1 : 0;
  }
  return out;
}

var _lightFrameNext = 0;

const _movedNone = 0, _movedPoints = 1, _movedOther = 2;

/// The memo's slot of the fogs in the colours of the look's sky. Another sky
/// empties it (effect_look.dart takeSurfaces).
const skyFogSlot = 'env sky';

Environment _environment(BuildFrame f, SceneAgent a) {
  final sky = f.surfaces == null ? null : f.builder.sky;
  return sky == null
      ? agentMemo(f, a, 'env', () => Environment.fromKeys(a.keys))
      : agentMemo(
          f,
          a,
          skyFogSlot,
          () => Environment.fromKeys(a.keys, tint: sky.tintFog),
        );
}

LightGroup _lightGroup(BuildFrame f, SceneAgent a) =>
    agentMemo(f, a, 'light group', () => LightGroup.fromKeys(a.keys));

final _viewNumbers = Expando<int>('frame source numbers');
var _nextView = 0;
final _viewRoles = <int, Map<String, FrameRole>>{};

/// Agent [a]'s EnvLight, made again only when its keys, world frame or
/// visibility changed.
// A function of its own: a local closure over the agent made a context
// per light a frame, hits included (perf).
EnvLight _makeLight(SceneAgent a) => EnvLight.fromKeys(
  a.name,
  a.keys,
  position: a.position,
  rotation: a.rotation,
  visible: a.visible,
);

EnvLight _light(Map<String, _LightMemo> memos, SceneAgent a) {
  final v = a.keysVersion;
  if (v == null) return _makeLight(a);
  final had = memos[a.name];
  if (had != null &&
      had.$1 == v &&
      identical(had.$2, a.keysSet) &&
      had.$5 == a.visible &&
      _same(had.$3, a.position) &&
      _same(had.$4, a.rotation)) {
    return had.$6;
  }
  // Moved only (its keys and visibility hold): the light moved in place,
  // its version with it (perf: a light, its lists and the light frame per
  // moving light a frame).
  if (had != null &&
      had.$1 == v &&
      identical(had.$2, a.keysSet) &&
      had.$5 == a.visible &&
      had.$3.length == a.position.length &&
      had.$4.length == a.rotation.length) {
    had.$6.moveTo(a.keys, a.position, a.rotation);
    had.$3.setAll(0, a.position);
    had.$4.setAll(0, a.rotation);
    return had.$6;
  }
  final light = _makeLight(a);
  memos[a.name] = (
    v,
    a.keysSet,
    List.of(a.position),
    List.of(a.rotation),
    a.visible,
    light,
  );
  return light;
}

/// Builds S2's frame plan from a frame source each frame, pass group by
/// pass group in Minecraft2.exe's order (formats/s2/frame.md "The frame's
/// passes"): skinning, local-light shadows, the G-buffer, linear depth and
/// depth range, HBAO, the key light's cascades, the light grid, the main
/// pass, glow, depth of field, PostColor, SMAA and FinalResolve.
class EffectPasses extends PassSet {
  EffectPasses(
    this.index, {
    RenderPrefs prefs = const RenderPrefs(),
    super.width,
    super.height,
    this.backWidth = 1280,
    this.backHeight = 800,
  }) {
    this.prefs = prefs;
  }
  final ShaderIndex index;

  // alloc-cold: a change of the player's options.
  @override
  set prefs(RenderPrefs prefs) {
    final had = smoothFar;
    super.prefs = prefs;
    // The kept draws hold their samplers.
    if (smoothFar != had) forgetMeshDraws(memory);
  }

  /// The settings a frame of [source] draws with ([RenderPrefs.overGame]),
  /// remade only when the game's prefs or the run's choices change.
  RenderPrefs prefsFor(FrameSource source) {
    final game = source.prefs;
    if (game == null) return prefs;
    if (identical(game, _prefsGame) &&
        game.version == _prefsVersion &&
        identical(prefs, _prefsRun)) {
      return _prefsMade!;
    }
    return _remakePrefs(game);
  }

  // alloc-cold: only when the game's prefs or the run's choices change
  RenderPrefs _remakePrefs(GamePrefs game) {
    _prefsGame = game;
    _prefsVersion = game.version;
    _prefsRun = prefs;
    return _prefsMade = prefs.overGame(game);
  }

  GamePrefs? _prefsGame;
  int _prefsVersion = 0;
  RenderPrefs? _prefsRun;
  RenderPrefs? _prefsMade;

  /// Rows (the own-renderer design, R0c): the G-buffer's unskinned opaque
  /// batches go as kept rows (RenderPassPlan.rows), neither culled nor
  /// ordered here, for a runner that draws them in pulled form.
  bool rows = false;

  /// The size the 3D view of a frame with [prefs] is worked out at: the
  /// view's at the prefs' render scale, which our upscale program then
  /// scales up to the view (post_passes.dart).
  (int, int) workSize(RenderPrefs prefs) {
    if (prefs.renderScale >= RenderPrefs.renderScaleFull) {
      return _viewSize(width, height);
    }
    return _workSize(prefs.scaled(width), prefs.scaled(height));
  }

  // Kept while they hold (perf: a record a frame).
  (int, int) _viewSize(int w, int h) {
    final v = _view;
    // alloc: once per view size
    return v != null && v.$1 == w && v.$2 == h ? v : _view = (w, h);
  }

  (int, int) _workSize(int w, int h) {
    final v = _work;
    // alloc: once per work size
    return v != null && v.$1 == w && v.$2 == h ? v : _work = (w, h);
  }

  (int, int)? _view, _work;

  /// The back buffer's size: the window's in the exe, which FinalResolve
  /// letterboxes the 3D view into ([fitBackBuffer]).
  int backWidth, backHeight;

  /// Sizes the back buffer to a window of [aspect] (width over height): the
  /// 3D view's size grown along the window's longer side, so the picture
  /// keeps its shape in any window.
  void fitBackBuffer(double aspect) {
    if (backBufferFor(width, height, aspect) case (final w, final h)) {
      backWidth = w;
      backHeight = h;
    }
  }

  /// Sizes the frame to a window of [w] x [h] pixels, as the exe sizes its
  /// own from its window: the back buffer the window's, the 3D view the
  /// widest 16:9 inside it ([viewFor]), so the picture is drawn at the
  /// screen's own resolution rather than scaled up from 1280 × 720.
  void fitWindow(int w, int h) {
    if (viewFor(w, h) case (final vw, final vh)) {
      width = vw;
      height = vh;
      backWidth = w;
      backHeight = h;
    }
  }

  final memory = FrameMemory();

  /// The surfaces of the look and the light of the shown scene, or null for
  /// the shipped light (effect_look.dart takeSurfaces).
  SurfaceLook? surfaces;
  SurfaceLight? surfaceLight;

  /// The look's sky in the shown scene, or null for the shipped one.
  SkyPaint? sky;

  /// The slice's meshes, materials and texture states the mesh passes read.
  late final SliceAssets assets = SliceAssets(
    index.dir.substring(0, index.dir.length - '/shaders'.length),
  );

  /// The last built frame's warnings (FrameContext.warnings).
  @override
  List<String> warnings = const [];

  /// The draws agents seen for the first time in the last built frame
  /// could make (framePotentialDraws), for the runner to prepare before it
  /// records the frame; empty when no new agent shows.
  List<DrawPlan> potentialDraws = const [];
  final _seen = <String>{};

  /// The drawn view's draw lists whose agents were all seen at the last check
  /// of [_potential]. [_seenDrops] counts the forgets of agents
  /// ([forgetAgents]) and [_seenDropsChecked] holds the count at that check.
  // alloc: once per builder
  final _seenLists = List<List<MeshDraw>?>.filled(2, null);
  int _seenDrops = 0, _seenDropsChecked = -1;

  /// The last built frame's CPU time per pass group (ms), for profiles, and
  /// under `loads` the part of it spent reading the slice.
  final timings = <String, double>{};

  /// Receives the name of each pass group as the group ends, such as
  /// `main`, for a tool that splits a build's work by group.
  void Function(String group)? onGroup;

  final _groupClock = Stopwatch();

  void _groupDone(String group) {
    timings[group] = _groupClock.elapsedMicroseconds / 1000;
    _groupClock.reset();
    onGroup?.call(group);
  }

  /// The plan for the source's current frame, or null when no camera shows.
  @override
  FramePlan? build(FrameSource source) {
    // The scene's clock runs while the scene is active, shown or not, in
    // float32 (formats/s2/frame.md "Frame constant buffers").
    final t = ucrt.r32(memory.sceneTime + ucrt.r32(source.step));
    memory.sceneTime = t >= 21600 ? ucrt.r32(t - 21600) : t;
    advanceParticles(source);
    takeSurfaces(this, source);
    final made = _frame(source, slots: memory.slots);
    if (made == null) return _uiOnly(source);
    final (f, viewMatrix) = made;
    final context = f.context;
    final loadsBefore = assets.loadMs;
    _groupClock
      ..reset()
      ..start();
    f.mirror = takeMirror(f, sceneFileOf(source));
    // The frame's mesh draws, collected once and shared by the groups.
    meshDraws(f);
    meshDraws(f, shadow: true);
    f.blockLights = takeBlockLights(f);
    _groupDone('collect');
    addSkinning(f);
    _groupDone('skinning');
    addLocalShadows(f);
    _groupDone('localShadows');
    addEnlightenDusters(f);
    _groupDone('dusters');
    addGBuffer(f);
    _groupDone('gbuffer');
    addDepthPasses(f);
    _groupDone('depth');
    addHbao(f);
    _groupDone('hbao');
    addCascades(f);
    _groupDone('cascades');
    addLightGrid(f);
    _groupDone('lightGrid');
    if (look case final l?) lookBefore(f, l);
    addMirrorRays(f);
    addMainPass(f);
    _groupDone('main');
    addPost(f);
    _groupDone('post');
    finishSkinning(f);
    _groupDone('skinningFinish');
    potentialDraws = _potential(f);
    _groupDone('potential');
    // The groups' share spent reading the slice (first uses).
    timings['loads'] = assets.loadMs - loadsBefore;
    warnings = context.warnings;
    memory
      ..prevView = viewMatrix
      ..frame += 1;
    return context.plan;
  }

  /// The particles' frame of [source]'s step: every emitter's update, then
  /// every bucket's simulation, as the exe's render step runs them whether
  /// or not a frame draws (a tool that builds plans only at chosen times
  /// calls it on the frames between). [formats/s2/particles.md]
  void advanceParticles(FrameSource source) =>
      (memory.particles ??= FrameParticles(assets.dir)).step(source);

  /// The frame when no 3D camera shows (every 3D scene hidden, as the
  /// pause menu's Menu_Open hides them, or none with a camera): the drawn
  /// UI scenes over a cleared frame, FinalResolve, the screen overlays and
  /// the cursor (addUiOnlyPost); null when no UI view has a camera
  /// either. [ORACLE2 ep201 BeaconTown free walk, Esc: the pause menu over
  /// its own background, letterboxed as the 3D frame]
  FramePlan? _uiOnly(FrameSource source) {
    if (source is! UiViews) return null;
    final cam = [
      for (final v in (source as UiViews).uiViews) ?v.camera,
    ].firstOrNull;
    if (cam == null) return null;
    final view = CameraBufferView(
      rotation: cam.rotation,
      position: cam.position,
      fovY: cam.fovDegrees * 3.141592653589793 / 240,
      near: cam.near,
      far: cam.far,
      aspect: width / height,
      width: width,
      height: height,
    );
    final (block, _) = buildBufferCamera(index.members[0]!, view);
    final context = FrameContext(
      index,
      width: width,
      height: height,
      screens: memory.screens,
      slots: memory.slots,
    );
    _declare(context);
    final f = BuildFrame(
      this,
      source,
      context,
      view,
      block.bytes,
      cameraState: cam,
    );
    final sw = Stopwatch()..start();
    addUiOnlyPost(f);
    timings
      ..clear()
      ..['post'] = sw.elapsedMicroseconds / 1000;
    potentialDraws = const [];
    warnings = context.warnings;
    return context.plan;
  }

  /// The shared targets of a frame on [context]: the light grid sized for
  /// the view, which the UI views cluster into at the view's size while
  /// the 3D view fills the tiles of its work size.
  void _declare(FrameContext context) => TargetNames.declare(
    context,
    backWidth: backWidth,
    backHeight: backHeight,
    viewWidth: width,
    viewHeight: height,
    extendedRange: prefs.extendedRange,
  );

  /// A frame of [source]'s current camera on a context of its own, with
  /// the view matrix the next frame keeps; null when no camera shows.
  /// [slots]: the drawn view's (a frame built for its plan); a warm-up's
  /// frame builds on collections of its own.
  (BuildFrame, List<double>)? _frame(
    FrameSource source, {
    FrameMemory? own,
    FrameSlots? slots,
  }) {
    final cam = source.camera;
    if (cam == null) return null;
    final prefs = prefsFor(source);
    final (workWidth, workHeight) = workSize(prefs);
    final view = CameraBufferView(
      rotation: cam.rotation,
      position: cam.position,
      // The game's field of view is in units of 3/4 degree (π/240 radians;
      // formats/s2/frame.md "BufferCamera").
      fovY: cam.fovDegrees * 3.141592653589793 / 240,
      near: cam.near,
      far: cam.far,
      // The view's shape, whatever the work size rounds to: the picture
      // scaled up is the view's.
      aspect: width / height,
      width: workWidth,
      height: workHeight,
      prevView: memory.prevView,
      // The camera's Exposure in stops: chores key white flashes (Ep204).
      exposure: switch (cam.keys('Exposure')) {
        final num e => e.toDouble(),
        _ => 0.0,
      },
      // The preset's AO resolution, so a preset changed while running
      // moves the main pass's AO lookup with its result's size.
      hbaoScale: surfaces == null
          ? HbaoSettings.scaleOf(prefs.atHeight(height))
          : 1 / ViewOcclusion.scaleOf(height),
    );
    final context = FrameContext(
      index,
      width: workWidth,
      height: workHeight,
      screens: (own ?? memory).screens,
      slots: slots,
    );
    _declare(context);
    final frame = context.slots?.frame;
    if (own != null || frame == null) {
      final (block, viewMatrix) = buildBufferCamera(index.members[0]!, view);
      return (
        BuildFrame(this, source, context, view, block.bytes, memory: own),
        viewMatrix,
      );
    }
    // In scratch, into the source's ring; the view matrix into the kept
    // list not holding last frame's.
    final scratch = ConstantBlock.scratch(index.members[0]!);
    bufferCameraInto(scratch, view);
    final m = memory;
    final viewMatrix = m.viewMatrices[m.viewTurn = 1 - m.viewTurn];
    lastCameraViewInto(viewMatrix);
    final ring = m.cameraRings[source] ??= BlockRing();
    final bytes =
        ring.give(scratch.bytes, frame, overwrite: false) ??
        Uint8List.fromList(scratch.bytes);
    var version = m.cameraVersions[source] ?? 0;
    if (!identical(m.cameraGiven[source], bytes)) {
      m.cameraGiven[source] = bytes;
      m.cameraVersions[source] = ++version;
    }
    return (
      BuildFrame(this, source, context, view, bytes, cameraVersion: version),
      viewMatrix,
    );
  }

  /// The draws every agent of [source]'s scene could make, shown or hidden
  /// (framePotentialDraws over a frame that collects hidden agents and meshes
  /// too), for the runner to make ready when the scene comes on screen:
  /// the exe reads a scene's meshes, textures and shaders in its blocking
  /// scene open, and no frame of the scene's play waits on them after it
  /// (formats/s2/exe.md "The recap at the wall clock").
  /// Its agents count as seen, so no later frame lists them again. Empty
  /// when no camera shows.
  List<DrawPlan> sceneDraws(FrameSource source) =>
      warmScene(source)?.next() ?? const [];

  /// [sceneDraws] a few agents at a time ([SceneWarm.next]), from a frame
  /// of [source]'s camera now: a scene added in the background is made
  /// ready over the frames before it shows, as the exe loads it then
  /// (formats/s2/exe.md "Background loads"). [own]: the warm-up keeps its
  /// memos apart from the drawn frames' (a hidden scene's agents share
  /// names with the shown scene's). Null when no camera shows.
  /// [skip]: agents listed already (by name), left out. [seen] false: a
  /// listing ahead of the scene's open (its agents as the slice gives them),
  /// whose agents still count as new to the scene's frames and own warm-up.
  /// [post]: the listing ends with the FX_PostColor draws its cameras could
  /// make (postColorDraws). [memos]: an [own] memory keeps its key memos in
  /// the frames' (an opened scene's agents, whose first frame reads them).
  SceneWarm? warmScene(
    FrameSource source, {
    bool own = false,
    Set<String> skip = const {},
    bool seen = true,
    bool post = false,
    bool memos = false,
  }) {
    final made = _frame(
      source,
      own: own ? FrameMemory(agentMemo: memos ? memory.agentMemo : null) : null,
    );
    if (made == null) return null;
    final f = made.$1..everyAgent = true;
    return SceneWarm._(
      this,
      f,
      [
        for (final a in source.agents)
          if (a.meshes.isNotEmpty && !skip.contains(a.name)) a.frozen,
      ],
      listedSurfaces(this, source),
      seen: seen,
      cameras: post ? _cameraKeys(source) : null,
    );
  }

  // alloc-cold: once per scene listing.
  /// The keys of [source]'s cameras (agents with a field of view):
  /// FX_PostColor's features follow the shown camera's.
  static List<KeyValue> _cameraKeys(FrameSource source) => [
    for (final a in source.agents)
      if (a.meshes.isEmpty && a.keys('Field of View') != null) a.keys,
  ];

  // alloc-cold: once per scene switch.
  /// Counts [source]'s agents as seen: no later frame lists the draws they
  /// could make ([potentialDraws]), as after a scene's listing.
  void markSeen(FrameSource source) {
    for (final a in source.agents) {
      if (a.meshes.isNotEmpty) _seen.add(a.name);
    }
  }

  /// [framePotentialDraws] of the agents [f] draws that no frame drew before,
  /// on a frame of its own, so [f]'s plan is untouched.
  List<DrawPlan> _potential(BuildFrame f) {
    // Kept draw lists whose agents were all seen hold no new agent while
    // no agent was let go.
    final lists = f.context.slots == null ? null : _seenLists;
    final shown = meshDraws(f), shadows = meshDraws(f, shadow: true);
    if (lists != null &&
        identical(lists[0], shown) &&
        identical(lists[1], shadows) &&
        _seenDrops == _seenDropsChecked) {
      return const [];
    }
    // The set made only when an agent is new (perf: a set and two
    // iterators a frame, nearly always empty).
    Set<String>? fresh;
    for (var k = 0; k < 2; k++) {
      final draws = k == 0 ? shown : shadows;
      for (var i = 0; i < draws.length; i++) {
        final name = draws[i].agent.name;
        if (!_seen.contains(name)) (fresh ??= {}).add(name);
      }
    }
    if (lists != null) {
      lists
        ..[0] = shown
        ..[1] = shadows;
      _seenDropsChecked = _seenDrops;
    }
    if (fresh == null) return const [];
    _seen.addAll(fresh);
    final context = FrameContext(
      index,
      width: f.context.width,
      height: f.context.height,
    );
    _declare(context);
    final warm = BuildFrame(this, f.source, context, f.view, f.camera);
    return framePotentialDraws(warm, fresh);
  }
}
