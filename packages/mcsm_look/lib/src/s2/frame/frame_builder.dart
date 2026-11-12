import 'dart:typed_data';

import 'package:mcsm_math/ucrt.dart' as ucrt;

import '../camera_buffer.dart';
import '../constant_block.dart';
import '../frame_plan.dart';
import '../light_env.dart';
import '../light_env_buffers.dart';
import '../light_env_model.dart';
import '../scene_buffers.dart';
import '../shader_index.dart';
import 'frame_context.dart';
import 'frame_source.dart';
import 'frame_targets.dart';
import 'mesh_draws.dart';
import 'mesh_passes.dart';
import 'mesh_skinning.dart';
import 'particle_state.dart';
import 'post_passes.dart';
import 'post_rules.dart';
import 'shadow_passes.dart';
import 'slice_assets.dart';

/// What S2's frame keeps from one frame to the next: the last view matrix
/// (motion vectors, the previous view-projection), the scene's own clock
/// and each agent's last world matrix (BufferObject's previous world).
class S2FrameMemory {
  List<double>? prevView;

  /// The scene clock (sMaterialSceneTime): the exe adds each frame's step
  /// and wraps at six hours (formats/s2/frame.md "BufferScene").
  double sceneTime = 0;
  int frame = 0;

  /// Each agent's world as it last drew (BufferObject's last world), with
  /// the property set it drew from: an agent of the same name in another
  /// scene is another render object, with a last world of its own.
  final _lastWorld = <String, (Object?, Float32List)>{};

  /// [a]'s world as it last drew, or null when it has not drawn.
  Float32List? lastWorld(S2SceneAgent a) => switch (_lastWorld[a.name]) {
    (final set, final world) when identical(set, a.keysSet) => world,
    _ => null,
  };

  /// Keeps [a]'s world as its last, reusing the kept matrix.
  void keepWorld(S2SceneAgent a) {
    final had = _lastWorld[a.name];
    if (had != null && identical(had.$1, a.keysSet)) {
      had.$2.setAll(0, a.world);
    } else {
      _lastWorld[a.name] = (a.keysSet, Float32List.fromList(a.world));
    }
  }

  /// Values read from an agent's keys, kept from frame to frame while its
  /// keys' version holds (s2AgentMemo), by slot and agent.
  final agentMemo = <String, Map<String, (int, Object?, Object?)>>{};

  /// Each light agent's EnvLight, kept while its keys' version, world
  /// frame and visibility hold.
  final lights = <String, _LightMemo>{};

  /// The scenes' particle emitters and buckets (made with the first frame
  /// that steps them).
  S2Particles? particles;

  /// What a pass group keeps from frame to frame by its own slot name (the
  /// cascades' cull dispatches, the skinning's), one lookup a frame.
  final passMemo = <String, Object>{};

  /// Each agent's last BufferObject with what it was made from: its object
  /// inputs, world and last world (mesh_draws.dart s2DrawObjectBlock).
  final objectBlocks =
      <String, (Object, Float32List, Float32List?, Uint8List)>{};
}

typedef _LightMemo = (
  int,
  Object?,
  List<double>,
  List<double>,
  bool,
  S2EnvLight,
);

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
/// the agent's keys may have changed (S2SceneAgent.keysVersion) or the
/// source can't tell; [make] must read nothing but [a]'s keys and data
/// that never change.
T s2AgentMemo<T>(S2Frame f, S2SceneAgent a, String slot, T Function() make) =>
    s2AgentMemoIn(f.memory.agentMemo[slot] ??= {}, a, make);

/// [s2AgentMemo] in a slot's [memo] (S2FrameMemory.agentMemo), looked up
/// once for a walk over every agent.
T s2AgentMemoIn<T>(
  Map<String, (int, Object?, Object?)> memo,
  S2SceneAgent a,
  T Function() make,
) {
  final v = a.keysVersion;
  if (v == null) return make();
  final had = memo[a.name];
  if (had != null && had.$1 == v && identical(had.$3, a.keysSet)) {
    return had.$2 as T;
  }
  final value = make();
  memo[a.name] = (v, value, a.keysSet);
  return value;
}

