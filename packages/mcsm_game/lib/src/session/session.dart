// The game session: a slice, its runtime, the dialog manager, the scenes and
// the Lua state the game scripts run in, with LoadScript's reset (see
// formats/telltale/engine-api/frame.md, "Boot and resets").
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_flow/mcsm_flow.dart' hide f32, hex64;
import 'package:mcsm_look/mcsm_look.dart'
    show
        FinalAntiAliasing,
        TextureSwaps,
        TextFont,
        finalAntiAliasingFor,
        sliceTextureInfo;
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:prismarine_jobs/prismarine_jobs.dart';
import 'package:prismarine_kept/prismarine_kept.dart';
import 'package:prismarine_lua_native/prismarine_lua_native.dart';
import 'package:prismarine_snap/prismarine_snap.dart';
import 'package:vector_math/vector_math.dart'
    show Matrix3, Matrix4, Quaternion, Vector3;

import '../api/agents.dart';
import '../api/boot.dart';
import '../api/chores.dart';
import '../api/combat.dart';
import '../api/cursor.dart';
import '../api/dialog.dart';
import '../api/engine_misc.dart';
import '../api/enlighten.dart';
import '../api/event_log.dart';
import '../api/frame.dart';
import '../api/idle.dart';
import '../api/lifecycle.dart';
import '../api/localization.dart';
import '../api/math.dart';
import '../api/misc.dart';
import '../api/overlays.dart';
import '../api/pathing.dart';
import '../api/platform.dart';
import '../api/playback.dart';
import '../api/properties.dart';
import '../api/registry.dart';
import '../api/resources.dart';
import '../api/rest.dart';
import '../api/saveload.dart';
import '../api/scenes.dart';
import '../api/selectable.dart';
import '../api/subtitles.dart';
import '../api/threads.dart';
import '../api/transforms.dart';
import '../enlighten/enlighten_update.dart';
import '../ext/session_extensions.dart';
import '../input/drive_script.dart';
import '../input/input.dart';
import '../input/input_dispatch.dart';
import '../input/pad.dart';
import '../look/drawn_agents.dart';
import '../look/material_runtime_props.dart';
import '../lua/objects.dart';
import '../lua/script_manager.dart';
import '../lua/slice_host.dart';
import '../persist/event_log.dart';
import '../persist/recording.dart' show HostChange;
import '../persist/slot_log.dart';
import '../persist/user_store.dart';
import '../scenes/dialogs.dart';
import '../scenes/episode_opening.dart';
import '../scenes/preloader.dart';
import '../scenes/resource_sets.dart';
import '../scenes/scene_end_cut.dart';
import '../scenes/scenes.dart';
import '../scenes/schedule.dart';
import '../scenes/script_scenes.dart';
import '../scenes/season.dart';
import '../sim/frame.dart' show isHosted3d;
import '../ui/overlay.dart';
import '../ui/render_area.dart';
import '../ui/screen_overlays.dart';
import '../ui/style.dart';
import '../ui/subtitles.dart';
import '../ui/text2.dart';
import '../walk/footsteps.dart';
import '../walk/idle_pins.dart';
import '../walk/nav_cam.dart';
import '../walk/path_mover.dart';
import '../walk/triggers.dart';
import '../walk/walk_animator.dart';
import '../walk/walk_boxes.dart';
import 'session_flow_host.dart';

part 'session_agents.dart';
part 'session_boot.dart';
part 'session_chores.dart';
part 'session_display.dart';
part 'session_frame.dart';
part 'session_input.dart';
part 'session_lua.dart';
part 'session_prefs.dart';
part 'session_resources.dart';
part 'session_save_creator.dart';
part 'session_state.dart';
part 'session_types.dart';
part 'session_wiring.dart';

/// The engine's five init chunks, each `luaL_loadstring` + pcall at every
/// reset (see formats/telltale/engine-api/frame.md, "Boot and resets").
/// Engine behaviour reproduced as text, like the exe's message strings (the
/// typos are the exe's).
const _initChunks = [
  '_ttbCollectGlobals = true;',
  'function ttSetErrorOnGlobalCreation() _ttbCollectGlobals = false; end',
  'function ttAgttemptToWriteReadOnlyTable(t,k,v) Print("Attemp to write read only value") end',
  'function ttDoSystemFile(file) _ttbCollectGlobals = true; dofile(file); end',
  'function math.log10(x) return math.log(x,10) end',
];

/// A resource address's file name: the text after the last '/', then
/// after any scheme ':' (`logical:<User>/x.bundle`, `ttcache:prefs.prop`).
String resourceFileOf(String address) {
  final last = address.split('/').last;
  return last.substring(last.lastIndexOf(':') + 1);
}

/// An engine-side key callback (Dart): run at the flush with the set and
/// the key.
typedef EngineKeyCallback = void Function(PropSet set, int key);

