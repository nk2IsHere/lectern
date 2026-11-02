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
part 'session_resources.dart';
part 'session_state.dart';
part 'session_types.dart';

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
    luaHost = SliceLuaHost(
      slicePath,
      log: this.log,
      time: this.time,
      clock: () => clock,
    );
    final api = File('$slicePath/engine_api.json');
    engineNames = api.existsSync()
        ? (jsonDecode(api.readAsStringSync()) as List).cast<String>()
        : const [];
    runtime = Runtime(slice, nodes: _SessionNodes(this))
      ..camera.logChanges = false;
    // Attachment targets are the live scenes' agents (AgentDuplicate's too).
    runtime.world.agentExists = (a) => scenes.findAgent(a) != null;
    // Names resolve to the live agents ([SliceIndex.liveAgent]): the world's
    // Location Info scan re-reads every agent only when they change.
    runtime.liveVersion = () => scenes.liveVersion;
    // The Mover's dtS: the frame dt × the agent's scene time scale (0x7daf10).
    runtime.world.timeScaleOf = (a) =>
        scenes.findAgent(a)?.scene.timeScale ?? 1;
    // The procedural look-ats aim from the world model; "cam" is the bottom
    // scene's camera (0x826e7d–0x826ec8).
    runtime.solveLookAtsFromWorld(() => scenes.bottomScene?.camera?.name);
    dialogs = DialogLibrary(slicePath);
    // The user's store (save/load spec R1), before anything reads it.
    store?.load(this);
    // The window sizes in the prefs are the device's.
    _writeDevicePrefs();
    // Preloading (perf spec R4): chores and clips parse on worker isolates
    // ahead of use, fed by DlgPreload, played chores' contents and a warm
    // of the slice's dialogs. Opt-in: headless runs load as before.
    if (preload) {
      slice.jobs = JobPool(
        workers: 4,
        backgroundWorkers: 1,
        onStats: (st) => onJobStats?.call(st),
      );
      // No background warm in play (budget 0): one parser's garbage alone
      // costs more frame time through the shared GC than its loads save;
      // S1's own preload signals cover what play needs (perf-b-walk-nowarm:
      // gaps > 33 ms 31 → 9). The warm is for a future loading screen.
      final p = preloader = Preloader(slice, () => dialogs.all, budgetBytes: 0);
      // Children keep their parent's priority: a warm stays background.
      slice.onPrefetched = (kind, name, chore, priority) {
        // What a lookahead-only chore chains can be freed with it.
        if (chore != null) {
          p.chore(chore, priority: priority, pin: p.pinned(name));
        }
      };
    }
    dlg = DlgManager(SessionFlowHost(this))
      ..onNodeEventBegin = (id) {
        events
          ..begin()
          ..add(_executingDialogNode, LoggedValue.symbol(id));
      }
      ..onNodeEventEnd = () => events.end(frame: frame);
    // Chores' enabled rules (`Chore Resource- Enabled Rule`,
    // `mAgentEnabledRule`) test as the dialog rules do (Rule::TestConditions
    // 0x845c40, from AddResources 0x6ed262 / CreateAgents 0x7dd646).
    final enabledRules = Expando<FlowRule>('chore enabled rule');
    // CreateAgents' `.scene` / audio-interface fallback (0x7dd88c) reads
    // the bottom scene when a chore plays.
    runtime.engine.bottomScene = () => scenes.bottomScene?.name;
    runtime.engine.ruleTest = (m) =>
        dlg.rules.test(enabledRules[m] ??= FlowRule.fromMirror(m));
    // The event log's player choices (SP3's D1 format): Choices nodes with an
    // input choice; the default is the one keyed "Choice - Default".
    dlg.onChoicesRegistered.add((id, reg) {
      if (!reg.choices.any((c) => c.conditions.hasInput)) return;
      runtime.log.add(runtime.time, 'choices', {
        'instance': id,
        'choices': [
          for (final (i, c) in reg.choices.indexed)
            {
              'index': i,
              'lineId': _displayTextId(c),
              'text': switch (_displayTextId(c)) {
                final int t => slice.lineById(t)?.text,
                null => null,
              },
              if (_isDefault(c.child)) 'default': true,
            },
        ],
      });
    });
    dlg.onChoiceTaken.add((id, reg, i) {
      if (!reg.choices.any((c) => c.conditions.hasInput)) return;
      runtime.log.add(runtime.time, 'choice', {
        'instance': id,
        'index': i,
        if (_isDefault(reg.choices[i].child)) 'default': true,
      });
    });
    subtitles = SubtitleManager(
      slice,
      (fn, id) => lua.sm.start(fn, [id.toDouble()]),
      dialogInstance: () => dlg.lastExchangeInstance ?? -1,
    );
    // AnimationManager::AddAnimation (0x95fae0, at 0x960164–0x96026f): for
    // a transient (0x100000) "Scene: Location Info" value it registers, the
    // agent's runtime props R first take the agent's current placement — R's
    // own attachment with the node's local transform (node +0x1c, 0x6d8ce0;
    // Get/SetKeyValue 0x4d6b80/0x4d6b00, create 1). So when the chore goes
    // and the held E key leaves (its callbacks fire), the node is put back
    // where it was at the play, unless something wrote R since [ORACLE
    // 2026-10-29, Wine oracle + gdb on 0x4ebfa0: Ep101 WildernessTile's
    // portal-room chore writes Jesse's R as (−0.523, −40.010, 42.650), his
    // pose when it starts; its end leaves him there. Ep105's crown: its
    // clip's persistent detach rewrites R, so the end still sends it to the
    // scene origin].
    runtime.chorePlayed.add((_, inst) {
      void visit(ChoreInst i) {
        for (final ai in i.agents) {
          final keys = runtime.engine.transientKeysOf(ai);
          if (keys.contains('Scene: Location Info') ||
              keys.contains(_locationKeyHex)) {
            _captureLocation(ai.sceneAgent);
          }
          for (final rb in ai.bindings) {
            if (rb.nested case final n?) visit(n);
          }
        }
      }

      visit(inst);
    });
    // Every root chore names its chore for ControllerGetChore, the engine's
    // own plays too.
    runtime.chorePlayed.add((file, inst) => choreOf[inst.controller] ??= file);
    // The agents each chore (and nested chore) found when it was played.
    runtime.chorePlayed.add((_, inst) {
      void visit(ChoreInst i) {
        _playedOn[i.controller] = [
          for (final ai in i.agents) ?scenes.findAgent(ai.sceneAgent),
        ];
        for (final ai in i.agents) {
          for (final rb in ai.bindings) {
            if (rb.nested case final n?) visit(n);
          }
        }
      }

      visit(inst);
    });
    runtime.chorePlayed.add((_, inst) => subtitles.chorePlayed(inst));
    runtime.chorePlayed.add((_, inst) => style.chorePlayed(inst));
    // ChoreAgentInst at play (0x7deb10): an agent with an absoluteNode mixer
    // marks its WalkAnimator chore-moved (0x6db490); the WalkAnimator's update
    // clears it, so only the play frame's jump is masked and the chore's
    // blocking then drives the walk clip as measured motion. 0x7deb10 runs
    // again when a stopped chore is resumed (+0x94 on its reactivation).
    runtime.chorePlayed.add((_, inst) => _markChoreMoved(inst));
    runtime.engine.rootResumed.add(_markChoreMoved);
    // A chore with an agent instance on a scene's agent adds that scene's
    // "Chore" camera layer when it is played (CreateAgents 0x7df780 →
    // 0x49b2e0, a new layer or another reference to it); the add then fires
    // the scene agent's "Active Camera" key callbacks (0x49b52c–0x49b583),
    // which run the scene's camera-change callbacks with the current
    // camera, unchanged or not [EXE; ORACLE 2026-10-24: a free-walk use's
    // chore start calls CameraLensInternal_OnCameraActivate(cam_nav_…) in
    // that frame]. CameraLens.lua's RenderDelay(1) then keeps that frame
    // from being drawn: the frame where PathAgentFacePos has turned Jesse
    // but the use chore's placement and camera only come next frame.
    runtime.chorePlayed.add((_, inst) {
      for (final sc in [...scenes.active]) {
        if (_bindsAgent(inst, sc.name.toLowerCase(), 0)) _cameraCallbacks(sc);
      }
    });
    // AddAnimation (0x95fae0) per found chore agent in chore order: the
    // first one binds an unbound root to its scene (REPORT-pause Q2). Found
    // after the remap: a menu's clone chore follows the clone's scene, not
    // the template scene's (the pause menu's list buttons).
    runtime.chorePlayed.add((_, inst) {
      final root = inst.controller.root;
      if (root.sceneTimeScale != null) return;
      for (final ai in inst.agents) {
        final a = scenes.findAgent(ai.sceneAgent);
        if (a == null || !a.alive) continue;
        root.sceneTimeScale = sceneScaleOf(a.scene);
        return;
      }
    });
    // Last, and best-effort: a played chore's contents are preloaded.
    if (preloader case final p?) {
      runtime.chorePlayed.add((_, inst) => p.chore(inst.data));
      // The outcomes a choice didn't take are freed again.
      dlg.onChoiceTaken.add(
        (id, reg, i) => p.choiceTaken(id, reg.dlg, [
          for (final c in reg.choices) c.child,
        ], i),
      );
      // A Logic node that names a node of its dialog (a death or QTE
      // outcome the scripts run by name later) preloads that node.
      dlg.onLogicRan.add(p.logicRan);
    }
    runtime.engine.events.listen(subtitles.onEvent);
    // A chore's attachment writes the agent's Location Info, whose engine
    // callback (0x4ebfa0) re-parents the node and sets its local transform.
    runtime.engine.attachments.listen((e) {
      final a = scenes.findAgent(e.agent);
      if (a == null) return;
      final info = e.info;
      final p = info.attached ? scenes.findAgent(info.agent) : null;
      a
        ..attachTo(
          p,
          node: info.node == LocationInfo.rootNode
              ? 0
              : int.parse(info.node.substring(0, 8), radix: 16) << 32 |
                    int.parse(info.node.substring(8), radix: 16),
        )
        ..position = [...info.translation]
        ..rotation = [...info.rotation];
      runtime.world.noteLocation(a.name, info);
    });
    scenes = SceneManager(slice, this);
    // Agents are (name, scene) (episode M0 R2): a name resolves to the live
    // agent's own entry first.
    slice.liveAgent = (n) => scenes.findAgent(n)?.data;
    // The scenes report each change, so names may be cached per epoch.
    slice.liveAgentReportsChanges = true;
    scenes.onLiveChanged = slice.liveAgentsChanged;
    lua = _newLua();
    // What construction made (the user store's bundles among the named
    // sets' children): a snapshot's reader makes the same.
    runtime.props.snapMarkBase();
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

  void _applyGodMode() {
    final crc = symbolOfLua('Enable God Mode');
    if (prefs.has(crc)) {
      lua.writeProp(prefs, crc, godMode);
    } else {
      prefs.setLocal(crc, 'bool', godMode);
    }
    _godWasOn = godMode;
    if (!godMode) return;
    if (!identical(_godLua, lua)) {
      _godLua = lua;
      _godFn = lua.sm
          .pcallMain(
            lua.vm.load(
              utf8.encode('''
                return function(name)
                  local a = AgentFind(name)
                  if a then
                    a.bCombatPostHitInvincibility = true
                    a.combatHitTime = GetTotalTime()
                  end
                end
              '''),
              '=godmode',
            ),
            const [],
          )
          .firstOrNull;
    }
    final player = symbolOfLua('Combat Player - Hurt Box Agent');
    for (final scene in scenes.active) {
      for (final a in scene.agents) {
        if (a.alive && propsOf(a).has(player)) {
          lua.sm.pcallMain(_godFn, [a.name]);
        }
      }
    }
  }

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

  /// The prefs key S1 keeps the setting in.
  static final renderQualityKey = symbolOfLua('Render Quality');

  /// `RenderSetCurQualityLevel(value)` (0x72d080): ftol(value) < 7 → 1.
  void setRenderQuality(num value) {
    renderQuality = renderQualityLevelOf(value);
  }

  /// The level a prefs-scale value selects (0x72d098–0x72d0ac).
  static int renderQualityLevelOf(num value) =>
      (value.isFinite ? value.truncate() : 0) < 7 ? 1 : 0;

  /// The prefs' Render Quality (the parent's 7 unless the store holds one).
  int get renderQualityPref => switch (prefs.get(renderQualityKey)?.value) {
    final num n => n.toInt(),
    _ => 7,
  };

  /// The prefs keys of the final anti-aliasing (docs/formats/visual.md
  /// "Anti-aliasing"): `FX anti-aliasing` (default true in
  /// project_gamewindow.prop; the Graphics menu's "aa" toggle; setter
  /// 0x47f600 → `[0xdd3d74]`) and `FX anti-aliasing Type` (default 0;
  /// 0x47f610 → `[0xdd3d78]`).
  static final fxAntiAliasingKey = symbolOfLua('FX anti-aliasing');
  static final fxAntiAliasingTypeKey = symbolOfLua('FX anti-aliasing Type');

  /// The frame's final anti-aliasing as 0x66c8f0 picks its post entry:
  /// with the prefs' `FX anti-aliasing` on, SMAA (entry 0x11) at level 0
  /// with type 0, else FXAA (0x12); off, a plain copy (0x13).
  FinalAntiAliasing get finalAntiAliasing => finalAntiAliasingFor(
    prefOn: switch (prefs.get(fxAntiAliasingKey)?.value) {
      final bool b => b,
      _ => true,
    },
    type: switch (prefs.get(fxAntiAliasingTypeKey)?.value) {
      final num n => n.toInt(),
      _ => 0,
    },
    level: renderQuality,
  );

  /// The player's Render Quality control (S1 has none in its menus; S2's
  /// graphics menu writes the same pref, saves the prefs and applies the
  /// level at once): writes [value] to the prefs as a local key, saves
  /// them to the user store (`SavePrefs`; nothing without a writable
  /// store) and applies the level now. Clears [renderQualityPin].
  void changeRenderQuality(int value) {
    if (prefs.has(renderQualityKey)) {
      lua.writeProp(prefs, renderQualityKey, value.toDouble());
    } else {
      prefs.setLocal(renderQualityKey, 'int32', value);
    }
    savePrefs();
    renderQualityPin = null;
    setRenderQuality(value);
  }

  /// `SavePrefs()` (0x743c10 → 0x408260): writes `prefs.prop` to the user
  /// store; true (the in-memory store keeps it). The debug god mode's own
  /// write of "Enable God Mode" is left out while it is on.
  bool savePrefs() {
    store?.save(this, 'prefs.prop');
    return true;
  }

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

  /// The player's copy of the game (perf plan C2) made a property view
  /// (`view`) or layered an agent's sets (`set`) on a read: the game makes
  /// them too, as one isolate's read would have. Which agents have views
  /// decides what the attachment scan reads, so the input recorder keeps
  /// each touch with its frame.
  void touch(String kind, String agent, int? entry) {
    final e = entry == null ? null : slice.agentAt(entry);
    kind == 'view'
        ? runtime.properties(agent, entry: e)
        : runtime.agentSet(agent, entry: e);
    onHostChange?.call(HostChange.touch(kind, agent, entry));
  }

  /// The player's Render Quality control (the F1 panel): [changeRenderQuality]
  /// as a host change the input recorder keeps.
  void hostRenderQuality(int value) {
    changeRenderQuality(value);
    onHostChange?.call(HostChange.renderQuality(value));
  }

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
  PathMover pathMover(GameAgent a) =>
      pathMovers.putIfAbsent(a, () => PathMover(this, a));

  /// The speed of [a]'s walk clip (its forward `relativeNode` z), or null
  /// without a WalkAnimator (the PathMover then moves at 1.0).
  double? walkForwardSpeed(GameAgent a) => walkAnimators[a]?.clipSpeed;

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

  /// The string [a] shows: its dialog text, else "Text String".
  String textOf(GameAgent a) =>
      texts[a]?.text ??
      switch (propsOf(a).get(symbolOfLua('Text String'))?.value) {
        final String t => t,
        _ => '',
      };

  /// [a]'s ShaderOverride*/ShaderHideTexture state (created on first use).
  TextureOverrides textureOverrides(GameAgent a) =>
      _textureOverrides[a] ??= TextureOverrides();

  /// [a]'s state if any call touched it.
  TextureOverrides? textureOverridesOf(GameAgent a) => _textureOverrides[a];
  final _textureOverrides = <GameAgent, TextureOverrides>{};

  /// Bumped by every texture override or hide (the player re-applies then).
  int textureOverrideVersion = 0;
  final _fonts = <String, TextFont?>{};
  final _textureSizes = <String, (double, double)?>{};

  /// The Style component of each styled agent (REPORT-style).
  StyleSystem get style => snapStyle ??= StyleSystem(this);

  /// [style] once made.
  StyleSystem? snapStyle;

  /// The overlay model as of now (the player's widgets read it).
  OverlayModel overlay() => overlayOf(this);

  /// The pick (0x654f10): the frontmost selectable box under (x, y).
  GameAgent? pick(
    double x,
    double y, {
    bool selectableOnly = true,
    GameScene? scene,
  }) => pickAt(this, x, y, selectableOnly, scene);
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

  /// `ActorToAgent` (0x7c8d20): the first entry whose actor matches
  /// case-insensitively, else null.
  String? actorToAgent(String actor) {
    final a = actor.toLowerCase();
    for (final (act, name) in agentMap) {
      if (act.toLowerCase() == a) return name;
    }
    return null;
  }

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

  /// The host's window, in pixels: the device, and the prefs' "Window
  /// Size" and "Fullscreen Size" (the exe creates its window from them, so
  /// they always agree; Menu_Main_Start and AspectRatio.lua's prefs
  /// callback set the menus' aspect from them).
  void setDevice(int width, int height) {
    if (width <= 0 || height <= 0) return;
    deviceWidth = width;
    deviceHeight = height;
    _writeDevicePrefs();
  }

  static final _windowSizeKeys = [
    symbolOfLua('Window Size'),
    symbolOfLua('Fullscreen Size'),
  ];

  void _writeDevicePrefs() {
    final v = [deviceWidth.toDouble(), deviceHeight.toDouble()];
    for (final k in _windowSizeKeys) {
      final cur = prefs.get(k);
      if (cur == null) continue;
      if (cur.value case [
        final num x,
        final num y,
      ] when x == v[0] && y == v[1]) {
        continue;
      }
      prefs.set(k, v);
    }
  }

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

  /// An agent's property set: created from the slice's data on first use,
  /// kept for the session (INFERRED: the props resource outlives the agent).
  PropSet agentProps(String name) => runtime.agentSet(name);

  /// [a]'s props X, from its own entry (two live agents can share a name;
  /// an agent being set up isn't found by name yet).
  PropSet propsOf(GameAgent a) => runtime.agentSet(a.name, entry: a.data);

  /// Binds [fn] on [a]'s props for [crc], for as long as [a] lives.
  void onKey(GameAgent a, int crc, Object fn) {
    if (propsOf(a).addKeyCallback(crc, fn)) a.keyCallbacks.add((crc, fn));
  }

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

  /// The "Chore" layer's camera: what the scene agent's "Active Camera"
  /// (`<chore>:<camera>`) names (0x49fb20, the text after ':'), while the
  /// layer exists; an empty value or an unknown camera clears it, and the
  /// Lua layer shows.
  @override
  (Vec, Quat)? posedNode(GameAgent a, int node) {
    final m = runtime.world.jointLocal(a.name, hex64(node));
    if (m == null) return null;
    final t = m.getTranslation();
    final q = Quaternion.fromRotation(m.getRotation())..normalize();
    return (Vec(t.x, t.y, t.z), Quat(q.x, q.y, q.z, q.w));
  }

  @override
  GameAgent? choreCamera(GameScene s) {
    if (!choreLayer(s)) return null;
    // Memoized while the scene's agents (made or destroyed: liveVersion)
    // and the scene agent's Active Camera value (a write replaces the
    // PropValue) are the same: the look-at asks once per look-at a frame,
    // and each answer scanned the scene's agents twice (perf).
    final live = scenes.liveVersion;
    final memo = _choreCameraMemo[s];
    final GameAgent? sceneAgent;
    if (memo != null && memo.live == live) {
      sceneAgent = memo.sceneAgent;
    } else {
      final scene = s.name.toLowerCase();
      sceneAgent = s.agents
          .where((a) => a.alive && a.nameLower == scene)
          .firstOrNull;
    }
    if (sceneAgent == null) {
      _choreCameraMemo[s] = (
        live: live,
        sceneAgent: null,
        value: null,
        camera: null,
      );
      return null;
    }
    final value = propsOf(sceneAgent).get(_activeCameraKey);
    if (memo != null &&
        memo.live == live &&
        identical(memo.sceneAgent, sceneAgent) &&
        identical(memo.value, value)) {
      return memo.camera;
    }
    final name = cameraAgentName(value?.value);
    GameAgent? camera;
    if (name != null) {
      final lower = name.toLowerCase();
      camera = s.agents
          .where((a) => a.alive && a.isCamera && a.nameLower == lower)
          .firstOrNull;
    }
    _choreCameraMemo[s] = (
      live: live,
      sceneAgent: sceneAgent,
      value: value,
      camera: camera,
    );
    return camera;
  }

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
  void initAgent(GameAgent a) {
    propsOf(a);
    // "Runtime: Visible" from "Scene: Start Visibility" (0x4ec500), only
    // when the runtime set lacks it (0x4ec54c): a revisited or loaded
    // agent keeps its value, and its node follows it (INFERRED).
    final r = runtime.agentRuntimeSet(a.name, entry: a.data);
    final visible = r.get(symbolOfLua('Runtime: Visible'));
    if (visible == null) {
      r.put(symbolOfLua('Runtime: Visible'), PropValue('bool', !a.hidden));
      // The exe's agent starts visible (+0xb0 clear) and the setup flush
      // runs SetVisible (0x4edb90) with this value, so a scene agent that
      // starts hidden hides its scene too (0x4edc50 → 0x4941d0): logic.scene
      // ("Scene: Start Visibility" false) is hidden from its first
      // activation [ORACLE 2026-10-29, Ep106 recap: logic.scene hidden,
      // SceneGetBottomScene the recap copy]. Ours started with the agent
      // hidden and never told the scene, so a new game's first logic.scene
      // stayed visible and, activated before the recap copies, was the
      // bottom scene: their cutscenes' `adv_<scene>.scene` chore agents
      // bound to it and the "Active Camera" never reached the copy.
      if (a.hidden && a.nameLower == a.scene.nameLower) a.scene.hidden = true;
    } else {
      setVisible(a, visible.value != false);
    }
  }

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
  void setUpAgent(GameAgent a) {
    // Agent setup registers SetVisible as the "Runtime: Visible" key
    // callback (0x4ee612–0x4ee683).
    onKey(a, symbolOfLua('Runtime: Visible'), _agentKey(a, 0));
    // ... and the Location Info callback (0x4ebfa0): a write (a clip's or a
    // chore's persistent track, the dragon costume's attach to Reuben)
    // re-parents the node and sets its local transform ([_agentKey] 1).
    onKey(a, symbolOfLua('Scene: Location Info'), _agentKey(a, 1));
    // AgentModules_Setup (0x56e950): the module components, before the Lua
    // setup callbacks. Footsteps2 (0x805810, 0x56ea89) comes just before the
    // WalkAnimator; a Periodic, prepended to the list (newest first).
    final fs2 = runtime.props.resource('module_footsteps2.prop');
    if (fs2 != null && propsOf(a).isOrInherits(fs2)) {
      final f = Footsteps2(this, a);
      periodics.insert(0, snapFn(f.update, 'game.footsteps', [f]));
    }
    final wam = runtime.props.resource('module_walk_animator.prop');
    if (wam != null && propsOf(a).isOrInherits(wam)) {
      walkAnimators[a] ??= WalkAnimator(this, a);
      // SetAgent (0x6dfca0, right after the ctor at 0x6e0ca4): the idle/
      // face/eyes layers — each key's callback runs with the current
      // value, and again whenever it changes (Idle 0x6dd2d0, Idle Face
      // 0x6dd780, Eyes 0x6de120; the push-ups set Jesse's idle:
      // REPORT-montage-bugs bug 2). Every agent with a WalkAnimator has
      // them (0x6e0bd0 tests only that the props inherit the module: fire
      // and water flipbooks, torch flicker, the pig herd's group idle), in
      // the setup pass, so an idle chore finds the scene's later agents.
      final props = propsOf(a);
      // `Eye Look-At Properties` (0x6df620, registered at 0x6dfeeb before
      // the remap and fired with the others by 0x42c6a0): the agent's
      // procedural look-at targets (REPORT-lookat §1.1).
      final eyeProps = symbolOfLua('Eye Look-At Properties');
      _generateLookAtTargets(a, props.get(eyeProps));
      onKey(a, eyeProps, _agentKey(a, 2));
      // `Idle Agent Remap` (0x6dcde0) is registered before the base-layer
      // keys: a change re-fires them (0x6dcf5a); running layers stay
      // (0x6dd390), later plays take the new map.
      onKey(a, symbolOfLua('Idle Agent Remap'), _agentKey(a, 3));
      for (final (i, k) in Runtime.baseLayerKeys.indexed) {
        final crc = symbolOfLua(k);
        _syncBaseLayer(a, k, props.get(crc)?.value);
        onKey(a, crc, _agentKey(a, 4, i));
      }
    }
    final trig = runtime.props.resource('module_trigger.prop');
    if (trig != null && propsOf(a).isOrInherits(trig)) {
      triggers.add(Trigger(this, a));
    }
    final nav = runtime.props.resource('module_nav_cam.prop');
    final cam = runtime.props.resource('module_camera.prop');
    if (nav != null &&
        cam != null &&
        propsOf(a).isOrInherits(nav) &&
        propsOf(a).isOrInherits(cam)) {
      navCams[a] ??= NavCam(this, a);
    }
    style.setUpAgent(a);
    final text2 = runtime.props.resource('module_text2.prop');
    if (text2 != null && propsOf(a).isOrInherits(text2)) {
      texts[a] ??= AgentText(this, a);
    }
    // A scene agent's "Scene Time Scale" (Lua's SceneSetTimeScale) reaches
    // its scene at the property flush (0x494be0).
    if (a.nameLower == a.scene.nameLower) {
      _applySceneTimeScale(a);
      onKey(a, symbolOfLua('Scene Time Scale'), _agentKey(a, 5));
    }
    if (a.isCamera) {
      _cameraPush(a);
      onKey(a, _cameraPushKey, _agentKey(a, 6));
    }
    for (final fn in [...lua.agentSetupCallbacks]) {
      lua.sm.pcallMain(fn, [lua.agentTable(a)]);
    }
  }

  @override
  bool sceneExcluded(GameScene scene) {
    final lower = scene.name.toLowerCase();
    final agent = scene.agents
        .where((a) => a.alive && a.nameLower == lower)
        .firstOrNull;
    return agent != null &&
        propsOf(agent).get(symbolOfLua('Exclude From Save Games'))?.value ==
            true;
  }

  /// 0x497100 (research/2026-10-14/overlay-fade): a transient agent's, or an
  /// "Exclude From Save Games" scene's agent's, runtime props R lose their
  /// keys and key callbacks [EXE 0x49712a, 0x4971f6–0x497205, 0x49737b], so
  /// the agent re-created later starts from its scene data (ui_overlay's
  /// fade-out clears at a scene change). The transient props E die with the
  /// agent [EXE 0x4eca40]. R's third clear case (one own key, "Runtime:
  /// Visible" equal to "Scene: Start Visibility" with the parents already
  /// gone) can't hold here and is left out.
  @override
  void releaseRuntimeProps(GameAgent a, {required bool excluded}) {
    final e = runtime.agentTransientSet(a.name, entry: a.data);
    if (e.ownKeys.isNotEmpty) e.clearLocal();
    final transient =
        propsOf(a).get(symbolOfLua('Scene: Transient'))?.value == true;
    if (!excluded && !transient) return;
    final r = runtime.agentRuntimeSet(a.name, entry: a.data);
    r.clearKeyCallbacks();
    if (r.ownKeys.isNotEmpty) r.clearLocal();
  }

  @override
  void destroyAgent(GameAgent a) {
    // 0x6d74c0: out of every trigger's list, with no Exit; its own trigger
    // goes.
    triggers.removeWhere((t) => t.agent == a);
    // Agent destruction kills its controllers (0x95f260): the path's waiter
    // resumes; the Style's idles and callbacks go with it.
    pathMovers.remove(a)?.stop();
    style.agents.remove(a)?.dispose();
    runtime.engine.forgetAgent(a.name);
    runtime.world.forget(a.name);
    for (final (crc, fn) in a.keyCallbacks) {
      propsOf(a).removeKeyCallback(crc, fn);
    }
    a.keyCallbacks.clear();
    texts.remove(a);
    for (final t in triggers) {
      t.inside.remove(a);
    }
    // Each destroy callback is a new thread with the still-live table; the
    // agent's refs to them go with it, as does its ShaderOverride state (a
    // dead agent kept as a key elsewhere must not hold a Lua state's
    // functions past that state's close).
    final onDestroy = [...a.destroyCallbacks];
    a.destroyCallbacks.clear();
    for (final fn in onDestroy) {
      lua.sm.start(fn, [lua.agentTable(a)]);
    }
    _textureOverrides.remove(a);
    for (final h in a.baseLayers.values) {
      h.kill();
    }
    a.baseLayers.clear();
    // The agent's AnimationManager goes with it (0x95f260 → 0x95ebf0):
    // each controller in it is stopped (0x5fc310) and killed (0x5fd710).
    // Chore::Play put every playing chore's own controller there for each
    // of its agents, so a chore dies with any agent it plays on — a paused
    // one included (AspectRatio.lua's ui_menu_aspectRatio.chore on each
    // pause menu's ui_menuPause stayed for good, one more per pause). A
    // nested chore's controller isn't in any manager, so an agent only a
    // nested chore names ends nothing [ORACLE 2026-10-31]. Only
    // the chores that found this agent at their play: Ep101's petraStruggle
    // cutscene names ui_struggle agents the struggle's UI scene adds after
    // it, and closing that scene must not end the cutscene.
    for (final c in agentControllers(a.name, a, false)) {
      if (c.finished) continue;
      c.stop();
      c.kill();
    }
    // The WalkAnimator goes with its agent, and its forward controller
    // (0x95f260): left to step 20's alive test, the forward chore played
    // one more frame on an agent no scene holds (the Ep102 recap's scene
    // switch: Reuben's walkAlt chore as skeleton-less prop clips).
    walkAnimators.remove(a)?.dispose();
    lua.objects.cache.kill(a);
  }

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