/// One frame being built: the source, the plan context, the camera view
/// and blocks every group binds, the render settings and the light
/// environment.
class S2Frame {
  S2Frame(
    this.builder,
    this.source,
    this.context,
    this.view,
    this.camera, {
    S2FrameMemory? memory,
    S2CameraState? cameraState,
  }) : _memory = memory,
       _cameraState = cameraState;
  final S2FrameBuilder builder;
  final S2FrameSource source;
  final S2FrameContext context;
  final S2CameraView view;

  /// BufferCamera at the render size, as the 3D passes bind it.
  final Uint8List camera;

  Uint8List? _cameraRole, _sceneRole;

  /// What the mesh passes keep for this frame and ask for per draw (their
  /// caches, skinned meshes, engine textures, HBAO switch), in fields of
  /// the frame: an Expando lookup per draw was a weak table's hash.
  Object? meshCaches, skinnedMeshes, engineTextures;
  bool? hbaoOn;

  /// [camera] by role (S2FrameRole), as the mesh passes' kept draws bind it
  /// (s2MeshDrawPlan's `keep`).
  Uint8List cameraRole() => _cameraRole ??= context.role(_camera, camera);

  /// [scene] by role, as the kept draws bind it.
  Uint8List sceneRole() => _sceneRole ??= context.role(_scene, scene);

  /// Whether the mesh draws take every agent with meshes, hidden ones and
  /// hidden meshes too (S2FrameBuilder.sceneDraws); never for a drawn frame.
  bool everyAgent = false;

  S2ShaderIndex get index => builder.index;

  /// The builder's prefs at this frame's render size (S2RenderPrefs
  /// .atHeight: settings left to the size take its defaults).
  late final S2RenderPrefs prefs = builder
      .prefsFor(source)
      .atHeight(builder.height);

  /// The builder's memory, or a frame's own (a background scene's
  /// warm-up, which must leave the drawn frames' memos alone).
  S2FrameMemory get memory => _memory ?? builder.memory;
  final S2FrameMemory? _memory;

  /// Which post passes run this frame (post_rules.dart), decided before
  /// the main pass since the glow mask's target depends on it.
  late final S2PostChoice postChoice = s2PostChoiceFor(this);

  /// Where the main pass writes its glow mask: the G-buffer's target when
  /// nothing reads the G-buffer after the main pass, else a target of its
  /// own, since motion blur reads the G-buffer's motion vectors. The exe's
  /// render-target pool picks a free target of the same kind [ORACLE2 A2
  /// capture: the G-buffer's; the frame at cs_Enter_1 1.0 s, with motion
  /// blur: another 1280×720 RGBA8 target].
  String get glowMask {
    if (!postChoice.motionBlur) return S2Targets.gbuffer;
    return context.target(
      'glowMask',
      S2TargetSpec(context.width, context.height, 'R8G8B8A8_UNORM'),
    );
  }

  /// The source's camera, placed once: the world holds still while a frame
  /// is built, and the opaque sort asks for it per draw.
  late final S2CameraState cameraState = _cameraState ?? source.camera!;

  /// A UI-only frame's stand-in for the source's camera (S2FrameBuilder
  /// .build): its first drawn UI view's.
  final S2CameraState? _cameraState;

  /// What the shadow and light-grid groups hand the main pass: the key
  /// light's cascades, each local light's shadow placement by name, and the
  /// texel buffers CS_LightDepthParameters and the cascade fit write
  /// (formats/s2/lighting.md "BufferLightEnv", "BufferLightEnvData"). The
  /// defaults are the treasure room's unfitted key light and no buffers.
  S2KeyShadow keyShadow = S2KeyShadow.unfitted();
  Map<String, S2LightShadow> lightShadows = {};
  S2TextureRef? lightDepthParameters, shadowCascades;

  /// The cinematic rigs' shadow: the moment map the cin-lit draws read
  /// (Sampler_sEVSMShadow1) and its world-to-shadow rows per rig agent.
  S2TextureRef? cinShadow;
  Map<String, List<double>> cinWorldToShadow = {};