/// The engine under the game: run a slice from its Lua.
class GameSession implements SceneHooks {
  /// `MCSM_POSE_WORKERS`, 4 when it is not set. The player's sim and the
  /// route bench give it to their sessions as [poseWorkers].
  static int poseWorkersOfEnvironment() =>
      int.tryParse(Platform.environment['MCSM_POSE_WORKERS'] ?? '') ?? 4;

  GameSession(
    String slicePath, {
    this.onNewLua,
    void Function(String)? log,
    this.dt = 1 / 30,
    int Function()? time,
    this.timeSeed,
    bool preload = false,
    this.store,
    this.poseWorkers = 0,
  }) : assert(time == null || timeSeed == null, 'time or timeSeed, not both'),
       assert(timeSeed != 0, 'time seed 0: the engine RNG sticks at 0'),
       slice = _SessionSlice(resolveSlice(slicePath), log ?? ((_) {})),
       _log = log ?? ((_) {}),
       _time = time {
    _wire(resolveSlice(slicePath), preload);
  }

  final SliceIndex slice;
  final void Function(String) _log;

  /// Logs a line. The extensions see each script error too.
  // alloc: once per session
  late final void Function(String) log = _logLine;

  void _logLine(String m) {
    _log(m);
    if (m.startsWith('ScriptError')) extensions.scriptError(m);
  }

  /// The worker isolates that the session's poses mix on, none for 0.
  final int poseWorkers;

  /// The season the slice was cut from: what the runtime knows of that
  /// season's exe and menus.
  GameSeason get season => GameSeason.byName(slice.season);

  /// The episode set a run boots: the slice's, else the season's first.
  String get bootEpisodeSet =>
      slice.episodeSet ??
      season.need(season.firstEpisodeSet, 'the first episode set');

  /// The user store on disk; null keeps it in memory only (captures, tests,
  /// replays).
  final UserStore? store;

  /// False keeps the shipped debug menu (`ui_debug`) from opening. The
  /// player clears it in a run of the main menu without its developer
  /// options. The UI mod's DebugMenu.lua reads it through PrismUI.
  bool debugMenuAllowed = true;

  /// A debug god mode (the player's toggle, not the exe's): the game's own
  /// switches, set each frame before the scripts run and recorded per frame.
  /// - The "Enable God Mode" pref: Struggle.lua and StruggleQTE.lua mash
  ///   for the player; S2's CombatPlayer_Damaged splashes without damage.
  /// - S1: every combat player's post-hit invincibility window held open
  ///   (Combat.lua skips hits on `bCombatPostHitInvincibility` until "Post
  ///   Hit Invincibility Time" after `combatHitTime`).
  /// - S2: every combat player's stamina held full (a dodge drains it),
  ///   and "Combat Character - Is Invincible" (the dodge's switch) held on
  ///   while a scene has set the player's "Combat Character - Damaged
  ///   Function" to its own, which takes health without asking the pref.
  bool godMode = false;
  bool _godWasOn = false;
  LuaContext? _godLua;
  Object? _godFn, _godFn2, _godOff2;

  /// The generation of the agents' god mode answers ([GameAgent.godKind])
  /// and the clocks it was started at.
  int _godGen = 0;
  final _godClocks = Int64List(5)..fillRange(0, 5, -1);
  KeyClock? _godKey1, _godKey2;

  /// With [godMode] on, the "Enable God Mode" pref stays off: the pref makes
  /// Struggle.lua (S2: StruggleQTE.lua) mash every frame and end the
  /// struggle at 95 % without its finishing prompt, so whoever plays a
  /// struggle to be watched (the patient [Autopilot]) sets this while it
  /// lasts. Recorded per frame.
  bool godNoMash = false;

  /// The input gate, cursor 0, the rollover, held keys and the pad.
  final controls = SessionInput();

  /// Render Quality, the device and screen, and Lua's render features.
  final display = SessionDisplay();

  /// RenderDelay's hold on the frame's draw.
  final render = RenderGate();

  /// The user store's bundles and saves, and the resources Lua made.
  final resources = SessionResources();

  /// `time(NULL)` (os.time, `RandomSeed(0)`): the constructor's `time`
  /// when given; else [timeSeed] plus the game clock's whole seconds (a
  /// deterministic run: replays of its recording draw the same randoms);
  /// else the wall clock, as the exe (a live run). The exe's time() is
  /// never 0, so it never seeds the engine RNG's all-zero state, which
  /// sticks it at 0 (lua-runtime.md "The all-zero state").
  int time() =>
      _time?.call() ??
      switch (timeSeed) {
        final int s => s + clock.floor(),
        null => DateTime.now().millisecondsSinceEpoch ~/ 1000,
      };
  final int Function()? _time;

  /// A deterministic run's time() seed ([time]); tools and captures use
  /// [fixedTimeSeed], a recorded route its header's.
  final int? timeSeed;

  /// The Lua generator: `math.random`, `RandomInt`, `RandomFloat` and
  /// `RandomSeed`; it outlives LoadScript's Lua states (see
  /// formats/telltale/lua-runtime.md, "The engine generator").
  final rng = LuaRng();

