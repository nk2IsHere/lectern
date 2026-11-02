// The game session: a slice, its runtime, the dialog manager, the scenes and
// the Lua state the game scripts run in, with LoadScript's reset (REPORT-engine
// Q5 "LoadScript", ScriptManager_Init 0x51bfd0).
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_flow/mcsm_flow.dart' hide f32, hex64;
import 'package:mcsm_jobs/mcsm_jobs.dart';
import 'package:mcsm_look/mcsm_look.dart'
    show FinalAntiAliasing, TextFont, finalAntiAliasingFor;
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_lua_native/mcsm_lua_native.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:mcsm_snap/mcsm_snap.dart';
import 'package:vector_math/vector_math.dart' show Quaternion, Vector3;

import '../api/agents.dart';
import '../api/boot.dart';
import '../api/chores.dart';
import '../api/combat.dart';
import '../api/dialog.dart';
import '../api/engine_misc.dart';
import '../api/event_log.dart';
import '../api/frame.dart';
import '../api/idle.dart';
import '../api/lifecycle.dart';
import '../api/math.dart';
import '../api/misc.dart';
import '../api/pathing.dart';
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
import '../input/input.dart';
import '../input/input_dispatch.dart';
import '../input/pad.dart';
import '../lua/objects.dart';
import '../lua/script_manager.dart';
import '../lua/slice_host.dart';
import '../persist/event_log.dart';
import '../persist/recording.dart' show HostChange;
import '../persist/user_store.dart';
import '../scenes/dialogs.dart';
import '../scenes/preloader.dart';
import '../scenes/resource_sets.dart';
import '../scenes/scenes.dart';
import '../scenes/season.dart';
import '../ui/overlay.dart';
import '../ui/render_area.dart';
import '../ui/style.dart';
import '../ui/subtitles.dart';
import '../ui/text2.dart';
import '../util/math3d.dart' show Quat, Vec;
import '../walk/footsteps.dart';
import '../walk/nav_cam.dart';
import '../walk/path_mover.dart';
import '../walk/triggers.dart';
import '../walk/walk_animator.dart';
import '../walk/walk_boxes.dart';
import 'session_flow_host.dart';

part 'session_agents.dart';
part 'session_boot.dart';
part 'session_chores.dart';
part 'session_frame.dart';
part 'session_lua.dart';
part 'session_prefs.dart';
part 'session_resources.dart';
part 'session_state.dart';
part 'session_types.dart';
part 'session_wiring.dart';