  /// Each rig member agent's rig shadow texture (a frame can have several
  /// rigs, each with its own).
  Map<String, S2TextureRef> cinShadows = {};

  /// BufferScene for the frame (the G-buffer, shadow, main and final
  /// resolve passes bind it; formats/s2/frame.md "BufferScene").
  late final Uint8List scene = buildS2BufferScene(
    S2SceneFrame(
      scene: source.sceneKeys,
      camera: cameraState.keys,
      sceneTime: memory.sceneTime,
      prefs: prefs,
    ),
    index.members[1]!,
  ).bytes;

  /// The frame's light environment (formats/s2/lighting.md "The frame's
  /// light list"): EnvLights, Environments and EnvLightGroups of the
  /// scene's agents in scene order, against the view's frustum.
  late final S2LightFrame lights = () {
    final lights = <S2EnvLight>[];
    final envs = <S2Environment>[];
    final groups = <S2LightGroup>[];
    final kinds = memory.agentMemo['light kinds'] ??= {};
    for (final a in source.agents) {
      // Which of the light kinds the agent is, from its keys.
      final (isLight, isEnv, isGroup) = s2AgentMemoIn(
        kinds,
        a,
        () => (
          a.keys('EnvLight - Type') != null,
          a.keys('Env - Groups') != null,
          a.keys('EnvLightGroup - Groups') != null,
        ),
      );
      if (isLight) lights.add(_light(memory.lights, a));
      if (isEnv) {
        envs.add(
          s2AgentMemo(this, a, 'env', () => S2Environment.fromKeys(a.keys)),
        );
      }
      if (isGroup) {
        groups.add(
          s2AgentMemo(
            this,
            a,
            'light group',
            () => S2LightGroup.fromKeys(a.keys),
          ),
        );
      }
    }
    final vp = Float32List.sublistView(camera, 0, 64);
    return s2BuildLightFrame(
      lights: lights,
      environments: envs,
      lightGroups: groups,
      viewPlanes: [s2FrustumPlanes(vp.sublist(0, 16))],
    );
  }();
}

final _camera = S2FrameRole('BufferCamera');
final _scene = S2FrameRole('BufferScene');