  /// The engine's second generator: never seeded, advanced by the engine's
  /// own draws, such as an idle's random start (formats/telltale/
  /// lua-runtime.md "The engine's second generator"; formats/s2/exe.md
  /// "Engine generators"), so they leave the Lua generator's draws as the
  /// exe's.
  final engineRng = LuaRng();

  /// Called with every new Lua state, after the engine bindings and before
  /// any script runs (tests and tools add globals here).
  final void Function(LuaContext)? onNewLua;
  late final SliceLuaHost luaHost;

  /// The extensions that the game folder enables
  /// (docs/areas/runtime.md "Extensions").
  late final SessionExtensions extensions;

  /// Every extension event that the host posts, by the extension's id and
  /// as route JSON (the input recorder).
  void Function(String id, Object? json)? onExtensionEvent;

  /// Posts [event] of the extension [id] from the host, delivered at the
  /// next tick's input step. Dropped when the extension is not attached.
  void postExtension(String id, Object event) {
    final st = extensions.stateOf(id);
    if (st == null) return;
    if (onExtensionEvent case final f?) {
      f(id, extensions.extensionOf(id)!.eventToJson(event));
    }
    st.post(event);
  }

  /// The engine's registered Lua names (the slice's `engine_api.json`).
  late final List<String> engineNames;

  /// [engineNames] as a set, for the bindings' exe test.
  late final Set<String> engineNameSet = engineNames.toSet();
  late final Runtime runtime;
  late final DialogLibrary dialogs;
  late final DlgManager dlg;

  /// The cut chore that ends the shown scene (FrameSnapshot.sceneEndsIn).
  final sceneEnd = SceneEndCut();

  /// The input maps (`InputMapperActivate`) and the event queue.
  InputMappers get input => snapInput ??= InputMappers.ofSlice(slice.root, log);

  /// [input] once made (snapshots read it without making it).
  InputMappers? snapInput;

  /// Called when Lua moves the cursor (`CursorSetPos`, …): the host warps.
  void Function(double x, double y)? onCursorSet;

  /// Called when the game saves into a bundle (`SaveGameToBundle`).
  void Function(String bundle)? onGameSaved;

  /// Every host post, before the remap (the input recorder).
  void Function(InputEvent e)? onPost;

  /// Each frame's dt as [tick] starts it (the input recorder).
  void Function(double dt)? onTick;

  /// Runs as [tick] starts, before the frame changes the game. The sim's
  /// frame store begins the slot of the frame here.
  void Function()? onTickStart;

  /// Runs as [tick] ends, after the frame's last change of the game. The
  /// sim's frame store writes the frame into its slot here.
  void Function()? onTickEnd;

  /// Each change the host made to the game besides input (the input
  /// recorder): a [touch], a Render Quality change. A route must carry them
  /// to replay exactly.
  void Function(HostChange change)? onHostChange;

  /// Each script call of `GetFrameTime`, with the calling thread (a probe:
  /// route_bench's `MCSM_TRACE_QTE` finds QuickTimeEvent.lua's PlayerSucks).
  void Function(LuaThread L)? onFrameTime;

  /// Enqueue: platform codes fan out through the remap; nothing is queued
  /// while the gate is closed (see formats/telltale/engine-api/input.md).
  void post(InputEvent e) {
    onPost?.call(e);
    _post(e);
  }

  /// An event the engine posts itself (the pad poll): the remap and the
  /// gate as [post], not seen by [onPost] (a recording replays the pad's
  /// state, and the poll posts these again).
  void postEngine(InputEvent e) => _post(e);

  void _post(InputEvent e) {
    if (e.code & 0x1000 != 0) {
      for (final c in platformRemap[e.code] ?? const <int>[]) {
        _post(e.withCode(c));
      }
      return;
    }
    enqueue(e);
  }

  /// Appends to the queue if the gate is open.
  void enqueue(InputEvent e) {
    if (controls.focused) input.queue.add(e);
  }

  // --- Walk boxes ------------------------------------------------------------
  final _walkBoxes = <String, WalkBoxes?>{};
  Map<String, GameFile>? _wboxFiles;

  /// A Handle value's file name (null for none).
  static String? handleFile(Object? v) => _handleFile(v);

  static String? _handleFile(Object? v) => switch (v) {
    {'file': final String f} when f.isNotEmpty => f,
    final String f when f.isNotEmpty => f,
    _ => null,
  };

  /// Each agent's PathMover, made by the first PathAgent* call that needs
  /// one; updated in the Periodic step (see formats/telltale/engine-api/
  /// walking.md, "Pathing").
  final pathMovers = <GameAgent, PathMover>{};

  /// Periodics made at run time by bindings (the physics movers of
  /// api/combat.dart), newest first: the Periodic list prepends. Each returns
  /// false to leave the list (see formats/telltale/engine-api/frame.md, "The
  /// frame").
  final periodics = <bool Function()>[];