/// The engine's five init chunks, each `luaL_loadstring` + pcall at every
/// reset [EXE 0x51c9af–0x51ca0f; REPORT-boot]. Engine behaviour reproduced
/// as text, like the exe's message strings (the typos are the exe's).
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
  GameSession(
    String slicePath, {
    this.onNewLua,
    void Function(String)? log,
    this.dt = 1 / 30,
    int Function()? time,
    this.timeSeed,
    bool preload = false,
    this.store,
  }) : assert(time == null || timeSeed == null, 'time or timeSeed, not both'),
       assert(timeSeed != 0, 'time seed 0: the engine RNG sticks at 0'),
       slice = _SessionSlice(slicePath, log ?? ((_) {})),
       log = log ?? ((_) {}),
       _time = time {
    _wire(slicePath, preload);
  }

  final SliceIndex slice;
  final void Function(String) log;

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

  /// A debug god mode (the player's toggle, not the exe's): S1's own
  /// switches, set each frame before the scripts run — the "Enable God
  /// Mode" pref (Struggle.lua mashes for the player) and every combat
  /// player's post-hit invincibility window held open (Combat.lua skips
  /// hits on an agent with `bCombatPostHitInvincibility` until "Post Hit
  /// Invincibility Time" after its `combatHitTime`). Recorded per frame.
  bool godMode = false;
  bool _godWasOn = false;
  LuaContext? _godLua;
  Object? _godFn;

  /// The exe's render quality level (`[0xdec370]+0x68`, 0x46d100): 0 is
  /// PC's top level (the first one its platform mask allows, 0x46d2d0), 1
  /// the lower one. Project.lua sets it once per process from the prefs'
  /// "Render Quality" (1–9, default 7 in project_settings.prop) through
  /// `RenderSetCurQualityLevel`: values below 7 give 1. The player's look
  /// applies it (docs/formats/visual.md "Render Quality").
  int renderQuality = 0;

  /// A prefs-scale Render Quality that `RenderSetCurQualityLevel` uses in
  /// place of the value Lua passes (`--render-quality`, so tests and
  /// captures pin it without touching the prefs).
  num? renderQualityPin;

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

  /// The engine RNG (`[0xdd58e8]`): `math.random` and `RandomSeed`; it
  /// outlives LoadScript's Lua states.
  final rng = LuaRng();

  /// Called with every new Lua state, after the engine bindings and before
  /// any script runs (tests and tools add globals here).
  final void Function(LuaContext)? onNewLua;
  late final SliceLuaHost luaHost;

  /// The engine's registered Lua names (the slice's `engine_api.json`).
  late final List<String> engineNames;
  late final Runtime runtime;
  late final DialogLibrary dialogs;
  late final DlgManager dlg;

  /// The input maps (`InputMapperActivate`) and the event queue.
  InputMappers get input =>
      snapInput ??= InputMappers('${slice.root}/json/imap', log);

  /// [input] once made (snapshots read it without making it).
  InputMappers? snapInput;

  /// The input gate `[0xdd3d3f]`: closed until the host has focus; while
  /// closed nothing is queued and dispatch drops the queue.
  bool focused = false;

  /// Cursor 0, normalized render-area coordinates (top-left origin).
  ({double x, double y}) cursor = (x: 0, y: 0);

  /// The host's cursor position, resampled into [cursor] at dispatch.
  ({double x, double y})? hostCursor;

  /// `CursorHide`: the cursor isn't drawn (it still moves and picks).
  bool cursorHidden = false;

  /// Cursor 0's prop, as `CursorSet` named it (null: none set yet).
  PropSet? cursorProps;

  /// How cursor 0 draws (REPORT-ui-traces (d)): its prop's "Cursor
  /// Texture" (51c25e409538692a, the texture's stem), Size, Offset X/Y and
  /// Color, read live (the parents are cursor.prop and module_cursor.prop).
  /// Null without a prop or texture.
  CursorLook? get cursorLook {
    final p = cursorProps;
    if (p == null) return null;
    final tex = p.get(0x51c25e409538692a)?.value;
    final file = tex is Map ? tex['file'] : null;
    if (file is! String || file.isEmpty) return null;
    double value(String key, double d) =>
        switch (p.get(symbolOfLua(key))?.value) {
          final num n => n.toDouble(),
          _ => d,
        };
    final color = p.get(symbolOfLua('Cursor Color'))?.value;
    return CursorLook(
      texture: file.toLowerCase().endsWith('.d3dtx')
          ? file.substring(0, file.length - 6)
          : file,
      size: value('Cursor Size', 32),
      offsetX: value('Cursor Offset X', 0),
      offsetY: value('Cursor Offset Y', 0),
      color: color is List
          ? [for (final c in color) (c as num).toDouble()]
          : const [1.0, 1.0, 1.0, 1.0],
    );
  }

  /// The rollover agent `[0xdd8ca8]`.
  GameAgent? rollover;

  /// The host's held keys, by Windows VK (`InputPCIsVKeyPressed`).
  final keysDown = <int>{};

  /// The host's game pad as the exe's poll reads it; null while the host
  /// has never reported one (the exe found none at boot). A pad the host
  /// lost stays as [PadState.idle].
  PadState? get pad => _pad;
  set pad(PadState? p) {
    _pad = p;
    if (p != null) {
      padPoll
        ..found = true
        ..xbox = p.xbox;
    }
  }

  PadState? _pad;

  /// The pad poll's state and the engine's joystick settings.
  final padPoll = PadPoll();

  /// Called when Lua moves the cursor (`CursorSetPos`, …): the host warps.
  void Function(double x, double y)? onCursorSet;

  /// Every host post, before the remap (the input recorder).
  void Function(InputEvent e)? onPost;

  /// Each frame's dt as [tick] starts it (the input recorder).
  void Function(double dt)? onTick;

  /// Each change the host made to the game besides input (the input
  /// recorder): a [touch], a Render Quality change. A route must carry them
  /// to replay exactly.
  void Function(HostChange change)? onHostChange;

  /// Each script call of `GetFrameTime`, with the calling thread (a probe:
  /// route_bench's `MCSM_TRACE_QTE` finds QuickTimeEvent.lua's PlayerSucks).
  void Function(LuaThread L)? onFrameTime;

  /// Enqueue (0x56f820): platform codes fan out through the remap; nothing
  /// is queued while the gate is closed.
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
    if (focused) input.queue.add(e);
  }

  // --- Walk boxes (REPORT-freewalk Q1) ------------------------------------
  final _walkBoxes = <String, WalkBoxes?>{};
  Map<String, File>? _wboxFiles;

  /// A Handle value's file name (null for none).
  static String? handleFile(Object? v) => _handleFile(v);

  static String? _handleFile(Object? v) => switch (v) {
    {'file': final String f} when f.isNotEmpty => f,
    final String f when f.isNotEmpty => f,
    _ => null,
  };

  /// Each agent's PathMover, made by the first PathAgent* call that needs
  /// one (get-or-create 0x7256e0); updated in the Periodic step.
  final pathMovers = <GameAgent, PathMover>{};

  /// Periodics made at run time by bindings (the physics movers of
  /// api/combat.dart), newest first: the Periodic list prepends (0x642730).
  /// Each returns false to leave the list.
  final periodics = <bool Function()>[];

  /// WalkAnimators, made at agent setup for module_walk_animator agents.
  final walkAnimators = <GameAgent, WalkAnimator>{};

  /// Triggers (0x6d76a0), made at agent setup for agents whose props
  /// inherit module_trigger; in creation order.
  final triggers = <Trigger>[];

  /// The triggers' placement epoch: agents' placed boxes are computed once
  /// per value (bumped at the step and whenever a trigger runs Lua).
  int placeStamp = 0;

  /// NavCams (0x8163f0), made at agent setup for agents whose props inherit
  /// module_nav_cam and module_camera; in creation order.
  final navCams = <GameAgent, NavCam>{};

  /// Text agents' dialog text (module_text2.prop; REPORT-text2).
  final texts = <GameAgent, AgentText>{};

  final _textureOverrides = <GameAgent, TextureOverrides>{};

  /// Bumped by every texture override or hide (the player re-applies then).
  int textureOverrideVersion = 0;
  final _fonts = <String, TextFont?>{};
  final _textureSizes = <String, (double, double)?>{};

  /// The Style component of each styled agent (REPORT-style).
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

  /// The player released the snapshot of a frame ([ReleaseOp]; the frame
  /// extractor's pose store).
  void Function(int frame)? onPoseRelease;

  /// Engine API calls by name over every Lua state (the coverage report).
  final apiCalls = ApiCallCounts();
  final apiBound = <String>{};

  /// `GameSetName`/`GameGetName`.
  String gameName = '';

  /// The physics movers (api/combat.dart's PhysicsWorld), once made.
  Object? physicsWorld;

  /// The session id `GetUniqueSessionString` names (os.time at its first
  /// call), once asked.
  int? sessionIdValue;

  /// The render features Lua set (api/engine_misc.dart).
  final renderFeatureMap = <String, bool>{};

  /// prefs "Agent Map" (`_agents.amap`): (actor, agent name) in key order.
  late final List<(String, String)> agentMap = () {
    final name = _pref('Agent Map', '_agents.amap');
    final f = File('${slice.root}/json/amap/$name.json');
    if (!f.existsSync()) return const <(String, String)>[];
    final root = (jsonDecode(f.readAsStringSync()) as Map)['root'] as Map;
    final entries = ((root['maAgents'] as Map)[r'$map'] as List).cast<List>();
    return [
      for (final e in entries)
        ((e[1] as Map)['mzActor'] as String, (e[1] as Map)['mzName'] as String),
    ];
  }();

  /// `SaveLoadPreSave`/`PostSave` depth and the `SetSaveFinishedCallback`
  /// code (`[0xd98e54]`).
  int saveDepth = 0;
  String saveFinished = '';

  static final _executingDialogNode = symbolOfLua('Executing Dialog Node');

  /// The engine's event logger, its logs and stores (event_log.dart).
  EventLogger get events => snapEvents ??= EventLogger(sliceRoot: slice.root);

  /// [events] once made.
  EventLogger? snapEvents;

  /// The device: the window's back buffer in pixels (`RenderGetDevice-
  /// Resolution`, [0xdd3d60]). The host sets it ([setDevice]); 1920×1080
  /// until then (headless runs, and routes recorded before it was known).
  int deviceWidth = 1920, deviceHeight = 1080;

  /// `RenderSetAspectRatio`'s value ([0xdd90b8]; 16:9 at start, 0xc0b100).
  double renderAspect = f32(16 / 9);

  /// `RenderForce_16_by_9_AspectRatio` was called ([0xdd3d8c]): the screen
  /// keeps [renderAspect] inside the device.
  bool forceAspect = false;

  /// The screen inside the device ([exeScreen], 0x489720): what the 3D and
  /// UI scenes draw on, and what `RenderGetScreenResolution`,
  /// `GetDeviceDimensions` and `RenderGetAspectRatio` report. S1's menus
  /// fill the window; its episodes keep 16:9.
  ({int width, int height}) get screen =>
      exeScreen(deviceWidth, deviceHeight, renderAspect, forceAspect);
  int get renderWidth => screen.width;
  int get renderHeight => screen.height;

  /// `GetAverageFrameTime`: the last 64 positive frame dts.
  final _frameTimes = <double>[];
  double get averageFrameTime => _frameTimes.isEmpty
      ? 0
      : _frameTimes.reduce((a, b) => a + b) / _frameTimes.length;

  /// `LangSetCurLanguage` (lower-cased).
  String language = 'english';

  /// The resource sets (`resource_sets.json`).
  ///
  /// The slice loads a file it holds for a set (its `setFiles`: the main
  /// menu's, outside an episode's boot) only while that set is enabled.
  ResourceSets get resourceSets => snapResourceSets ??= () {
    final sets = ResourceSets(slice.root);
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
  /// `project.prop` and its `project_*.prop` parents (REPORT-boot Q4).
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

  /// Scenes `ScenePreload` asked for (episode M0 R5), in request order: the
  /// player drains them to build each scene's host ahead of its open.
  final preloadRequests = <String>[];

  /// Scenes whose music drifts across the scene change
  /// (`SoundStartMusicDriftForSceneChange`, the music track's +0x3c,
  /// REPORT-pause-audio §1): a non-bottom track keeps playing instead of
  /// pausing. Cleared when the scene closes.
  final musicDrift = <String>{};

  /// The user store's save bundles: bundle → resource name → set.
  final bundles = <String, Map<String, PropSet>>{};

  /// The entry count of each bundle map as the store loaded it (snapshots
  /// name an unchanged one by its bundle).
  final _storeBundleSizes = Expando<int>('store bundle size');

  /// Records [m] as the store loaded it ([bundles]).
  void snapStoreBundle(Map<String, PropSet> m) =>
      _storeBundleSizes[m] = m.length;

  /// Each bundle's `default.save` (SaveGame, 0x55c660), by bundle.
  final saveGames = <String, SaveGame>{};

  /// The location `Create` put a resource in (`logical:<User>/x` →
  /// `<user>`), by lower-case name; a bundle with none is a `<User>` file.
  final resourceLocations = <String, String>{};

  /// Sub-bundles `BundleCreateResource` made, by parent bundle.
  final bundleChildren = <String, Set<String>>{};

  /// The script RunScriptFile last ran to the end (`[0xd89518]`).
  String currentScript = '';

  /// A pending `LoadGame` (0x55b800): the bundle (request +0x1c); it and
  /// `ResetGame` share the request, last wins.
  String? _loadRequest;

  /// The loaded save's agent locations not yet applied (request +0x28):
  /// agent setup applies and drops them (0x55c170).
  final pendingLocations = <SavedLocation>[];

  /// Runtime sets SaveGame marked unsaveable (PropertySet +0x4 bit 9):
  /// agents of an "Exclude From Save Games" scene, "Scene: Transient" ones.
  final noSaveSets = <String>{};

  /// A pending `ResetGame` (last wins): the script and the set Symbols.
  (String, List<int>)? _resetRequest;
  bool _pendingLoaded = false;

  /// No Lua state (ResetGame shut it down).
  bool _closed = false;

  /// True between a ResetGame's teardown and its script's reset (step 11).
  bool get luaClosed => _closed;

  /// `SetDoPostUpdateScriptCall` (`[0xe02d51]`).
  bool postUpdate = false;

  /// `RenderDelay` frames left (render bookkeeping).
  int renderDelay = 0;

  /// The same hold in game seconds, at the exe's 60 frames a second: what
  /// [holdRender] asked for, less each frame's dt since.
  double renderDelayTime = 0;

  /// Raises the render-skip counter (`[0xdd3d80]`) to at least [n] frames:
  /// `RenderDelay(n)`, `CameraActivate` (1), a popped "Chore" layer (1),
  /// LoadGame (3). The exe consumes one per frame, so a hold is n frames of
  /// whatever rate it runs at. Its holds were made for 60: a dialog's camera
  /// cut hides an 82 ms master-cut gap there under CameraCutDetector's
  /// RenderDelay(4) and the cache's RenderDelay(1) [ORACLE 2026-10-26: Ep105
  /// `amb_killZombieOlivia_1` at 1/60 s, both phases: no gap frame drawn],
  /// while at the port's 90–120 frames a second the same five frames ended
  /// mid-gap and two frames of the reverted visibility and the stale
  /// `cam_cutsceneChore` were drawn (run 20261025-104612 dump 4). So a hold
  /// also lasts at least n/60 s of game time; at 60 or fewer frames a
  /// second the frame count alone decides, as in the exe.
  void holdRender(int n) {
    if (n > renderDelay) renderDelay = n;
    final t = n / 60;
    if (t > renderDelayTime) renderDelayTime = t;
  }

  /// `RenderIsRendering` is false: this frame's draw is skipped.
  bool get renderHeld => renderDelay > 0 || renderDelayTime > 1e-4;

  /// Agents created at run time, set up at frame step 9.

  /// The chore file each played root controller plays (`ControllerGetChore`):
  /// Lua's, and the engine's own (style idles, base layers, the WalkAnimator,
  /// the IdleManager), which the exe names too [ORACLE 2026-10-31, Wine
  /// oracle: `jesse_face_default.chore`, `adv_jesseRunNoMove.chore`].
  final choreOf = SnapWeakMap<Controller, String>('chore');

  /// Controllers started by `PlayAnimation`, advanced with the others.
  final animations = <Controller>[];

  /// `ChorePlay`: the chore's controller (fresh), or null when the slice
  /// doesn't have it.
  final _missingChores = <String>{};

  /// Each scene's camera as of its last change (to see chore switches).
  final _lastCamera = <GameScene, GameAgent?>{};

  /// The camera each scene's change callbacks were last run with (by
  /// [cameraChanged] or a "Chore" layer add's [_cameraCallbacks]).
  final _lastCalledCamera = <GameScene, GameAgent?>{};

  /// Whether [i] (or a nested chore of it, to depth 8) has an agent
  /// instance on the scene agent [lower].
  static bool _bindsAgent(ChoreInst i, String lower, int depth) {
    if (depth >= 8) return false;
    for (final ai in i.agents) {
      if (ai.sceneAgent.toLowerCase() == lower) return true;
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
  (Vec, Quat)? posedNode(GameAgent a, int node) => _posedNode(a, node);

  @override
  GameAgent? choreCamera(GameScene s) => _choreCamera(s);

  static final _activeCameraKey = symbolOfLua('Active Camera');
  final _choreCameraMemo =
      <
        GameScene,
        ({int live, GameAgent? sceneAgent, PropValue? value, GameAgent? camera})
      >{};

  /// Each scene's "Chore" layer as of the last check, and whether the scene
  /// camera then was the layer's.
  final _layerHeld = <GameScene, bool>{};

  /// This frame was drawn: false while RenderDelay holds it, e.g. the frame
  /// a "Chore" layer holding the current camera went (0x49b7c3: the skip
  /// counter `[0xdd3d80]` = max(1, …); 0x655a90 skips the draw).
  bool rendered = true;
  Map<int, String>? _filesMade;

  /// The files [registerResource] added, in order (snapshots).
  final registeredFiles = <String>[];

  /// Resources `Create` made that aren't property sets (bundles), by
  /// lower-case name.
  final createdResources = <String>{};

  /// Every Lua state this session made, held weakly: a snapshot writes the
  /// objects of an older one something still holds (an input map's cached
  /// handler from the state a reset closed), and its reader makes that
  /// state again.
  final luaStates = <WeakReference<LuaContext>>[];

  /// A debug menu button pressed as DebugMenu_OnPressButton does: the
  /// menu's state, then in a system script state (the menu's, run until
  /// its logic scene is open) its
  /// [command] by DoString (ExecuteCommand), `Callback_DebugMenuLoadScript`
  /// (GameOverrides: "Script - Previous" = DebugMenu), and LoadScript of
  /// [script].
  /// (agent>target) pairs whose Location Info target was missing, logged once.
  final _missingAttach = <String>{};

  // --- Snapshots (spec 2026-10-29-state-snapshots) ------------------------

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

  /// The loaded save's locations go in first (0x4eed25 → 0x55c170).
  @override
  void setupFlush() {
    applySavedLocations(this);
    flush();
  }

  final _cameraPushed = SnapWeakMap<GameAgent, bool>('cameraPushed');
  static final _cameraPushKey = symbolOfLua('Camera Push');

  /// `WalkAnimatorUsePrioritiesVer2` (0x74ea10, Project.lua:52): base
  /// layers then play eyes at −548 and the idle face at −1001.
  bool walkPrioritiesVer2 = false;

  /// The WalkAnimator's three layer controllers in its own order (Eyes
  /// +0x18, Idle +0x10, Idle Face +0x14): how SetVisible stops and plays
  /// them (0x6dc613–0x6dc62b, 0x6dc66f–0x6dc687).
  static const _layerOrder = [
    'Walk Animation - Eyes',
    'Walk Animation - Idle',
    'Walk Animation - Idle Face',
  ];

  static final _lookAtTargetsPref = symbolOfLua(
    'Project Generates Procedural Look At Targets',
  );

  /// [scene]'s time scale, as a controller's root reads it
  /// (`ControllerSetScene`; a snapshot's recipe).
  static double Function() sceneScaleOf(GameScene scene) =>
      snapFn(() => scene.timeScale, 'game.sceneScale', [scene]);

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
  }

  @override
  void runSceneCode(String code) {
    if (code.isNotEmpty) lua.sm.doString(code);
  }

  @override
  void sceneOpenFinished(GameScene s) {
    runtime.log.add(runtime.time, 'scene_open', {'scene': s.name});
    _hook('EngineOnSceneOpenFinished', s);
  }

  /// The scene a SceneOpen named that the slice lacks: the slice's end
  /// (REPORT-sp4f-montage Q6; the exe would load it). Null while playing.
  String? sliceEnded;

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
    _hook('EngineOnSceneAddFinished', s);
  }
}