/// Agent [a]'s EnvLight, made again only when its keys, world frame or
/// visibility changed.
S2EnvLight _light(Map<String, _LightMemo> memos, S2SceneAgent a) {
  S2EnvLight make() => S2EnvLight.fromKeys(
    a.name,
    a.keys,
    position: a.position,
    rotation: a.rotation,
    visible: a.visible,
  );
  final v = a.keysVersion;
  if (v == null) return make();
  final had = memos[a.name];
  if (had != null &&
      had.$1 == v &&
      identical(had.$2, a.keysSet) &&
      had.$5 == a.visible &&
      _same(had.$3, a.position) &&
      _same(had.$4, a.rotation)) {
    return had.$6;
  }
  final light = make();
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

/// The back buffer for a window of [aspect] (width over height) around a
/// [width] x [height] 3D view: the view grown along the window's longer
/// side; null for no usable aspect.
(int, int)? s2BackBufferFor(int width, int height, double aspect) {
  if (!(aspect > 0) || !aspect.isFinite) return null;
  if (aspect >= width / height) return ((height * aspect).round(), height);
  return (width, (width / aspect).round());
}

/// The 3D view for a window of [width] x [height] pixels: the widest 16:9
/// that fits it, as Minecraft2.exe's 1280 × 800 window draws a 1280 × 720
/// view (formats/s2/frame.md "How the post passes bind"); null for an
/// empty window. [INF the rule beyond that one window]
(int, int)? s2ViewFor(int width, int height) {
  if (width < 16 || height < 9) return null;
  final w = width * 9 <= height * 16 ? width : (height * 16) ~/ 9;
  return (w, (w * 9) ~/ 16);
}

/// Builds S2's frame plan from a frame source each frame, pass group by
/// pass group in Minecraft2.exe's order (formats/s2/frame.md "The frame's
/// passes"): skinning, local-light shadows, the G-buffer, linear depth and
/// depth range, HBAO, the key light's cascades, the light grid, the main
/// pass, glow, depth of field, PostColor, SMAA and FinalResolve.
class S2FrameBuilder {
  S2FrameBuilder(
    this.index, {
    this.prefs = const S2RenderPrefs(),
    this.width = 1280,
    this.height = 720,
    this.backWidth = 1280,
    this.backHeight = 800,
  });
  final S2ShaderIndex index;

  /// The render settings for a source without the game's prefs, and the
  /// run's own choices ([S2RenderPrefs.given]) over the game's; set anew
  /// when the player changes them.
  S2RenderPrefs prefs;

  /// The settings a frame of [source] draws with ([S2RenderPrefs.overGame]),
  /// remade only when the game's prefs or the run's choices change.
  S2RenderPrefs prefsFor(S2FrameSource source) {
    final game = source.prefs;
    if (game == null) return prefs;
    final key = (game, game.version, prefs);
    if (_prefsKey case final k?
        when identical(k.$1, key.$1) &&
            k.$2 == key.$2 &&
            identical(k.$3, key.$3)) {
      return _prefsMade!;
    }
    _prefsKey = key;
    return _prefsMade = prefs.overGame(game);
  }

  (S2Prefs, int, S2RenderPrefs)? _prefsKey;
  S2RenderPrefs? _prefsMade;

  /// Rows (the own-renderer design, R0c): the G-buffer's unskinned opaque
  /// batches go as kept rows (S2RenderPassPlan.rows), neither culled nor
  /// ordered here, for a runner that draws them in pulled form.
  bool rows = false;

  /// The 3D view's render size.
  int width, height;

  /// The back buffer's size: the window's in the exe, which FinalResolve
  /// letterboxes the 3D view into ([fitBackBuffer]).
  int backWidth, backHeight;

  /// Sizes the back buffer to a window of [aspect] (width over height): the
  /// 3D view's size grown along the window's longer side, so the picture
  /// keeps its shape in any window.
  void fitBackBuffer(double aspect) {
    if (s2BackBufferFor(width, height, aspect) case (final w, final h)) {
      backWidth = w;
      backHeight = h;
    }
  }

  /// Sizes the frame to a window of [w] x [h] pixels, as the exe sizes its
  /// own from its window: the back buffer the window's, the 3D view the
  /// widest 16:9 inside it ([s2ViewFor]), so the picture is drawn at the
  /// screen's own resolution rather than scaled up from 1280 × 720.
  void fitWindow(int w, int h) {
    if (s2ViewFor(w, h) case (final vw, final vh)) {
      width = vw;
      height = vh;
      backWidth = w;
      backHeight = h;
    }
  }

  final memory = S2FrameMemory();

  /// The slice's meshes, materials and texture states the mesh passes read.
  late final S2SliceAssets assets = S2SliceAssets(
    index.dir.substring(0, index.dir.length - '/shaders'.length),
  );

  /// The last built frame's warnings (S2FrameContext.warnings).
  List<String> warnings = const [];

  /// The draws agents seen for the first time in the last built frame
  /// could make (s2PotentialDraws), for the runner to prepare before it
  /// records the frame; empty when no new agent shows.
  List<S2DrawPlan> potentialDraws = const [];
  final _seen = <String>{};

  /// The last built frame's CPU time per pass group (ms), for profiles, and
  /// under `loads` the part of it spent reading the slice.
  final timings = <String, double>{};

  /// The plan for the source's current frame, or null when no camera shows.
  S2FramePlan? build(S2FrameSource source) {
    // The scene's clock runs while the scene is active, shown or not, in
    // float32 (formats/s2/frame.md "Frame constant buffers").
    final t = ucrt.r32(memory.sceneTime + ucrt.r32(source.step));
    memory.sceneTime = t >= 21600 ? ucrt.r32(t - 21600) : t;
    advanceParticles(source);
    final made = _frame(source);
    if (made == null) return _uiOnly(source);
    final (f, viewMatrix) = made;
    final context = f.context;
    final loadsBefore = assets.loadMs;
    final sw = Stopwatch()..start();
    void group(String name, void Function(S2Frame) add) {
      add(f);
      timings[name] = sw.elapsedMicroseconds / 1000;
      sw.reset();
    }

    // The frame's mesh draws, collected once and shared by the groups.
    group('collect', (f) {
      s2MeshDraws(f);
      s2MeshDraws(f, shadow: true);
    });
    group('skinning', s2AddSkinning);
    group('localShadows', s2AddLocalShadows);
    group('gbuffer', s2AddGBuffer);
    group('depth', s2AddDepthPasses);
    group('hbao', s2AddHbao);
    group('cascades', s2AddCascades);
    group('lightGrid', s2AddLightGrid);
    group('main', s2AddMainPass);
    group('post', s2AddPost);
    group('skinningFinish', s2FinishSkinning);
    group('potential', (f) => potentialDraws = _potential(f));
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
  void advanceParticles(S2FrameSource source) =>
      (memory.particles ??= S2Particles(assets.dir)).step(source);

  /// The frame when no 3D camera shows (every 3D scene hidden, as the
  /// pause menu's Menu_Open hides them, or none with a camera): the drawn
  /// UI scenes over a cleared frame, FinalResolve, the screen overlays and
  /// the cursor (s2AddUiOnlyPost); null when no UI view has a camera
  /// either. [ORACLE2 ep201 BeaconTown free walk, Esc: the pause menu over
  /// its own background, letterboxed as the 3D frame]
  S2FramePlan? _uiOnly(S2FrameSource source) {
    if (source is! S2UiViews) return null;
    final cam = [
      for (final v in (source as S2UiViews).uiViews) ?v.camera,
    ].firstOrNull;
    if (cam == null) return null;
    final view = S2CameraView(
      rotation: cam.rotation,
      position: cam.position,
      fovY: cam.fovDegrees * 3.141592653589793 / 240,
      near: cam.near,
      far: cam.far,
      aspect: width / height,
      width: width,
      height: height,
    );
    final (block, _) = buildS2BufferCamera(index.members[0]!, view);
    final context = S2FrameContext(index, width: width, height: height);
    S2Targets.declare(context, backWidth: backWidth, backHeight: backHeight);
    final f = S2Frame(
      this,
      source,
      context,
      view,
      block.bytes,
      cameraState: cam,
    );
    final sw = Stopwatch()..start();
    s2AddUiOnlyPost(f);
    timings
      ..clear()
      ..['post'] = sw.elapsedMicroseconds / 1000;
    potentialDraws = const [];
    warnings = context.warnings;
    return context.plan;
  }

  /// A frame of [source]'s current camera on a context of its own, with
  /// the view matrix the next frame keeps; null when no camera shows.
  (S2Frame, List<double>)? _frame(S2FrameSource source, {S2FrameMemory? own}) {
    final cam = source.camera;
    if (cam == null) return null;
    final view = S2CameraView(
      rotation: cam.rotation,
      position: cam.position,
      // The game's field of view is in units of 3/4 degree (π/240 radians;
      // formats/s2/frame.md "BufferCamera").
      fovY: cam.fovDegrees * 3.141592653589793 / 240,
      near: cam.near,
      far: cam.far,
      aspect: width / height,
      width: width,
      height: height,
      prevView: memory.prevView,
    );
    final (block, viewMatrix) = buildS2BufferCamera(index.members[0]!, view);
    final context = S2FrameContext(index, width: width, height: height);
    S2Targets.declare(context, backWidth: backWidth, backHeight: backHeight);
    return (
      S2Frame(this, source, context, view, block.bytes, memory: own),
      viewMatrix,
    );
  }

  /// The draws every agent of [source]'s scene could make, shown or hidden
  /// (s2PotentialDraws over a frame that collects hidden agents and meshes
  /// too), for the runner to make ready when the scene comes on screen:
  /// the exe reads a scene's meshes, textures and shaders in its blocking
  /// scene open, and no frame of the scene's play waits on them after it
  /// (formats/s2/exe.md "The recap at the wall clock").
  /// Its agents count as seen, so no later frame lists them again. Empty
  /// when no camera shows.
  List<S2DrawPlan> sceneDraws(S2FrameSource source) =>
      warmScene(source)?.next() ?? const [];

  /// [sceneDraws] a few agents at a time ([S2SceneWarm.next]), from a frame
  /// of [source]'s camera now: a scene added in the background is made
  /// ready over the frames before it shows, as the exe loads it then
  /// (formats/s2/exe.md "Background loads"). [own]: the warm-up keeps its
  /// memos apart from the drawn frames' (a hidden scene's agents share
  /// names with the shown scene's). Null when no camera shows.
  /// [skip]: agents listed already (by name), left out.
  S2SceneWarm? warmScene(
    S2FrameSource source, {
    bool own = false,
    Set<String> skip = const {},
  }) {
    final made = _frame(source, own: own ? S2FrameMemory() : null);
    if (made == null) return null;
    final f = made.$1..everyAgent = true;
    return S2SceneWarm._(this, f, [
      for (final a in source.agents)
        if (a.meshes.isNotEmpty && !skip.contains(a.name)) a,
    ]);
  }

  /// [s2PotentialDraws] of the agents [f] draws that no frame drew before,
  /// on a frame of its own, so [f]'s plan is untouched.
  List<S2DrawPlan> _potential(S2Frame f) {
    final fresh = {
      for (final d in s2MeshDraws(f))
        if (!_seen.contains(d.agent.name)) d.agent.name,
      for (final d in s2MeshDraws(f, shadow: true))
        if (!_seen.contains(d.agent.name)) d.agent.name,
    };
    if (fresh.isEmpty) return const [];
    _seen.addAll(fresh);
    final context = S2FrameContext(index, width: width, height: height);
    S2Targets.declare(context, backWidth: backWidth, backHeight: backHeight);
    final warm = S2Frame(this, f.source, context, f.view, f.camera);
    return s2PotentialDraws(warm, fresh);
  }
}

/// A scene's draws for the runner to make ready (S2FrameBuilder.warmScene),
/// listed agent by agent over one frame of the scene: its agents as they
/// were when it began, its light environment as then.
class S2SceneWarm {
  S2SceneWarm._(this._builder, this._frame, this._agents);
  final S2FrameBuilder _builder;
  final S2Frame _frame;
  final List<S2SceneAgent> _agents;
  int _next = 0;

  /// The next agent's meshes read so far: an agent's meshes are read one
  /// at a time before its draws are listed, so one with dozens of meshes
  /// does not hold a frame's build up (BeaconTown's terrain).
  int _read = 0;

  /// Whether every agent is listed.
  bool get done => _next >= _agents.length;

  /// The agents listed so far, by name.
  final listed = <String>{};

  /// The next agents' draws: until [budgetMs] has passed (at least one
  /// agent's), or every agent left. Listed agents count as seen, so no
  /// later frame lists them again (S2FrameBuilder.potentialDraws).
  List<S2DrawPlan> next({double? budgetMs}) {
    final out = <S2DrawPlan>[];
    final sw = Stopwatch()..start();
    final f = _frame;
    bool spent() =>
        budgetMs != null && sw.elapsedMicroseconds >= budgetMs * 1000;
    while (!done) {
      final next = _agents[_next];
      while (_read < next.meshes.length) {
        try {
          _builder.assets.read(next.meshes[_read++]);
        } on Object {
          // Left to the listing, which names the problem.
        }
        if (spent()) return out;
      }
      _read = 0;
      final a = _agents[_next++];
      listed.add(a.name);
      try {
        final draws = s2MeshDrawsOf(f, [a], false);
        final shadows = s2MeshDrawsOf(f, [a], true);
        if (draws.isNotEmpty || shadows.isNotEmpty) {
          _builder._seen.add(a.name);
          out.addAll(s2PotentialDrawsOf(f, draws, shadows));
        }
      } on Object catch (e) {
        // An agent gone since the warm-up began, or one the slice can't
        // feed: its first frame makes it ready instead.
        f.context.warnings.add('${a.name}: not warmed: $e');
      }
      if (spent()) break;
    }
    return out;
  }
}