  /// WalkAnimators, made at agent setup for module_walk_animator agents.
  final walkAnimators = <GameAgent, WalkAnimator>{};

  /// Triggers, made at agent setup for agents whose props inherit
  /// module_trigger; in creation order.
  final triggers = <Trigger>[];

  /// The triggers' placement epoch: agents' placed boxes are computed once
  /// per value (bumped at the step and whenever a trigger runs Lua).
  int placeStamp = 0;

  /// NavCams, made at agent setup for agents whose props inherit
  /// module_nav_cam and module_camera; in creation order.
  final navCams = <GameAgent, NavCam>{};

  /// Text agents' dialog text (module_text2.prop).
  final texts = <GameAgent, AgentText>{};

  final _textureOverrides = <GameAgent, TextureOverrides>{};

  /// Bumped by every texture override or hide (the player re-applies then).
  int textureOverrideVersion = 0;
  final _fonts = <String, TextFont?>{};
  final _textureSizes = <String, (double, double)?>{};

  /// The Style component of each styled agent.
  StyleSystem get style => snapStyle ??= StyleSystem(this);

  /// [style] once made.
  StyleSystem? snapStyle;

  late final SubtitleManager subtitles;
  late final SceneManager scenes;
  late LuaContext lua;

  /// The frame number and the frame's dt.
  int frame = 0;

  /// The preloader (null unless the session preloads).
  Preloader? preloader;

  /// The upcoming needs from the episode's preload schedule (null unless
  /// the host sets one).
  PreloadScheduler? scheduler;

  /// Each dialog instance's leaf node at its last lookahead.
  final _lookedAt = <int, FlowNode>{};

  /// Each finished job of the preload pool (the player's profiler).
  void Function(JobStats stats)? onJobStats;

  double dt;

  /// Σ dt (`GetTotalTime`, Time conditions).
  double clock = 0;

  String? _pendingScript;

  /// The frame step running now (`controllers`, `flush1`, …, `render`;
  /// empty between frames) and a hook called as each starts.
  String phase = '';
  void Function(String phase)? onPhase;

  /// [GameSessionFrame.runKeyCallback] as a function value, made once.
  late final void Function(PropSet set, int key, Object fn) keyCallbackRunner =
      runKeyCallback;
  late final int Function(String agent) _creationRank_ = _creationRank;

  /// Called at the render step once the world is final: S2's Enlighten
  /// update, which the exe runs in the scene's render build.
  void Function()? onRender;

  /// The view test at each render step, which decides whose skeletons mix
  /// (Footsteps2 reads the result), under
  /// [EngineRules.skeletonsMixWhenDrawn], from the first render step. It looks through the shown (bottom) scene's camera at that
  /// scene's agents, as the player draws them; the camera director follows
  /// no camera in an episode.
  DrawnAgents? get drawnAgents => runtime.engine.rules.skeletonsMixWhenDrawn
      ? _drawnAgents ??= _newDrawnAgents()
      : null;
  DrawnAgents? _drawnAgents;

  // alloc-cold: once a session.
  DrawnAgents _newDrawnAgents() => DrawnAgents(
    runtime,
    slice: slice.root,
    aspect: () => display.renderAspect,
    hidden: (name) => scenes.findAgent(name)?.hidden ?? false,
    camera: () => switch (scenes.bottomScene?.camera) {
      final cam? => CameraView(
        cam.name,
        cameraFov(this, cam),
        near: cameraNearOf(this, cam),
        far: cameraFarOf(this, cam),
      ),
      null => runtime.camera.current,
    },
    scene: () => scenes.bottomScene?.name,
  );

  /// The material runtime sets agents' meshes give them at setup, for a
  /// slice with T3MaterialData materials (`materials/`).
  MaterialRuntimeProps? get materialRuntime =>
      _materialData ? _materialRuntime ??= MaterialRuntimeProps(runtime) : null;
  MaterialRuntimeProps? _materialRuntime;
  late final bool _materialData = sliceHasFolder(slice.root, 'materials');

  /// What the next tick's queued scene adds wait for in real time: a
  /// preloaded scene's reads on the workers (MaterialRuntimeProps.loading),
  /// so the add's tick reads none of them itself; null when nothing waits.
  /// Waiting changes only when the tick runs, never what it does.
  Future<void>? get loadsBeforeTick =>
      scenes.addsQueued ? _materialRuntime?.loading : null;

  /// Whether [agent]'s skeleton mixed in the last render step (always
  /// without [EngineRules.skeletonsMixWhenDrawn], where Footsteps2 mixes it
  /// itself).
  bool skeletonMixed(String agent) => drawnAgents?.mixedLast(agent) ?? true;

  /// [ChoreEngine.mixesFirst] under [EngineRules.skeletonsMixWhenDrawn]:
  /// a skeleton of the scene the view test looks at mixes at its first use
  /// in the frame only when an agent drawn last frame draws with it (its
  /// own or a sharer, [DrawnAgents.skeletonDrawnLast]), and not in a frame
  /// RenderDelay holds, whose render step (the mix) Minecraft2.exe skips
  /// (formats/s2/frame.md "Held frames"); any other agent's mixes.
  bool skeletonMixesFirst(String agent) {
    final drawn = _drawnAgents;
    if (drawn == null) return true;
    final a = scenes.findAgent(agent);
    if (a == null || a.scene.name != scenes.bottomScene?.name) return true;
    return !render.held && drawn.skeletonDrawnLast(agent);
  }

  /// [ChoreEngine.attachedParent] with [EngineRules.skeletonsMixWhenDrawn]:
  /// the agent [agent] is attached to, if any.
  String? skeletonParent(String agent) {
    final li = runtime.world.parentOf(agent);
    return li != null && li.attached ? li.agent : null;
  }

  /// [ChoreEngine.onParentPosed]: the parent's pose into the world, where
  /// its attached agents' look-ats measure from it.
  void parentPosed(String agent, AgentState state) =>
      runtime.world.recordPose(agent, state);

  /// The player released the snapshot of a frame ([ReleaseOp]; the frame
  /// extractor's pose store).
  void Function(int frame)? onPoseRelease;

  /// Engine API calls by name over every Lua state (the coverage report).
  final apiCalls = ApiCallCounts();
  final apiBound = <String>{};

  /// `GameSetName`/`GameGetName`.
  String gameName = '';

  /// Each added scene's agent priority (SceneAddWithOptions'
  /// `agentPriority`, 1000 unless given), by lower-cased name.
  final agentPriority = <String, int>{};

  /// The walk-animation component's running byte (AgentSetRunning).
  final running = <GameAgent>{};

  /// The engine's free-walk flag (SetFreewalkEnabled).
  bool freewalk = false;

  /// The localization registry's state (installed bits, scripted
  /// properties).
  final localization = Localization();

  /// The agents whose Mover AgentEnableMover disabled, by lower-cased name
  /// (a destroyed agent's goes with it).
  final disabledMovers = <String>{};

  /// ScenePreload callbacks due at the end of this frame; empty between
  /// frames, so snapshots never hold one.
  final preloadCallbacks = <LuaFunction>[];

  /// The oracle's idle phases a comparison run sets (a run start's
  /// `idlePins`); null in play. Not in snapshots: a run's start sets it.
  IdlePins? idlePins;

  /// The seed every `RandomSeed(0)` takes in a comparison run (a run
  /// start's `pinnedSeed`), as the S2 harness pins the clock in that call
  /// (private/oracle/harness/season2/native/src/seed.rs); null in play, where
  /// it reads [time]. Not in snapshots: a run's start sets it.
  int? pinnedSeed;

  /// A comparison run's drive script (a run start's `drive`); null in play.
  /// Not in snapshots: a run's start sets it.
  DriveScript? drive;

  /// The physics movers (api/combat.dart's PhysicsWorld), once made.
  Object? physicsWorld;

  /// The session id `GetUniqueSessionString` names (os.time at its first
  /// call), once asked.
  int? sessionIdValue;

  /// prefs "Agent Map" (`_agents.amap`): its entries in key order.
  late final List<Map<Object?, Object?>> _agentMapEntries = () {
    final name = _pref('Agent Map', '_agents.amap');
    final f = sliceGameFile(slice.root, 'json/amap/$name.json');
    if (f == null) return const <Map<Object?, Object?>>[];
    final root = (jsonDecode(f.readAsString()) as Map)['root'] as Map;
    final entries = ((root['maAgents'] as Map)[r'$map'] as List).cast<List>();
    return [for (final e in entries) e[1] as Map<Object?, Object?>];
  }();

  /// prefs "Agent Map": (actor, agent name) in key order.
  late final List<(String, String)> agentMap = [
    for (final e in _agentMapEntries)
      (e['mzActor'] as String, e['mzName'] as String),
  ];

  /// prefs "Agent Map": each agent's style idle files (`mazStyleIdles`,
  /// `<guide>-IDLES.prop`) by its name in lower case.
  late final Map<String, List<String>> agentStyleIdles = {
    for (final e in _agentMapEntries)
      (e['mzName'] as String).toLowerCase(): [
        ...((e['mazStyleIdles'] as List?) ?? const []).cast<String>(),
      ],
  };

  /// `SaveLoadPreSave`/`PostSave` depth and the `SetSaveFinishedCallback`
  /// code (see formats/telltale/engine-api/saves.md, "Script helpers").
  int saveDepth = 0;
  String saveFinished = '';

  /// The overlay manager: the save indicator, the loading screen and
  /// Lua's overlays (ui/screen_overlays.dart).
  late final screenOverlays = ScreenOverlays(
    (file) => OverlayData.load(slice.root, file),
  );

  /// A pref naming an overlay (`Save Overlay`, `Loading Screen Overlay`):
  /// its file, null when unset.
  String? overlayPref(String key) =>
      switch (prefs.get(symbolOfLua(key))?.value) {
        final String f when f.isNotEmpty => f,
        {'file': final String f} => f,
        _ => null,
      };

  /// A save's start (SaveLoadPreSave and the engine's saves): the first
  /// of nested ones shows the Save Overlay pref's overlay
  /// (formats/s2/overlays.md "The save indicator").
  void beginSave() {
    if (++saveDepth == 1) {
      if (overlayPref('Save Overlay') case final f?) screenOverlays.show(f, 1);
    }
  }

  /// A save's end: the last hides the save overlay (which stays its
  /// minimum display time) and runs the SetSaveFinishedCallback code,
  /// synchronously as DoStringImpl; the engine leaves the code set.
  void endSave() {
    if (saveDepth == 0 || --saveDepth != 0) return;
    if (saveFinished.isNotEmpty) lua.sm.doString(saveFinished);
    if (overlayPref('Save Overlay') case final f?) screenOverlays.show(f, 2);
  }

  static final _executingDialogNode = symbolOfLua('Executing Dialog Node');

  /// The engine's event logger, its logs and stores (event_log.dart).
  EventLogger get events => snapEvents ??= EventLogger(sliceRoot: slice.root);

  /// [events] once made.
  EventLogger? snapEvents;

  /// Game seconds between let-gos of the clips and chores a long shown
  /// scene has stopped asking for (Fred Town: an hour of play), and the
  /// clock at the last let-go or shown scene's close.
  static const loosenEvery = 300.0;
  double _loosenedAt = 0;

  /// Whether closed scenes' clips, chores and prefetches are let go;
  /// MCSM_FREE=off keeps them, as the player's renderer keeps its loads
  /// (an experiment's before: what the releases cost later switches).
  static final free = Platform.environment['MCSM_FREE'] != 'off';

  /// `GetAverageFrameTime`: the last 64 positive frame dts, as shown
  /// ([RenderGate.shown]).
  final _frameTimes = <double>[];
  double get averageFrameTime {
    // A loop in reduce's order (perf: its closure and a boxed sum per frame
    // time; Lua asks every frame).
    final t = _frameTimes;
    if (t.isEmpty) return 0;
    var sum = t[0];
    for (var i = 1; i < t.length; i++) {
      sum += t[i];
    }
    return sum / t.length;
  }

  /// `LangSetCurLanguage` (lower-cased).
  String language = 'english';

  /// The resource sets (`resource_sets.json`).
  ///
  /// The slice loads a file it holds for a set (its `setFiles`: the main
  /// menu's, outside an episode's boot) only while that set is enabled.
  ResourceSets get resourceSets => snapResourceSets ??= () {
    final sets = ResourceSets(slice.resourceSets);
    slice.setEnabled = (name) => sets.byName(name)?.enabled ?? false;
    return sets;
  }();

  /// [resourceSets] once made.
  ResourceSets? snapResourceSets;

  /// The sets of embedded PropertySet values (a container's elements), by
  /// value: one per session, whatever Lua state reads them.
  final embeddedSets = SnapWeakMap<Map<Object?, Object?>, PropSet>(
    'embedded set',
  );

  /// The prefs (`ttcache:prefs.prop`, `GetPreferences`): local writes over
  /// `project.prop` and its `project_*.prop` parents.
  PropSet get prefs => snapPrefs ??= () {
    final p =
        runtime.props.create('prefs.prop') ??
        runtime.props.resource('prefs.prop')!;
    final project = runtime.props.resource('project.prop');
    if (project != null) p.addParent(project);
    return p;
  }();

  /// [prefs] once made.
  PropSet? snapPrefs;

  /// Agents whose visibility changed since the player last drained this
  /// (it re-applies their `Runtime: Visible`).
  final visibilityChanged = <String>{};

  /// Scenes `ScenePreload` asked for, in request order: the
  /// player drains them to build each scene's host ahead of its open.
  final preloadRequests = <String>[];

  /// Scenes the game is about to open, as their reads ahead begin
  /// (GameSessionReadAhead.readAheadFrom), three strings each: the scene,
  /// the open scene that leads to it (the prediction holds while that one
  /// is open) and how (`dialog`: its dialogs load it; `script`: its own
  /// scripts open it, while it shows). The player loads their hosts and
  /// draws ahead too. Not game state: no snapshot holds it, and nothing in
  /// the game reads it.
  final upcoming = <String>[];

  /// The game clock before which nothing is read ahead (a boot's or a
  /// restore's first scene is shown first), the reads held until then,
  /// whether they were let go once, and the scenes read ahead so far.
  double aheadOpensAt = 2;
  final _aheadLater = <void Function()>[];

  /// Reads ahead waiting for [scriptNames] (a coming scene's dialogs named
  /// by its own script), run when the names land.
  final _namesLater = <void Function()>[];

  /// Whether there is memory to spare for reading coming scenes' chores and
  /// clips minutes ahead (readAheadFrom), and the last answer (logged when
  /// it changes).
  final memoryRoom = MemoryRoom();
  bool? _aheadDeep;
  bool _aheadOpened = false;
  final _readAhead = <String>{};
  ({List<String> opening, Set<String> locations})? _opening;

  /// The scenes and scripts the slice's scripts name (readScriptNames),
  /// read on a worker when preloading begins; null until then.
  ScriptNames? scriptNames;

  /// Scenes whose music drifts across the scene change
  /// (`SoundStartMusicDriftForSceneChange`, the music track's +0x3c): a
  /// non-bottom track keeps playing instead of pausing. Cleared when the
  /// scene closes.
  final musicDrift = <String>{};

  /// The script RunScriptFile last ran to the end (see formats/telltale/
  /// engine-api/saves.md, "What a save holds").
  String currentScript = '';

  /// A pending `LoadGame`: the bundle (request +0x1c); it and `ResetGame`
  /// share the request, last wins (see formats/telltale/engine-api/saves.md,
  /// "Save and load").
  String? _loadRequest;

  /// A pending `ResetGame` (last wins): the script and the set Symbols.
  (String, List<int>)? _resetRequest;
  bool _pendingLoaded = false;

  /// No Lua state (ResetGame shut it down).
  bool _closed = false;

  /// True between a ResetGame's teardown and its script's reset (step 11).
  bool get luaClosed => _closed;

  /// `SetDoPostUpdateScriptCall`: the frame runs `EnginePostUpdate` (see
  /// formats/telltale/engine-api/frame.md, "The frame").
  bool postUpdate = false;

  /// The chore file each played root controller plays (`ControllerGetChore`):
  /// Lua's, and the engine's own (style idles, base layers, the WalkAnimator,
  /// the IdleManager), which the exe names too [ORACLE
  /// `jesse_face_default.chore`, `adv_jesseRunNoMove.chore`].
  final choreOf = SnapWeakMap<Controller, String>('chore');

  /// Controllers started by `PlayAnimation`, advanced with the others.
  final animations = <Controller>[];

  /// `ChorePlay`: the chore's controller (fresh), or null when the slice
  /// doesn't have it.
  final _missingChores = <String>{};

  /// Each scene's camera as of its last change (to see chore switches).
  final _lastCamera = <GameScene, GameAgent?>{};

  /// Each scene's "Chore" layer camera as of the last camera check.
  final _lastLayerCamera = <GameScene, GameAgent?>{};

  /// The camera each scene's change callbacks were last run with (by
  /// [cameraChanged] or a "Chore" layer add's [_cameraCallbacks]).
  final _lastCalledCamera = <GameScene, GameAgent?>{};

  /// Scenes whose "Chore" camera layer a played chore added since the last
  /// callback flush ([EngineRules.cameraLayerAtNextFlush];
  /// session_wiring.dart).
  final _cameraLayerAdds = <GameScene>{};

  /// Scenes a removed chore with their scene agent left since the last
  /// callback flush, whose camera the flush checks
  /// ([EngineRules.cameraLayerAtNextFlush]).
  final _cameraRemovals = <GameScene>{};

  /// Whether [i] (or a nested chore of it, to depth 8) has an agent
  /// instance on the scene agent [lower].
  static bool _bindsAgent(ChoreInst i, String lower, int depth) {
    if (depth >= 8) return false;
    for (final ai in i.agents) {
      if (lowerName(ai.sceneAgent) == lower) return true;
      for (final b in ai.bindings) {
        final n = b.nested;
        if (n != null && _bindsAgent(n, lower, depth + 1)) return true;
      }
    }
    return false;
  }

  final _choreLayers = <GameScene, (ChoreEngine, int, bool)>{};

  static final _locationKeyCrc = symbolOfLua('Scene: Location Info');
  static final _locationKeyHex = hex64(_locationKeyCrc);

  final _playedOn = SnapWeakMap<Controller, List<GameAgent>>(
    'agents found at play',
  );

  @override
  bool posedNodeInto(GameAgent a, int node, Float64List out) =>
      _posedNodeInto(a, node, out);

  @override
  GameAgent? choreCamera(GameScene s) => _choreCamera(s);

  static final _activeCameraKey = symbolOfLua('Active Camera');
  final _choreCameraMemo =
      <
        GameScene,
        ({int live, GameAgent? sceneAgent, PropValue? value, GameAgent? camera})
      >{};

  /// Every Lua state this session made, held weakly: a snapshot writes the
  /// objects of an older one something still holds (an input map's cached
  /// handler from the state a reset closed), and its reader makes that
  /// state again.
  final luaStates = <WeakReference<LuaContext>>[];

  /// (agent>target) pairs whose Location Info target was missing, logged once.
  final _missingAttach = <String>{};

  // --- SceneHooks -------------------------------------------------------------

  @override
  void stopAllDialogs() => dlg.stopAll();

  @override
  void initAgent(GameAgent a) => _initAgent(a);

  static const _ver2Priorities = {
    'Walk Animation - Idle': -1000,
    'Walk Animation - Idle Face': -1001,
    'Walk Animation - Eyes': -548,
  };

  /// The loaded save's locations go in first (see formats/telltale/
  /// engine-api/saves.md, "Loading").
  @override
  void setupFlush() {
    applySavedLocations(this);
    flush();
  }

  final _cameraPushed = SnapWeakMap<GameAgent, bool>('cameraPushed');
  static final _cameraPushKey = symbolOfLua('Camera Push');

  /// `WalkAnimatorUsePrioritiesVer2` (Project.lua calls it at boot): base
  /// layers then play eyes at −548 and the idle face at −1001 (see
  /// formats/telltale/engine-api/walking.md, "Base layers").
  bool walkPrioritiesVer2 = false;

  /// The WalkAnimator's three layer controllers in its own order (Eyes
  /// +0x18, Idle +0x10, Idle Face +0x14): how SetVisible stops and plays
  /// them (see formats/telltale/engine-api/walking.md, "The hide is a stop,
  /// the show a resume").
  static const _layerOrder = [
    'Walk Animation - Eyes',
    'Walk Animation - Idle',
    'Walk Animation - Idle Face',
  ];

  static final _lookAtTargetsPref = symbolOfLua(
    'Project Generates Procedural Look At Targets',
  );

  @override
  void setUpAgent(GameAgent a) => _setUpAgent(a);

  @override
  bool sceneExcluded(GameScene scene) => _sceneExcluded(scene);

  @override
  void releaseRuntimeProps(GameAgent a, {required bool excluded}) =>
      _releaseRuntimeProps(a, excluded: excluded);

  @override
  void destroyAgent(GameAgent a) => _destroyAgent(a);

  @override
  void sceneClosed(GameScene s) {
    runtime.log.add(runtime.time, 'scene_close', {'scene': s.name});
    musicDrift.removeWhere((d) => d.toLowerCase() == s.name.toLowerCase());
    flush();
    // A shown scene's close: the clips no scene asked for since the last
    // one go (SliceIndex.loosenClips), and the lookahead's prefetches from
    // before it the game never asked for (Preloader.dropStale), so a long
    // episode does not keep every clip it played or every branch it
    // passed by.
    if (free && slice.isEpisode && isHosted3d(slice, s.name)) {
      _loosenedAt = clock;
      slice.loosenClips();
      preloader?.dropStale();
    }
  }

  @override
  void runSceneCode(String code) {
    if (code.isNotEmpty) lua.sm.doString(code);
  }

  @override
  void sceneOpenFinished(GameScene s) {
    runtime.log.add(runtime.time, 'scene_open', {'scene': s.name});
    runtime.props.growAhead();
    preloader?.scenePackage(s.name);
    scheduler?.scene(s.name, clock, clock, NeedSource.open);
    _hook('EngineOnSceneOpenFinished', s);
  }

  /// The scene a SceneOpen named that the slice lacks: the slice's end
  /// (the exe would load it), or [sliceEndQuit] when the game asked to
  /// quit. Null while playing.
  String? sliceEnded;

  /// The [sliceEnded] of the game's EngineQuit (the pause menu's Exit
  /// Game): the player closes the session and the app.
  static const sliceEndQuit = 'EngineQuit';

  /// Whether the game's own way back to its main menu (`SubProject_Switch`
  /// to `Menu_Main.lua`, the pause menu's Main Menu) ends the slice, for a
  /// run that the game-wide main menu started and returns to. The host sets
  /// it from the run's start (`mainMenu`), also for a restored session.
  bool endAtMainMenu = false;

  /// Only the scenes that are not the game's UI (`ui_*`) are drawn, as for
  /// the game-wide main menu's backdrop of the season's key art.
  bool sceneryOnly = false;

  /// The save slot a boot plays in (`Saved Game Bundle`, such as
  /// `saveslot2.bundle`), from the run's start (`slot`); null keeps the
  /// store's own slot, or slot 1.
  String? bootSlot;

  @override
  void sceneMissing(String name, {required bool open}) {
    final file = sceneFileName(name);
    if (open) {
      sliceEnded ??= file;
      runtime.log.add(runtime.time, 'slice_end', {'scene': file});
      log('end of slice: SceneOpen($file) — not in the slice');
    } else {
      runtime.log.add(runtime.time, 'warning', {
        'what': 'SceneAdd($file): not in the slice',
      });
    }
  }

  @override
  void sceneAddFinished(GameScene s) {
    runtime.log.add(runtime.time, 'scene_open', {'scene': s.name, 'add': true});
    preloader?.uiScene(s.name);
    scheduler?.scene(s.name, clock, clock, NeedSource.open);
    _hook('EngineOnSceneAddFinished', s);
  }
}
