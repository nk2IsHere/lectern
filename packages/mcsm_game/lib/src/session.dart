// The game session: a slice, its runtime, the dialog manager, the scenes and
// the Lua state the game scripts run in, with LoadScript's reset (REPORT-engine
// Q5 "LoadScript", ScriptManager_Init 0x51bfd0).
import 'dart:convert';
import 'dart:math' as math;
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_snap/mcsm_snap.dart';

import 'package:mcsm_flow/mcsm_flow.dart' hide f32, hex64;
import 'package:mcsm_jobs/mcsm_jobs.dart';
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_look/mcsm_look.dart'
    show FinalAntiAliasing, TextFont, finalAntiAliasingFor;
import 'package:mcsm_lua_native/mcsm_lua_native.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:vector_math/vector_math.dart' show Quaternion, Vector3;

import 'api/agents.dart';
import 'api/boot.dart';
import 'preloader.dart';
import 'recording.dart' show HostChange;
import 'render_area.dart';
import 'season.dart';
import 'api/chores.dart';
import 'api/combat.dart';
import 'api/dialog.dart';
import 'api/engine_misc.dart';
import 'api/frame.dart';
import 'api/idle.dart';
import 'api/lifecycle.dart';
import 'api/event_log.dart';
import 'api/math.dart';
import 'api/misc.dart';
import 'api/properties.dart';
import 'api/resources.dart';
import 'api/pathing.dart';
import 'api/rest.dart';
import 'api/saveload.dart';
import 'api/selectable.dart';
import 'api/registry.dart';
import 'api/scenes.dart';
import 'api/subtitles.dart';
import 'api/threads.dart';
import 'api/transforms.dart';
import 'lua/objects.dart';
import 'lua/script_manager.dart';
import 'lua/slice_host.dart';
import 'dialogs.dart';
import 'event_log.dart';
import 'footsteps.dart';
import 'input.dart';
import 'math3d.dart' show Quat, Vec;
import 'input_dispatch.dart';
import 'nav_cam.dart';
import 'overlay.dart';
import 'pad.dart';
import 'path_mover.dart';
import 'resource_sets.dart';
import 'scenes.dart';
import 'style.dart';
import 'text2.dart';
import 'session_flow_host.dart';
import 'subtitles.dart';
import 'triggers.dart';
import 'walk_animator.dart';
import 'user_store.dart';
import 'walk_boxes.dart';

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

/// One Lua state with its engine side: rebuilt by every LoadScript reset.
class LuaContext {
  LuaContext(this.session) : generation = session.luaStates.length {
    bootObjects = luaWithBoot(_build).$2;
    session.luaStates.add(WeakReference(this));
  }

  /// The session's count of Lua states before this one. The first state
  /// (0) binds over stubs of every engine name; later ones stub only the
  /// names no state has bound ([EngineApi.registerAll]), so their boot
  /// objects differ from the first's (a snapshot's reader builds its states
  /// the same way).
  final int generation;

  void _build() {
    vm = LuaVm(
      profile: session.season.need(
        session.season.luaProfile,
        'the Lua exe profile',
      ),
      host: session.luaHost,
      compiler: const NativeLuaCompiler(),
      rng: session.rng,
    );
    sm = ScriptManager(
      vm,
      frameNumber: () => session.frame,
      flushCounter: () => session.runtime.props.counter,
      log: session.log,
    );
    objects =
        LuaObjects(vm, langText: (id) => session.slice.lineById(id)?.text ?? '')
          ..onBadValue = ((m) =>
              session.log('ScriptError: bad typed value: $m'))
          ..copyObject = _copyObject
          ..properties = _Properties(this)
          // A chore loads when the slice has it; animations are per
          // skeleton, so a named one is taken to load [INF].
          ..resourceLoads = ((file) =>
              !file.toLowerCase().endsWith('.chore') ||
              session.slice.chore(file) != null)
          ..embeddedSet = (value) => propSetTable(embeddedSet(value));
    api = EngineApi(
      vm,
      sm,
      log: session.log,
      calls: session.apiCalls,
      bound: session.apiBound,
    )..registerAll(session.engineNames);
    bindThreadApi(
      vm,
      sm,
      frameTime: () => session.dt,
      bind: api.bind,
      onFrameTime: (L) => session.onFrameTime?.call(L),
    );
    bindSceneApi(this);
    bindFrameApi(this);
    bindAgentApi(this);
    bindChoreApi(this);
    bindIdleApi(this);
    bindDialogApi(this);
    bindSubtitleApi(this);
    bindPropertyApi(this);
    bindResourceApi(this);
    bindMiscApi(this);
    bindBootApi(this);
    bindMathApi(vm, objects, bind: api.bind);
    bindTransformApi(this);
    bindLifecycleApi(this);
    bindRestApi(this);
    bindSelectableApi(this);
    bindPathingApi(this);
    bindCombatApi(this);
    bindEngineMiscApi(this);
    bindEventLogApi(this);
    bindSaveLoadApi(this);
    // ScriptManager_Init's five init chunks (0x51c9af–0x51ca0f).
    for (final chunk in _initChunks) {
      sm.pcallMain(
        vm.load(Uint8List.fromList(latin1.encode(chunk)), chunk),
        const [],
      );
    }
  }

  /// The Lua objects made while this state was built, in creation order (a
  /// snapshot names them so; the restore builds a state the same way).
  late final List<LuaObject> bootObjects;

  /// The idle-slot handles Lua was given, by slot (identity-stable, as its
  /// tables are; bindIdleApi).
  final idleSlotRefs = <int, IdleSlotRef>{};

  /// A snapshot of the state's engine side (the Lua heap is written through
  /// the references; the VM, script manager and object layer by theirs).
  void snapWrite(SnapWriter w) {
    w
      ..ref(vm)
      ..ref(sm)
      ..ref(objects)
      ..values(agentSetupCallbacks)
      ..iter(_controllers, w.ref)
      ..map(_setRefs, w.ref, w.ref)
      ..strs(_missingDlgs)
      ..map(idleSlotRefs, w.int_, w.ref);
  }

  void snapRead(SnapReader r) {
    void same(Object got, Object want, String what) {
      if (!identical(got, want)) throw SnapError('$what is not the fresh one');
    }

    same(r.ref<LuaVm>(), vm, 'the VM');
    same(r.ref<ScriptManager>(), sm, 'the script manager');
    same(r.ref<LuaObjects>(), objects, 'the object layer');
    r.listInto(agentSetupCallbacks, r.ref<Object>);
    r.setInto(_controllers, r.ref<Controller>);
    r.mapInto(_setRefs, r.ref<PropSet>, r.ref<HandleRef>);
    r.setInto(_missingDlgs, r.str);
    r.mapInto(idleSlotRefs, r.int_, r.ref<IdleSlotRef>);
  }

  final GameSession session;
  late final LuaVm vm;
  late final ScriptManager sm;
  late final LuaObjects objects;
  late final EngineApi api;

  /// `EngineAddOnAgentSetupCallback` refs, in registration order.
  final agentSetupCallbacks = <Object>[];

  final _controllers = <Controller>{};

  /// An agent's Lua table: `{__ScriptObject, mProps}`, no metatable.
  LuaTable agentTable(GameAgent a) =>
      // Made once per agent (its mProps with it); later calls only find it
      // (perf: S1's 24 agent-setup callbacks each ask for it).
      objects.cache.tableOf(a) ??
      objects.cache.push(
        a,
        fields: {'mProps': objects.handleTable(agentPropsRef(a.name))},
      );

  /// The agent's props handle (`agent.mProps`; one per set, which
  /// persists across scene closes).
  HandleRef agentPropsRef(String name) => setRef(session.agentProps(name));

  final _setRefs = Map<PropSet, HandleRef>.identity();

  /// A set's handle: the resource's for a `.prop` resource, else one owned
  /// ref per set (agents', runtime, scene and embedded sets).
  HandleRef setRef(PropSet set) {
    final name = set.name;
    if (name.endsWith('.prop') && !name.contains(':')) {
      return objects.handleRef(symbolOfLua(name), name);
    }
    return _setRefs[set] ??= HandleRef.owned(
      symbolOfLua('$name.prop'),
      '$name.prop',
      set,
    );
  }

  /// A set's handle table (identity-stable).
  LuaTable propSetTable(PropSet set) => objects.handleTable(setRef(set));

  /// A handle table's object copied as a typed value of [type]: a
  /// PropertySet's own keys and resource parents (0x519e18).
  Object? _copyObject(String type, Object? lua) {
    if (type != 'PropertySet' || lua is! LuaTable) return null;
    final set = toPropSet(lua);
    if (set == null) return null;
    return <String, Object?>{
      r'$type': 'PropertySet',
      'version': 2,
      'flags': 0,
      'parents': <Object?>[
        for (final p in set.parents)
          if (p.name.endsWith('.prop') && !p.name.contains(':'))
            {r'$handle': hex64(symbolOfLua(p.name)), 'file': p.name},
      ],
      'props': <Object?>[
        for (final k in set.ownKeys)
          {
            'key': {r'$sym': hex64(k)},
            'type': set.own(k)!.type,
            'value': set.own(k)!.value,
          },
      ],
    };
  }

  /// An embedded PropertySet value's set (identity-stable per value, and
  /// per session: [GameSession.embeddedSets] outlives the Lua state, as the
  /// exe's embedded set is one object. Per state, writes made in one state
  /// were gone in the next — the title step's DLC Installed flags,
  /// DLCStatus_Refresh's writes into prefs' DLC map elements, reverted on
  /// the first frame after the boot's LoadScript).
  PropSet embeddedSet(Map<Object?, Object?> value) =>
      session.embeddedSets[value] ??= () {
        final store = session.runtime.props;
        final set = store.detached('embedded');
        store.fill(set, value);
        final inherited = store.embeddedParent[value];
        if (inherited != null) {
          set.addParent(embeddedSet(inherited as Map<Object?, Object?>));
        }
        return set;
      }();

  /// `LuaToHandle<PropertySet>` (0x6f9a00): a handle table (no type check),
  /// a resource name with `.prop` set when it has no extension, or a Symbol
  /// by CRC; agents and anything else are no set.
  PropSet? toPropSet(Object? v) {
    final o = objects.cache.objectOf(v);
    if (o is HandleRef) {
      if (o.owner case final PropSet p) return p;
      final f = o.file ?? session.fileOfCrc(o.crc);
      return f == null ? null : session.runtime.props.resource(f);
    }
    if (objects.symbols.isSymbol(v)) {
      final f = session.fileOfCrc(objects.symbols.luaToSymbol(v));
      return f == null ? null : session.runtime.props.resource(f);
    }
    final name = v is String
        ? v
        : v is double
        ? numberToString(v, vm.profile)
        : null;
    if (name == null) return null;
    // A dot in the last path segment (no list per call; perf).
    final dotInLast = name.indexOf('.', name.lastIndexOf('/') + 1) >= 0;
    return session.runtime.props.resource(dotInLast ? name : '$name.prop');
  }

  /// `PropHandle_SetKeyFromLua`: an existing key (here or in a parent) takes
  /// [value] converted to its type as a local override; nil, a missing key
  /// or a failed conversion writes nothing.
  void writeProp(PropSet set, int key, Object? value) {
    final cur = set.get(key);
    if (cur == null || value == null) return;
    final (ok, v) = objects.toTyped(cur.type, value);
    if (ok) set.set(key, v);
  }

  /// The agent's runtime props handle (`AgentGetRuntimeProperties`).
  HandleRef runtimePropsRef(String name) =>
      setRef(session.runtime.agentRuntimeSet(name));

  /// A controller's Lua table (cached until the controller dies).
  LuaTable controllerTable(Controller c) {
    _controllers.add(c);
    return objects.cache.push(c, meta: objects.scriptObjectMeta);
  }

  /// `LuaToScriptObject` as a PlaybackController; null when missing or dead.
  Controller? toController(Object? v) {
    final o = objects.cache.objectOf(v);
    return o is Controller ? o : null;
  }

  /// The end of UpdateAll: finished, inactive controllers are deleted; their
  /// tables read as missing.
  void reapControllers() {
    for (final c in [..._controllers]) {
      if (c.finished && !c.active) {
        _controllers.remove(c);
        objects.cache.kill(c);
      }
    }
  }

  /// `LuaToHandle<Dlg>`: a handle table, or a name with `.dlog` set.
  FlowDoc? dlgOf(Object? v) {
    final h = objects.handleOf(v);
    if (h != null) {
      return session.dialogs.byCrc(h.crc) ?? _missingDlg(h.file);
    }
    final name = v is String
        ? v
        : v is double
        ? numberToString(v, vm.profile)
        : null;
    if (name == null) return null;
    final file = name.toLowerCase().endsWith('.dlog') ? name : '$name.dlog';
    return session.dialogs.byName(file) ?? _missingDlg(file);
  }

  // A dialog the scripts name that the slice lacks, logged once each: a
  // slicer gap (the install has every dialog the shipped scripts run;
  // Credits.lua's "ui_credits" .. episodeNumber went unsliced until
  // fix-ep108). episode_check counts these lines as broken.
  final _missingDlgs = <String>{};
  FlowDoc? _missingDlg(String? file) {
    if (file != null &&
        file.isNotEmpty &&
        _missingDlgs.add(file.toLowerCase())) {
      session.log('DlgRun: dialog $file not in the slice');
    }
    return null;
  }

  /// 0x517d50: a string or number (`dlg_id: N`, a GUID, a name), or a
  /// Symbol.
  DlgStart? dlgStartOf(Object? v) {
    if (objects.symbols.isSymbol(v)) {
      return DlgStartName(objects.symbols.luaToSymbol(v));
    }
    final t = v is String
        ? v
        : v is double
        ? numberToString(v, vm.profile)
        : null;
    return t == null ? null : DlgStart.parse(t);
  }

  /// The scene's Handle table.
  LuaTable sceneTable(GameScene s) =>
      objects.handleTable(objects.handleRef(symbolOfLua(s.name), s.name));

  /// `LuaToAgent`: an agent table (live) or a name (`Agent::Find`).
  GameAgent? toAgent(Object? v) {
    if (v is String) return session.scenes.findAgent(v);
    if (v is double) {
      return session.scenes.findAgent(numberToString(v, vm.profile));
    }
    final o = objects.cache.objectOf(v);
    return o is GameAgent && o.alive ? o : null;
  }

  /// `LuaToScene`: a name (`.scene` set), a scene handle, or an agent's
  /// scene.
  GameScene? toScene(Object? v) {
    if (v is String) return session.scenes.scene(v);
    final o = objects.cache.objectOf(v);
    if (o is GameAgent) return o.alive ? o.scene : null;
    if (o is HandleRef && o.file != null && o.ext == 'scene') {
      return session.scenes.scene(o.file!);
    }
    return null;
  }

  /// `RunScriptFile` (0x514810): the script on the main state (a pcall);
  /// then a global `OnSetupAgent` joins the agent-setup callbacks and
  /// `ttSetErrorOnGlobalCreation()` runs. False when the script isn't there
  /// or doesn't load.
  bool runFile(String name) {
    final bytes = session.luaHost.readResource(name);
    if (bytes == null) {
      session.log('ScriptError: $name not found');
      return false;
    }
    final LuaClosure fn;
    try {
      fn = vm.load(bytes, name);
    } on LuaLoadError catch (e) {
      session.log('ScriptError: $e');
      return false;
    }
    var ok = true;
    try {
      vm.call(fn, const []);
    } on LuaError catch (e) {
      session.log('ScriptError: ${e.message}');
      ok = false;
    }
    // A script that ran to the end is the current one ([0xd89518],
    // 0x5149aa): SaveGame stores it, LoadGame runs it again.
    if (ok) session.currentScript = name;
    final setup = vm.globals.get('OnSetupAgent');
    if (setup is LuaFunction) agentSetupCallbacks.add(setup);
    final strict = vm.globals.get('ttSetErrorOnGlobalCreation');
    if (strict is LuaFunction) sm.pcallMain(strict, const []);
    return true;
  }
}

/// PropertySet handle tables over the store: an agent's props, or a `.prop`
/// resource.
class _Properties implements PropertyBinding {
  _Properties(this.ctx);
  final LuaContext ctx;

  PropSet? _set(HandleRef h) => switch (h.owner) {
    final PropSet s => s,
    _ => h.file == null ? null : ctx.session.runtime.props.resource(h.file!),
  };

  @override
  Object? get(HandleRef set, Object? key) {
    final v = _set(set)?.get(ctx.objects.symbols.luaToSymbol(key));
    return v == null ? null : ctx.objects.pushTyped(v.type, v.value);
  }

  @override
  void set(HandleRef set, Object? key, Object? value) {
    final s = _set(set);
    if (s != null) {
      ctx.writeProp(s, ctx.objects.symbols.luaToSymbol(key), value);
    }
  }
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

  /// The slice's walk boxes named [name] (`json/wbox/<name>.json`), loaded
  /// once; null when missing or unreadable.
  WalkBoxes? walkBoxesNamed(String name) =>
      _walkBoxes.putIfAbsent(name.toLowerCase(), () {
        final files = _wboxFiles ??= {
          for (final f
              in Directory('${slice.root}/json/wbox').existsSync()
                  ? Directory(
                      '${slice.root}/json/wbox',
                    ).listSync().whereType<File>()
                  : const <File>[])
            f.uri.pathSegments.last.toLowerCase(): f,
        };
        final f = files['${name.toLowerCase()}.json'];
        if (f == null) {
          // The Lua or a prop names boxes the slice lacks: pathing and
          // direct control get none (PosOnWalkBoxes → (0,0,0)).
          runtime.log.add(runtime.time, 'warning', {
            'what': 'walk boxes $name not in the slice',
          });
          return null;
        }
        try {
          return WalkBoxes.load(
            (jsonDecode(f.readAsStringSync()) as Map)['root'] as Map,
          );
        } on Object catch (e) {
          log('ScriptError: $name: unreadable walk boxes: $e');
          return null;
        }
      });

  /// A Handle value's file name (null for none).
  static String? handleFile(Object? v) => _handleFile(v);

  static String? _handleFile(Object? v) => switch (v) {
    {'file': final String f} when f.isNotEmpty => f,
    final String f when f.isNotEmpty => f,
    _ => null,
  };

  /// The scene's walk boxes: its scene agent's "Walk Boxes" handle
  /// (scene+0x134, set by that key's callback).
  WalkBoxes? sceneWalkBoxes(GameScene sc) {
    final name = _handleFile(
      agentProps(sc.name).get(symbolOfLua('Walk Boxes'))?.value,
    );
    return name == null ? null : walkBoxesNamed(name);
  }

  /// The walk boxes [a] paths on (0x724ae0): its "Walk Animator - Walk
  /// Boxes" if that loads, else its scene's.
  String? walkBoxesNameOf(GameAgent a) {
    final own = _handleFile(
      propsOf(a).get(symbolOfLua('Walk Animator - Walk Boxes'))?.value,
    );
    if (own != null && walkBoxesNamed(own) != null) return own;
    final scene = _handleFile(
      agentProps(a.scene.name).get(symbolOfLua('Walk Boxes'))?.value,
    );
    return scene != null && walkBoxesNamed(scene) != null ? scene : null;
  }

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

  /// The trigger update (0x6d83a0, frame step 18, after the NavCams).
  void updateTriggers() {
    placeStamp++;
    for (final t in [...triggers]) {
      if (t.agent.alive) t.update();
    }
  }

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

  /// The slice's fonts by file (`fonts/<stem>.json`), null when missing.
  TextFont? fontOf(String file) => _fonts.putIfAbsent(file.toLowerCase(), () {
    final dot = file.lastIndexOf('.');
    final stem = dot < 0 ? file : file.substring(0, dot);
    final f = File('${slice.root}/fonts/$stem.json');
    if (!f.existsSync()) return null;
    return TextFont.fromJson(
      jsonDecode(f.readAsStringSync()) as Map<String, Object?>,
    );
  });
  final _fonts = <String, TextFont?>{};

  /// A slice texture's size in texels (`textures/<stem>.json`), null when
  /// missing: Text2's inline images take it.
  (double, double)? textureSize(String file) =>
      _textureSizes.putIfAbsent(file.toLowerCase(), () {
        final dot = file.lastIndexOf('.');
        final stem = dot < 0 ? file : file.substring(0, dot);
        final f = File('${slice.root}/textures/$stem.json');
        if (!f.existsSync()) return null;
        final j = jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
        return (
          (j['width'] as num? ?? 0).toDouble(),
          (j['height'] as num? ?? 0).toDouble(),
        );
      });
  final _textureSizes = <String, (double, double)?>{};

  /// The Style component of each styled agent (REPORT-style).
  StyleSystem get style => snapStyle ??= StyleSystem(this);

  /// [style] once made.
  StyleSystem? snapStyle;

  /// NavCam::UpdateAll (0x815a70, frame step 18): an active NavCam (the
  /// scene camera, or "Always Active") updates; an inactive one pauses and,
  /// with "Reset on Activate", snaps when it next updates.
  void updateNavCams() {
    for (final nc in [...navCams.values]) {
      final a = nc.agent;
      if (!a.alive) {
        navCams.remove(a);
        continue;
      }
      if (!a.isCamera) continue;
      if (!nc.alwaysActive && a.scene.camera != a) {
        nc.controller?.pause();
        if (nc.resetOnActivate) nc.reset = true;
        continue;
      }
      nc.update(dt);
      nc.reset = false;
    }
  }

  WalkBoxes? walkBoxesOf(GameAgent a) {
    final n = walkBoxesNameOf(a);
    return n == null ? null : walkBoxesNamed(n);
  }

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

  /// The preloader's dialog lookahead: every instance whose leaf node
  /// changed since the last frame walks the branches ahead of it.
  void _lookAhead(Preloader p) {
    if (_lookedAt.isNotEmpty) {
      final live = dlg.instanceIds.toSet();
      for (final id in [..._lookedAt.keys]) {
        if (live.contains(id)) continue;
        _lookedAt.remove(id);
        p.endLookAhead(id);
      }
    }
    for (final id in dlg.instanceIds) {
      final node = dlg.currentNode(id);
      final doc = dlg.currentDialog(id);
      if (node == null || doc == null) continue;
      if (identical(_lookedAt[id], node)) continue;
      _lookedAt[id] = node;
      p.lookAhead(id, doc, node);
    }
  }

  /// Each finished job of the preload pool (the player's profiler).
  void Function(JobStats stats)? onJobStats;

  /// The session is going: the pool closes (queued jobs fail, running ones
  /// are dropped when they finish) and the slice stops preloading.
  void stopPreloading() {
    slice.jobs?.close();
    slice
      ..jobs = null
      ..onPrefetched = null;
    preloader = null;
  }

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

  /// The store's own resources (bundles, created files) in [location]
  /// (lower-case, e.g. `<user>`), else all; a bundle with no location is a
  /// `<User>` file, a sub-bundle lives in its parent.
  Iterable<String> storeNames([String? location]) sync* {
    final nested = {for (final k in bundleChildren.values) ...k};
    for (final n in {...bundles.keys, ...createdResources}) {
      if (nested.contains(n)) continue;
      final loc =
          resourceLocations[n] ?? (n.endsWith('.bundle') ? '<user>' : null);
      if (location != null && loc != location) continue;
      yield fileOfCrc(symbolOfLua(n)) ?? n;
    }
  }

  /// Makes [file], put at [address], findable by Symbol, with its location.
  void registerResource(String file, String address) {
    _files[symbolOfLua(file)] = file;
    registeredFiles.add(file);
    final loc = RegExp(r'^logical:(<[^>]*>)').firstMatch(address)?[1];
    if (loc != null) resourceLocations[file.toLowerCase()] = loc.toLowerCase();
  }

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

  /// The name of the chore [file] plays: its master cut's (an embedded
  /// chore, [SliceIndex.masterCutOwner]) when it has one, else [file].
  String masterCutName(String file) {
    final d = slice.chore(file);
    if (d == null) return file;
    final cut = d.masterCut.$1;
    return !identical(cut, d) && cut.name.startsWith('(') ? cut.name : file;
  }

  /// Controllers started by `PlayAnimation`, advanced with the others.
  final animations = <Controller>[];

  /// `PlayAnimation` (0x77a8c0): a fresh controller of [anm]'s length on
  /// [a]'s AnimationManager — the skeleton's clip, else the prop clip; null
  /// when the slice has neither. The clip poses the agent (a clip layer).
  Controller? playAnimation(
    GameAgent a,
    String anm, {
    required int priority,
    required bool loop,
  }) {
    final name = anm.contains('.') ? anm : '$anm.anm';
    final skl = a.data.skeleton;
    final clip =
        (skl == null
            ? null
            : slice.clip(skl.replaceAll(RegExp(r'\.[^.]*$'), ''), name)) ??
        slice.propClip(name);
    if (clip == null) return null;
    final c = Controller(length: clip.length, priority: priority, looping: loop)
      ..play();
    animations.add(c);
    // Into the agent's own AnimationManager (0x61f790 on agent+0x50), linked
    // with the Mover (0x95fae0, flags −1), as a base layer is: the clip
    // poses the agent (it only ran a clock: QuickTimeEvent_UI's paused
    // arrow curve stayed straight).
    runtime.engine.playClip(a.name, name, c, mover: true);
    return c;
  }

  /// `ChorePlay`: the chore's controller (fresh), or null when the slice
  /// doesn't have it.
  final _missingChores = <String>{};

  Controller? playChore(
    String file, {
    required int priority,
    Map<String, String> remap = const {},
  }) {
    // A master cut (ControllerGetChore's answer, GameDialog's cross-fade
    // clone) plays itself, which is what its file plays (0x6ec000: a cut's
    // master cut is the cut), so it plays as its file.
    file = slice.masterCutOwner(file) ?? file;
    if (slice.chore(file) == null) {
      // Named once: a chore Lua builds by name that the slice lacks played
      // nothing in silence (Ep104's crafting slot chores, built by
      // string.format, until the 2026-10-24 reslice).
      if (_missingChores.add(file.toLowerCase())) {
        runtime.log.add(runtime.time, 'warning', {
          'what': 'chore $file not in the slice',
        });
      }
      return null;
    }
    final c = runtime
        .playChore(file, priority: priority, remap: remap)
        .controller;
    choreOf[c] = file;
    return c;
  }

  /// Each scene's camera as of its last change (to see chore switches).
  final _lastCamera = <GameScene, GameAgent?>{};

  /// The camera each scene's change callbacks were last run with (by
  /// [cameraChanged] or a "Chore" layer add's [_cameraCallbacks]).
  final _lastCalledCamera = <GameScene, GameAgent?>{};

  /// The scene's "Chore" camera layer (REPORT-property-restore Q7): pushed
  /// by each playing chore that has the scene agent (`ChoreAgentInst::Init`
  /// 0x7df780 → 0x49b2e0, refcounted) and popped at its end (0x7de9d0 →
  /// 0x49b5c0); it sits in front of the Lua camera layer.
  bool choreLayer(GameScene s) {
    // Cached until a chore starts or stops (the chores' data is fixed).
    final e = runtime.engine;
    final hit = _choreLayers[s];
    if (hit != null && identical(hit.$1, e) && hit.$2 == e.playingVersion) {
      return hit.$3;
    }
    final scene = s.name.toLowerCase();
    // The chore agent instanced on the scene agent pushes the layer, also
    // when it names another scene: CreateAgents binds an unknown
    // `<name>.scene` to the bottom scene's agent (0x7dd88c), e.g. Ep102's
    // magnusVillage/magnusCourtyard netherAxel chores played in
    // adv_theNetherTransition, which name `adv_magnusCourtyard.scene`.
    final on = e.playing.any(
      (i) =>
          i.data.hasAgentNamed(scene, maxDepth: 8) || _bindsAgent(i, scene, 0),
    );
    _choreLayers[s] = (e, e.playingVersion, on);
    return on;
  }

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

  /// 0x960164–0x96026f: R's Location Info := R's attachment with the
  /// agent's node-local transform. The attachment is R's own (with its
  /// scene-props parent: 0x4d6b80 on agent +0xac), not the shown value: an
  /// attach another playing chore holds in E isn't kept, though the node's
  /// local transform is relative to it then [ORACLE 2026-10-30, Wine oracle:
  /// Ep106 CreepyMansionInterior, cam_cutscene; the port took E's attach to
  /// Jesse into R and the dialog shots' absolute camera keys played
  /// relative to Jesse for the rest of the scene].
  void _captureLocation(String name) {
    final a = scenes.findAgent(name);
    if (a == null || !a.alive) return;
    propsOf(a); // R's parents (the scene props) are set up with X
    final r = runtime.agentRuntimeSet(a.name, entry: a.data);
    final cur = r.get(_locationKeyCrc)?.value;
    final p = a.localPos, q = a.localQuat;
    r.setLocal(_locationKeyCrc, 'LocationInfo', {
      r'$type': 'LocationInfo',
      'mAttachmentAgent': cur is Map ? cur['mAttachmentAgent'] ?? '' : '',
      'mAttachmentNode': cur is Map
          ? cur['mAttachmentNode'] ?? {r'$sym': '0000000000000000'}
          : {r'$sym': '0000000000000000'},
      'mInitialLocalTransform': {
        r'$type': 'Transform',
        'mRot': [q.x, q.y, q.z, q.w],
        'mTrans': [p.x, p.y, p.z],
      },
    });
  }

  static final _locationKeyCrc = symbolOfLua('Scene: Location Info');
  static final _locationKeyHex = hex64(_locationKeyCrc);

  /// The controllers in the agent [name]'s AnimationManager. `Chore::Play`
  /// adds the chore's own (root) controller to each agent of the chore it
  /// plays (the master cut), a resource-less agent's too [ORACLE
  /// 2026-10-27, AgentGetControllers]; nested chores' controllers are not
  /// added, and the clips played on the agent by their own controllers
  /// (PlayAnimation, a WalkAnimator's forward clip, an animation base
  /// layer) are [ORACLE 2026-10-31, Wine oracle: Ep106 swamp freerun and
  /// Ep101 treehouse montage — Jesse, the rig group, the camera and the
  /// zombies list the freerun's one controller and no nested chore's; the
  /// −549 forward clips, controllers with no chore, are there]. Ours: the
  /// playing root chores with an agent instance on [name], in play order,
  /// then its clips [INFERRED order; the exe's is a std::set's]. With
  /// [agent], only the chores that found that agent when they were played:
  /// CreateAgents binds the agents that exist then (0x7df780), so an agent
  /// made later under a chore agent's name (a UI scene a struggle adds
  /// during its cutscene) has no controller of that chore in its manager.
  /// [clips]: false leaves the clips out (they go by agent name only, and
  /// an agent's destruction ends its base layers and WalkAnimator itself).
  List<Controller> agentControllers(
    String name, [
    GameAgent? agent,
    bool clips = true,
  ]) {
    final lower = name.toLowerCase();
    final out = <Controller>[];
    for (final i in runtime.engine.playing) {
      if (i.agents.any((ai) => ai.sceneAgent.toLowerCase() == lower) &&
          (agent == null ||
              (_playedOn[i.controller]?.any((b) => identical(b, agent)) ??
                  true))) {
        out.add(i.controller);
      }
    }
    if (clips) {
      for (final l in runtime.engine.clipLayers) {
        if (l.agent.toLowerCase() == lower) out.add(l.controller);
      }
    }
    return out;
  }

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

  /// After the chores' values land (flush #5): a scene whose camera changed
  /// without a layer call (a chore camera cut) runs its change callbacks.
  void _checkCameras() {
    for (final sc in [...scenes.active]) {
      _checkLayerPop(sc);
      final cam = sc.camera;
      final seen = _lastCamera.containsKey(sc);
      if (!seen && cam == null) continue;
      if (seen && identical(cam, _lastCamera[sc])) {
        // The scene's "Active Camera" key callbacks run on every change of
        // the value (0x49b52c–0x49b583), so a camera the change callbacks
        // last heard about from a layer add at a chore's play (the killed
        // chore's key gone from E, the new one's E key still R's) is
        // followed by the callbacks for the camera the chore's first value
        // brings back, though the drawn camera is the same as before
        // [ORACLE 2026-10-30, Wine oracle: Ep105 cs_theInn_16 killed and
        // cs_theInn_17 played, the lens is applied and the FOV is 28.558
        // five frames later].
        final called = _lastCalledCamera[sc];
        if (cam != null &&
            _lastCalledCamera.containsKey(sc) &&
            !identical(cam, called)) {
          _cameraCallbacks(sc);
        }
        continue;
      }
      cameraChanged(sc);
    }
  }

  /// A popped "Chore" layer that held the current camera: the render of
  /// this frame is skipped (0x49b7c3: the skip counter = max(1, …)). The
  /// pop comes with the chore's +0x90 removal, so a chore killed late in
  /// the frame (a dialog node ending its move chore at step 19) skips the
  /// same frame's render: [_checkLayerPops] runs again before the draw.
  void _checkLayerPop(GameScene sc) {
    final held = _layerHeld[sc] ?? false;
    final chore = choreCamera(sc);
    if (held && chore == null && !choreLayer(sc)) holdRender(1);
    _layerHeld[sc] = chore != null;
  }

  /// [_checkLayerPop] for every active scene, after the frame's late steps.
  void _checkLayerPops() {
    for (final sc in [...scenes.active]) {
      _checkLayerPop(sc);
    }
  }

  /// `Scene_OnCameraChanged` (0x49adb0): the cache is recomputed; with a
  /// camera, the scene's change callbacks run as main pcalls with its name
  /// (resolved at fire time; empty names skipped).
  /// The scene's camera-change callbacks with its current camera (the
  /// "Active Camera" key callbacks a "Chore" layer add fires).
  void _cameraCallbacks(GameScene scene) {
    scene.clearCameraCache();
    final cam = scene.camera;
    if (cam == null) return;
    _lastCalledCamera[scene] = cam;
    for (final name in [...scene.cameraCallbacks]) {
      if (name.isEmpty) continue;
      final fn = lua.vm.globals.get(name);
      if (fn is LuaFunction) lua.sm.pcallMain(fn, [luaString(cam.name)]);
    }
  }

  void cameraChanged(GameScene scene) {
    scene.clearCameraCache();
    final cam = scene.camera;
    _lastCamera[scene] = cam;
    if (cam != null) _lastCalledCamera[scene] = cam;
    // The event log's camera: what the game scene renders.
    if (cam != null &&
        scene.name.toLowerCase() == slice.sceneName?.toLowerCase()) {
      runtime.log.add(runtime.time, 'camera', {'name': cam.name});
    }
    if (cam == null) return;
    for (final name in [...scene.cameraCallbacks]) {
      if (name.isEmpty) continue;
      final fn = lua.vm.globals.get(name);
      if (fn is LuaFunction) lua.sm.pcallMain(fn, [luaString(cam.name)]);
    }
  }

  /// Resource files the slice has, by Symbol (props, scenes, dialogs, chores
  /// and scripts), plus those `Create` made.
  Map<int, String> get _files => _filesMade ??= () {
    final m = <int, String>{};
    void dir(String d, String suffix, [String ext = '']) {
      final f = Directory('${slice.root}/$d');
      if (!f.existsSync()) return;
      for (final e in f.listSync().whereType<File>()) {
        final n = e.uri.pathSegments.last;
        if (!n.endsWith(suffix)) continue;
        final name = n.substring(0, n.length - suffix.length) + ext;
        m[symbolOfLua(name)] = name;
      }
    }

    dir('json/prop', '.json');
    dir('json/chore', '.json');
    dir('json/wbox', '.json');
    dir('flows', '.flow.json', '.dlog');
    dir('scripts', '.luac', '.lua');
    dir('scripts', '.lua', '.lua');
    for (final sc in scenes.scenes) {
      m[symbolOfLua(sc.name)] = sc.name;
    }
    return m;
  }();
  Map<int, String>? _filesMade;

  /// The files [registerResource] added, in order (snapshots).
  final registeredFiles = <String>[];

  /// The file a resource Symbol names, or null.
  String? fileOfCrc(int crc) => _files[crc];

  /// Resources `Create` made that aren't property sets (bundles), by
  /// lower-case name.
  final createdResources = <String>{};

  /// `Create(path)`: a new empty resource at the path's file name; false
  /// when it exists.
  bool createResource(String path) {
    final file = resourceFileOf(path);
    if (resourceName(file) != null) return false;
    final lower = file.toLowerCase();
    if (lower.endsWith('.prop')) {
      runtime.props.create(file);
    } else if (lower.endsWith('.bundle')) {
      bundles.putIfAbsent(lower, () => {});
    } else {
      createdResources.add(lower);
    }
    registerResource(file, path);
    return true;
  }

  /// A loadable resource's stored file name (with extension), or null:
  /// scenes, `.prop` sets, chores and scripts the slice has.
  String? resourceName(String address) {
    // An address names its file last (`logical:<User>/x.bundle`,
    // `ttcache://x.prop`).
    final name = resourceFileOf(address);
    final lower = name.toLowerCase();
    if (createdResources.contains(lower) || bundles.containsKey(lower)) {
      return name;
    }
    if (lower.endsWith('.scene')) return scenes.sceneExact(name)?.name;
    if (lower.endsWith('.prop')) {
      return runtime.props.resource(name) == null ? null : name;
    }
    if (lower.endsWith('.chore')) {
      // A master cut is embedded: no name of its own [ORACLE 2026-10-31].
      if (slice.masterCutOwner(name) != null) return null;
      return slice.chore(name) == null ? null : name;
    }
    if (lower.endsWith('.dlog')) return dialogs.byName(name)?.dlog;
    // The shipped choice logs (estores/); user stores are created ones.
    if (lower.endsWith('.estore')) {
      return events.store(name) == null ? null : name;
    }
    if (lower.endsWith('.wbox')) {
      return walkBoxesNamed(name) == null ? null : name;
    }
    if (lower.endsWith('.lua')) {
      return luaHost.readResource(name) == null ? null : name;
    }
    // Any other file the slice holds: a skeleton, mesh, texture or clip
    // named by a property handle. ResourceGetName (0x744440) loads the
    // handle's object and returns its name; Mouth.lua builds its mouth keys
    // from the "Skeleton File" handle's name, MeshRandomizer.lua and
    // BlockBuilding.lua read "D3D Mesh List" names, Crafting.lua a texture's.
    return slice.fileNamed(name);
  }

  LuaContext _newLua() {
    final ctx = LuaContext(this);
    onNewLua?.call(ctx);
    return ctx;
  }

  /// Every Lua state this session made, held weakly: a snapshot writes the
  /// objects of an older one something still holds (an input map's cached
  /// handler from the state a reset closed), and its reader makes that
  /// state again.
  final luaStates = <WeakReference<LuaContext>>[];

  void _step(String p) {
    phase = p;
    onPhase?.call(p);
  }

  /// One frame (0x655f90; REPORT-engine Q1). [step] replaces the frame's
  /// dt.
  void tick([double? step]) {
    if (step != null) dt = step;
    onTick?.call(dt);
    // Last frame's footsteps went to the sound system after that frame.
    runtime.footsteps.clear();
    runtime.luaSounds.clear();
    frame++;
    // Past the boot frames, a synchronous load is a hitch (a frame waited).
    if (frame == 3) slice.warm = true;
    clock = f32(clock + dt);
    if (dt > 0) {
      _frameTimes.add(dt);
      if (_frameTimes.length > 64) _frameTimes.removeAt(0);
    }
    _step('controllers');
    runtime.advanceControllers(dt);
    if (dt > 0) {
      for (final c in [...animations]) {
        c.advance(dt);
        if (c.finished) animations.remove(c);
      }
      lua.reapControllers();
    }
    if (dt <= 0) {
      phase = '';
      return;
    }
    _step('flush1');
    flush();
    if (godMode || _godWasOn) _applyGodMode();
    _step('input');
    dispatchInput(this);
    _step('flush2');
    flush();
    _step('scenes');
    scenes.process(dt);
    _step('agentSetup');
    // Step 9's 0x4ee940 (0x6561d0): agents still queued, i.e. made while
    // the last queued agent of an activation's pass was set up; returns at
    // once on an empty queue (agents made outside a pass are set up inside
    // AgentCreate).
    scenes.runSetup();
    _step('saveLoad');
    _processResetGame();
    _step('scripts');
    scriptManagerStep();
    _step('flush3');
    flush();
    _step('flush4');
    flush();
    _step('chores');
    runtime.updateChoreValues();
    _step('apply');
    runtime.applyChoreProperties(order: _creationRank);
    _applyChoreTextures();
    _step('flush5');
    flush();
    _checkCameras();
    _step('navcams');
    updateNavCams();
    // Mover::UpdateAll (0x7dba80) between the NavCams and the triggers:
    // the nodes hold this frame's chore placement for everything after
    // (triggers, dialogs, WalkAnimators, EnginePostUpdate's cut detector).
    _step('movers');
    runtime.updateMovers(dt: dt);
    // The skeleton poses (and the look-ats in them) as the exe's lazy
    // SkeletonInstance update mixes them at their first use in the frame,
    // which comes after the Movers: the Footsteps2 periodic's foot nodes
    // (step 19) for walking characters, else the render.
    runtime.updatePoses();
    _step('triggers');
    updateTriggers();
    _step('periodics');
    for (final p in [...periodics]) {
      if (!p()) periodics.remove(p);
    }
    subtitles.update();
    // PathMovers (Periodics, step 19), ahead of the DlgManager.
    for (final pm in [...pathMovers.values]) {
      if (!pm.agent.alive) {
        pathMovers.remove(pm.agent)?.stop();
        continue;
      }
      pm.update(dt);
    }
    dlg.update();
    if (preloader case final p?) _lookAhead(p);
    runtime.idle.step(dt);
    // WalkAnimator::UpdateAll (step 20, 0x6dc1c0).
    for (final wa in [...walkAnimators.values]) {
      if (!wa.agent.alive) {
        walkAnimators.remove(wa.agent)?.dispose();
        continue;
      }
      wa.update(dt);
    }
    _step('postUpdate');
    if (postUpdate) {
      final fn = lua.vm.globals.get('EnginePostUpdate');
      if (fn is LuaFunction) lua.sm.pcallMain(fn, const []);
    }
    _step('flush6');
    flush();
    _step('render');
    runtime.finishWorld();
    // The layout of drawn texts resolves pending dialog text (0x9bc0e0;
    // the per-frame caller is INFERRED): shown agents of shown UI scenes.
    for (final t in [...texts.values]) {
      final a = t.agent;
      if (t.dirty &&
          a.alive &&
          !a.hidden &&
          !a.scene.hidden &&
          a.scene.active) {
        t.resolve();
      }
    }
    // Chores the late steps ended (DlgManager, Periodics) pop their layer
    // before this frame's draw.
    _checkLayerPops();
    rendered = !renderHeld;
    if (renderDelay > 0) renderDelay--;
    if (renderDelayTime > 0) {
      renderDelayTime = renderDelayTime > dt ? renderDelayTime - dt : 0;
    }
    phase = '';
  }

  /// The chores' texture-instance values onto the agents' texture
  /// instances, as the render object's update 0x6a7c00 does in the same
  /// AnimationManager pass (0x95f49c, 0x96066b): a texture value (kind
  /// 0x16, slot +0x34) mixed at weight ≥ 0.5 (0x6af7c0) that names a
  /// texture other than the instance's current one loads it by name and
  /// swaps it in (0x6a8298–0x6a8387: 0x536150, 0x6a0870, the swap
  /// ShaderOverrideTexture and `<stem> - Texture` end in); a visibility
  /// value (0x17, +0x38) at weight ≥ 0.5 sets the hidden byte +0x24 to its
  /// negation (0x6a83e7–0x6a8441). Nothing restores them when the chore
  /// ends (a mix of weight 0 leaves the instance as it is): PAMA's screen
  /// keeps its last face. Ep107/108 PAMA's faces, the account-linking
  /// pointer.
  void _applyChoreTextures() {
    final values = runtime.engine.textureValues;
    if (values.isEmpty) return;
    values.forEach((agent, list) {
      final a = scenes.findAgent(agent);
      if (a == null || !a.alive) return;
      for (final v in list) {
        if (!(v.coverage >= 0.5)) continue;
        switch (v.kind) {
          case textureKindTexture:
            final to = v.value;
            if (to is! String || to.isEmpty) continue;
            final t = textureOverrides(a);
            final want = TextureOverrides.stemOf(to);
            if (t.textureFor(v.texture).toLowerCase() == want.toLowerCase()) {
              continue;
            }
            t.override(v.texture, to);
            textureOverrideVersion++;
          case textureKindVisible:
            final show = v.value;
            if (show is! bool) continue;
            final t = textureOverrides(a);
            if (t.hidden(v.texture) != show) continue;
            t.hide(v.texture, !show);
            textureOverrideVersion++;
        }
      }
    });
  }

  /// An agent's creation rank for the chore-value apply (agents that
  /// aren't live go last, in the chores' order: the sort is stable).
  int _creationRank(String agent) =>
      scenes.findAgent(agent)?.serial ?? 0x7fffffff;

  /// A property-callback flush (0x42d460): Lua callbacks run as new threads
  /// with the key Symbol and the value re-read now.
  void flush() => runtime.props.flush(runKeyCallback);

  /// One key callback: an engine one is called; a Lua one runs as a new
  /// thread with the key Symbol and the value re-read from [set] now.
  void runKeyCallback(PropSet set, int key, Object fn) {
    if (fn is EngineKeyCallback) return fn(set, key);
    final v = set.get(key);
    lua.sm.start(fn, [
      lua.objects.symbols.push(key),
      v == null ? null : lua.objects.pushTyped(v.type, v.value),
    ]);
  }

  /// Runs [src] on the main state (a main pcall).
  void runMain(String src) => lua.sm.pcallMain(
    lua.vm.load(Uint8List.fromList(latin1.encode(src)), '=main'),
    const [],
  );

  /// `LoadScript_SetPending(name, loaded)`: the reset runs at the next
  /// ScriptManager update.
  void loadScript(String name, {bool loaded = false}) {
    _pendingScript = name;
    _pendingLoaded = loaded;
  }

  /// Frame step 11's script part: the pending LoadScript reset, then the
  /// thread walk.
  void scriptManagerStep() {
    final name = _pendingScript;
    if (name != null) {
      _pendingScript = null;
      _reset(name, _pendingLoaded);
    }
    if (!_closed) lua.sm.walk(dt);
  }

  /// `GameEngine::Initialize`'s Lua (0x40817c, 0x4081f5):
  /// `ScriptManager_Init(0, 1)` (`_engine.lua`), then `_project.lua` once.
  void initEngine() {
    resourceSets; // the slice's set gate, before anything loads
    _init(system: false, engine: true, loaded: false);
    lua.runFile('_project.lua');
  }

  /// Boot into the slice: [initEngine], then the slice entry
  /// ([seedSliceEntry]) standing in for the menu and the prologue.
  void boot({String script = 'ForestTreehouse.lua'}) {
    initEngine();
    seedSliceEntry(script: script);
    preloader?.warm();
  }

  /// `ScriptManager_Shutdown` (0x518130): input maps off, the engine's Lua
  /// refs dropped, every thread killed, the state closed.
  ///
  /// Input maps: its DoString("InputMapperDeactivateAll()") turns off the
  /// active list only (0x7593a0), then 0x5700b0 unrefs the handler tables
  /// (InputMapperAddHandler, unused by S1) of the active and pending maps.
  /// Pending maps stay pending into the next state, with no cached
  /// handlers (activation dropped them, 0x570450, and a pending map is
  /// never dispatched), so their names resolve in the new state.
  void _shutdown() {
    lua.sm.doString('InputMapperDeactivateAll()');
    input.dropHandlers();
    runtime.props.clearCallbacks(keep: (fn) => fn is EngineKeyCallback);
    dlg.callbacks.clear();
    subtitles.clearCallbacks();
    for (final s in scenes.scenes) {
      s.cameraCallbacks.clear();
      // The closed state's functions die with it (lua_close).
      for (final a in s.agents) {
        a.destroyCallbacks.clear();
      }
    }
    lua.sm.killAll();
    _closed = true;
  }

  /// A pref's string value, else [fallback] (project_general's data value).
  String _pref(String key, String fallback) {
    final v = prefs.get(symbolOfLua(key))?.value;
    return v is String ? v : fallback;
  }

  /// `ScriptManager_Init(system, engine)` (0x51bfd0): a new state with the
  /// globals `loaded` and `sceneOpenedFromTool`, then pref "Engine Script"
  /// (`RunScriptFile`) and pref "LUA System File" (`ttDoSystemFile`), each
  /// skipped when empty or missing.
  void _init({
    required bool system,
    required bool engine,
    required bool loaded,
  }) {
    if (!_closed) _shutdown();
    lua = _newLua();
    _closed = false;
    lua.vm.globals
      ..set('loaded', loaded)
      ..set('sceneOpenedFromTool', false);
    if (engine) {
      final f = _pref('Engine Script', '_engine.lua');
      if (f.isNotEmpty && luaHost.readResource(f) != null) lua.runFile(f);
    }
    if (system) {
      final f = _pref('LUA System File', '_system.lua');
      final fn = lua.vm.globals.get('ttDoSystemFile');
      if (f.isNotEmpty &&
          luaHost.readResource(f) != null &&
          fn is LuaFunction) {
        lua.sm.pcallMain(fn, [f]);
      }
    }
  }

  /// `ResetGame` (0x55ba10): a request, processed at frame step 10.
  void requestResetGame(String script, List<int> sets) {
    _resetRequest = (script, sets);
    _loadRequest = null;
  }

  /// `LoadGame` (0x55b800): a request on the same slot, processed at frame
  /// step 10.
  void requestLoadGame(String bundle) {
    _loadRequest = bundle.toLowerCase();
    _resetRequest = null;
  }

  /// SaveLoadManager::Update (0x55e260): dialogs stopped (and their runtime
  /// state reset), scenes removed, Lua shut down, the runtime property sets
  /// cleared, every controller killed, the bootable sets switched, then the
  /// script pending (`loaded` false) for step 11 of this frame. A LoadGame
  /// request switches to the save's sets, restores its runtime sets and
  /// pends its script with `loaded` true (0x55e815–0x55f1c1).
  void _processResetGame() {
    final load = _loadRequest;
    if (load != null) {
      _loadRequest = null;
      // 0x55e29a: a bundle that won't load drops the request, nothing else.
      if (!bundles.containsKey(load)) return;
      _teardown();
      // The load path (0x55e815): the bundle's default.save, else every
      // enabled bootable set goes and nothing runs (0x55e89d).
      final save = saveGames[load];
      if (save == null) {
        log('ScriptError: LoadGame: $load has no default.save');
        _switchSets(const {});
        return;
      }
      // "Load Game PatchSet" (0x55ec50): the saved sets that exist.
      final requested = <ResourceSet>{};
      for (final name in save.resourceSets) {
        final set = resourceSets.bySymbol(symbolOfLua(name));
        if (set == null) {
          log('ScriptError: LoadGame: no resource set $name');
        } else {
          requested.add(set);
        }
      }
      _switchSets(requested);
      restoreSaveGame(this, load, save);
      loadScript(save.script, loaded: true);
      return;
    }
    final r = _resetRequest;
    if (r == null) return;
    _resetRequest = null;
    // The menu starting another episode (Episode Select → SubProject_Switch
    // to its set, which comes first in the request: {projectName, boot
    // sets…}): a slice holds one episode, so the slice ends there, the menu
    // state kept (as at a SceneOpen of a scene the slice lacks). Its first
    // script may share a name with this episode's (PreviouslyOn).
    final own = slice.episodeSet?.toLowerCase();
    final project = r.$2.isEmpty ? null : resourceSets.bySymbol(r.$2.first);
    if (own != null &&
        project != null &&
        RegExp(r'^Minecraft\d{3}$').hasMatch(project.name) &&
        project.name.toLowerCase() != own) {
      sliceEnded ??= '${project.name} (${r.$1})';
      runtime.log.add(runtime.time, 'slice_end', {'scene': project.name});
      log('end of slice: the menu starts ${project.name}, not in the slice');
      return;
    }
    _teardown();
    _switchSets(
      {
        for (final c in r.$2) resourceSets.bySymbol(c),
      }.whereType<ResourceSet>().toSet(),
    );
    if (r.$1.toLowerCase().endsWith('.lua')) loadScript(r.$1, loaded: false);
  }

  /// SaveLoadManager::Update's common part (0x55e2f2–0x55e354): dialogs
  /// stopped (and their runtime state reset), scenes removed, Lua shut
  /// down, the runtime property sets cleared, every controller killed.
  void _teardown() {
    dlg.stopAll();
    dlg.state.clear();
    scenes.removeAll();
    if (!_closed) _shutdown();
    for (final set in runtime.props.sets) {
      if (set.name.startsWith('agent:') ||
          set.name.startsWith('agent-runtime:')) {
        set.clearLocal();
      }
    }
    for (final inst in [...runtime.engine.playing]) {
      inst.controller.kill();
    }
  }

  /// The set diff (0x55e382–0x55e5c1, 0x55e090): A, the enabled bootable
  /// sets not [requested], disabled; C, the requested sets not enabled,
  /// enabled. The exe's std::set address order is replaced by name order.
  void _switchSets(Set<ResourceSet> requested) {
    final a = [
      for (final set in resourceSets.all)
        if (set.enabled && set.bootable && !requested.contains(set)) set,
    ]..sort((x, y) => x.name.compareTo(y.name));
    final c = [
      for (final set in requested)
        if (!set.enabled) set,
    ]..sort((x, y) => x.name.compareTo(y.name));
    for (final set in a) {
      set.enabled = false;
    }
    for (final set in c) {
      set.enabled = true;
    }
  }

  /// The slice entry (REPORT-boot Q7.4): the prologue's exit state — prefs,
  /// the save slot (male Jesse), the logic it wrote — then [script] pending
  /// as `Game_EndScene` leaves it. Call after [initEngine].
  void seedSliceEntry({String script = 'ForestTreehouse.lua'}) {
    // As a Lua write would: converted to an existing key's type; a missing
    // key is created with the value's own type.
    void write(PropSet set, String key, Object? value) {
      final crc = symbolOfLua(key);
      if (set.has(crc)) {
        lua.writeProp(set, crc, value is int ? value.toDouble() : value);
      } else {
        set.setLocal(crc, inferPropType(value), value);
      }
    }

    _seedMenuState(
      season.need(season.firstEpisodeSet, 'the first episode set'),
    );
    for (final (agent, key, value) in const [
      ('logic_script', 'Script - Current', 'TheEnd'),
      ('logic_script', 'Script - Previous', 'TheEnd'),
      ('logic_game', 'bEnteredTheEnd', true),
      ('logic_game', 'logic_genderSFX', 1),
      ('logic_saveload', 'Auto Save', false),
      ('logic_saveload', 'Checkpoint Dialog File', 'env_theEnd.dlog'),
      ('logic_saveload', 'Checkpoint Dialog Node', 'cs_orderOfTheStone'),
    ]) {
      write(agentProps(agent), key, value);
    }
    loadScript(script, loaded: false);
  }

  /// What the menu leaves before an episode starts: the current subproject
  /// (SetupSubProject) and save slot 1 with Player Choice 4 (male Jesse 1,
  /// PlayerChoice_Set; the slice mounts the male sets).
  void _seedMenuState(String episodeSet) {
    void write(PropSet set, String key, Object? value) {
      final crc = symbolOfLua(key);
      if (set.has(crc)) {
        lua.writeProp(set, crc, value);
      } else {
        set.setLocal(crc, inferPropType(value), value);
      }
    }

    write(prefs, 'Current SubProject', episodeSet);
    // A store from disk keeps the slot it already has (save/load spec R2).
    if (!prefs.ownKeys.contains(symbolOfLua('Saved Game Bundle'))) {
      write(prefs, 'Saved Game Bundle', 'saveslot1.bundle');
    }
    if (!bundles.containsKey('saveslot1.bundle')) {
      final meta = runtime.props.detached(
        'bundle:saveslot1.bundle/metadata_slot.prop',
      )..setLocal(symbolOfLua('Player Choice'), 'float', 4.0);
      bundles['saveslot1.bundle'] = {'metadata_slot.prop': meta};
      resourceLocations['saveslot1.bundle'] = '<user>';
    }
  }

  /// What the title screen's Press Start (bootTitle.lua's PressStart, run
  /// before `SubProject_Switch("Menu", "Menu_Main.lua")` and so before any
  /// episode of a session) leaves for the menus: ConnectedContentManager_
  /// Update (offline: fixDLC, DLCStatus_Refresh: each DLC's Installed =
  /// ResourceSetExists of its Install Name, Available/Purchased by the
  /// platform branch; SavePrefs) and LocalContentManager_Update. The port
  /// has no title screen, so a session's boot runs these in its system
  /// state; without them every episode but the first read as not
  /// installed, and Episode Select couldn't start one (user report,
  /// 2026-10-27). UserManager_LogIn is left out: it needs unbound network
  /// sign-in calls, and user.prop already reads as the exe's (Licensed,
  /// not a TT user).
  void _titleContentUpdate() {
    lua.sm.doString('''
      require("ConnectedContentManager.lua")
      require("DLCStatus.lua")
      require("LocalContentManager.lua")
      ConnectedContentManager_Update()
      LocalContentManager_Update()
    ''');
  }

  /// A new game of [episodeSet] as the menu starts it (episode M0 R8):
  /// `Menu_StartEpisode` → `SubProject_StartEpisode` → `SubProject_Switch`
  /// with the set's "Episode - First Script" → `ResetGame` of that script.
  /// Only the menu's state is seeded; the episode's own Lua makes the rest.
  ///
  /// Before the reset, the menu's own steps run in a system script state
  /// ([_menuStartEpisode]): the save slot's event log starts and logs
  /// "Begin Episode" (the Ep101 choices Ep102 reads are logged into it),
  /// and for a later episode [choices] picks the earlier episodes' choices:
  /// `random` (the menu's Generated Choices ID, RandomInt(1, 2)), `A` or
  /// `B` (that ID set first: generatedLog10<n>A/B.estore), or `save` (no
  /// randomising: the slot's own log). Returns what the game will read:
  /// `A`, `B`, `save`, or null for Ep101.
  String? bootEpisode(String episodeSet, {String choices = 'random'}) {
    initEngine();
    _seedMenuState(episodeSet);
    final used = _menuStartEpisode(episodeSet, choices);
    // The menu's frames would have merged the input maps its scripts
    // activated (frame step 6), so its ResetGame finds them active and
    // InputMapperDeactivateAll turns them off; the episode's state
    // activates its own.
    input.mergePending();
    // The menu's ResetGame (SubProject_Switch): the menu state's scenes
    // (and the adds its scripts queued: the menu's frames would have run
    // them), controllers, dialogs and Lua go before the first script.
    scenes.discardRequests();
    _teardown();
    _startEpisode(episodeSet);
    return used;
  }

  /// The episode number of [episodeSet] (`Episode - Number` % 100: 102 →
  /// 2), else its trailing digit.
  int episodeNumber(String episodeSet) {
    final v = runtime.props
        .resource('$episodeSet.prop')
        ?.get(symbolOfLua('Episode - Number'))
        ?.value;
    if (v is num) return v.toInt() % 100;
    final m = RegExp(r'(\d)$').firstMatch(episodeSet);
    return m == null ? 1 : int.parse(m[1]!);
  }

  /// What the menu does between Episode Select and the episode's reset,
  /// in a system script state as the menu's (docs/formats/
  /// lua-and-resdesc.md "Episode boot"): for a later episode, unless
  /// [choices] is `save`, Menu_EpisodeSelect_GenerateChoices(n)
  /// (Menu_EpisodeSelect.lua; [choices] `A`/`B` first set the slot's
  /// Generated Choices ID to 1/2, which it keeps); then
  /// Menu_EpisodeSelect_StartEpisode(n)'s CheckSkipped and SetEpisode, and
  /// Menu_StartEpisode(n)'s EventLog_Start and "Begin Episode" (Menu_Main
  /// .lua). The UI steps (diorama chores, scene hides) are left out.
  String? _menuStartEpisode(String episodeSet, String choices) {
    final n = episodeNumber(episodeSet);
    final mode = switch (choices.toLowerCase()) {
      'a' => 'A',
      'b' => 'B',
      'save' => 'save',
      _ => 'random',
    };
    final beginEpisode = season.need(
      season.beginEpisodePrefix,
      'the "Begin Episode" event name',
    );
    _init(system: true, engine: true, loaded: false);
    _titleContentUpdate();
    final r = lua.sm.doString('''
      require("SaveLoad.lua")
      local n, mode = $n, "$mode"
      if n > 1 and mode ~= "save" then
        if mode == "A" then SaveLoad_SetSlotValue("Generated Choices ID", 1) end
        if mode == "B" then SaveLoad_SetSlotValue("Generated Choices ID", 2) end
        -- Menu_EpisodeSelect_GenerateChoices(n)
        CreateEventLogEvent("Randomized Choices", "true")
        local episodesSkipped = ""
        local finishedEpisodes = {}
        local log = FileSetExtension(EventLog_GetLogName(), "estore")
        if ResourceExists(log) then
          local logdata = QueryEventLog(log, {{tag = "End Episode"}})
          if logdata then
            for i, v in ipairs(logdata) do
              table.insert(finishedEpisodes, v.data)
            end
          end
        end
        for i = 1, n - 1 do
          local finished = false
          for j, v in ipairs(finishedEpisodes) do
            if v == i then
              finished = true
              break
            end
          end
          if not finished then
            episodesSkipped = episodesSkipped .. "," .. i
          end
        end
        SaveLoad_SetSlotValue("Episodes Skipped", episodesSkipped)
        local path = SaveLoad_GetSlotValue("Generated Choices ID")
        if path == nil or path == 0 then
          SaveLoad_SetSlotValue("Generated Choices ID", RandomInt(1, 2))
        end
      end
      -- Menu_EpisodeSelect_StartEpisode(n): CheckSkipped, SetEpisode
      local episodeSkipped = SaveLoad_GetSlotValue("Episodes Skipped") or ""
      if n == 1 and string.match(episodeSkipped, 1) then
        SaveLoad_SetSlotValue("Episodes Skipped", "")
        SaveLoad_SetSlotValue("Generated Choices ID", 0)
      elseif string.match(episodeSkipped, n) then
        SaveLoad_SetSlotValue("Episodes Skipped",
          string.sub(episodeSkipped, 1, string.find(episodeSkipped, ",?" .. n) - 1))
      end
      if PropertyGet("user.prop", "Licensed") then
        SaveLoad_SetEpisode(n)
      end
      -- Menu_StartEpisode(n)
      local slot = SaveLoad_GetSlot()
      EventLog_Start(slot)
      EventLog_SetNonPurgable(slot, true)
      CreateEventLogEvent("Begin Episode", "$beginEpisode" .. n, true)
      return tostring(SaveLoad_GetSlotValue("Episodes Skipped") or ""),
        tostring(SaveLoad_GetSlotValue("Generated Choices ID") or 0)
    ''');
    if (n <= 1) return null;
    final skipped = r.isNotEmpty ? r[0] : '';
    final id = r.length > 1 ? double.tryParse(r[1])?.toInt() ?? 0 : 0;
    // ChoiceStats reads the shipped log only for skipped episodes; with
    // none skipped (the slot finished the earlier ones) it reads the
    // slot's own log.
    final used = skipped.isEmpty
        ? 'save'
        : id == 2
        ? 'B'
        : 'A';
    log(
      'episode start: $episodeSet, choices $choices → $used '
      '(Episodes Skipped "$skipped", Generated Choices ID $id)',
    );
    return used;
  }

  /// Continue as the main menu does (save/load spec R2): the menu's state
  /// where the store lacks it; then, in a script state as the menu's own
  /// (ScriptManager_Init(1,1): the system scripts), Menu_Main's require of
  /// SaveLoad.lua and its Continue, `SaveLoad_AutoLoad()` on the current
  /// slot, or with [save] (a save bundle) `SaveLoad_Load(save)` as the
  /// saves menu loads one (→ LoadGame, processed next frame). True when
  /// there was that save; else a new game of [episodeSet].
  bool bootContinue(String episodeSet, {String? save}) {
    initEngine();
    _seedMenuState(episodeSet);
    _init(system: true, engine: true, loaded: false);
    _titleContentUpdate();
    lua.sm.doString('require("SaveLoad.lua")');
    final bool has;
    if (save != null) {
      has = saveGames.containsKey(save.toLowerCase());
    } else {
      final r = lua.sm.doString(
        'return tostring(SaveLoad_GetLatestSave() ~= nil)',
      );
      has = r.isNotEmpty && r.first == 'true';
    }
    if (!has) {
      log('continue: no save ${save ?? 'in the current slot'}; a new game');
      _startEpisode(episodeSet);
      return false;
    }
    lua.sm.doString(
      save == null
          ? 'SaveLoad_AutoLoad()'
          : 'SaveLoad_Load("${save.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}")',
    );
    preloader?.warm();
    return true;
  }

  /// A game save of this moment into [store] as [bundle] (the exe's
  /// SaveGameToBundle: default.save, the moved agents, the runtime sets),
  /// for a debug save to fall back on when its route no longer replays
  /// (save/load spec R4). The live store is left as it was.
  void saveMoment(UserStore store, {String bundle = '_mcsm_moment.bundle'}) {
    bundles[bundle] = {};
    resourceLocations[bundle] = '<user>';
    try {
      saveGameToBundle(lua, bundle);
      store.save(this, bundle);
    } finally {
      bundles.remove(bundle);
      saveGames.remove(bundle);
      resourceLocations.remove(bundle);
    }
  }

  /// Boots into the store's [bundle] as LoadGame does (0x718a90): the
  /// menu's state, then the load request, processed next frame — the saved
  /// script reruns loaded with its logic, locations and resource sets.
  /// False (and a new game) when the store has no such save.
  bool bootLoadGame(String episodeSet, String bundle) {
    initEngine();
    _seedMenuState(episodeSet);
    final name = bundle.toLowerCase();
    if (!saveGames.containsKey(name)) {
      log('load: no save $bundle; a new game');
      _startEpisode(episodeSet);
      return false;
    }
    _init(system: true, engine: true, loaded: false);
    _titleContentUpdate();
    holdRender(3);
    requestLoadGame(name);
    preloader?.warm();
    return true;
  }

  void _startEpisode(String episodeSet) {
    final config = runtime.props.resource('$episodeSet.prop');
    final first = config?.get(symbolOfLua('Episode - First Script'))?.value;
    if (first is! String || first.isEmpty) {
      throw StateError('$episodeSet.prop has no "Episode - First Script"');
    }
    loadScript('$first.lua', loaded: false);
    preloader?.warm();
  }

  /// The shipped debug menu's buttons (DebugMenu.lua): Episode_Init's
  /// `DebugMenu_AddButton(column, row, text, script, command)` calls, read
  /// in a system script state with EpisodeSystem.lua (which requires the
  /// episode's Episode.lua) by a collector in place of the menu's own.
  /// Headings have no script. Uses this session (call it on a fresh one).
  /// The slice's episode is the current sub-project, as when its debug
  /// menu shows: EpisodeSystem requires Episode.lua only from
  /// SubProject_GetCurrent(), which a store's prefs otherwise leave as
  /// "Menu" after a played episode (the launcher listed no buttons).
  List<DebugMenuEntry> debugMenuEntries() {
    initEngine();
    if (slice.episodeSet case final set?) _seedMenuState(set);
    _init(system: true, engine: true, loaded: false);
    // Episode_Init doesn't return to the chunk (its tail yields or errors
    // outside a thread), so the buttons are collected into a global and
    // read back by a second chunk.
    lua.sm.doString(r'''
      require("EpisodeSystem.lua")
      MCSM_DEBUG_MENU = {}
      DebugMenu_AddButton = function(c, r, text, script, cmd)
        local out = MCSM_DEBUG_MENU
        out[#out+1] = table.concat({tostring(c), tostring(r), tostring(text),
          script or "", cmd or ""}, "\1")
      end
      Episode_Init()
    ''');
    final r = lua.sm.doString(
      r'return table.concat(MCSM_DEBUG_MENU or {}, "\2")',
    );
    if (r.isEmpty || r.first.isEmpty) return const [];
    return [
      for (final line in r.first.split('\u0002'))
        if (line.split('\u0001') case [
          final c,
          final row,
          final text,
          final script,
          final cmd,
        ])
          DebugMenuEntry(
            int.tryParse(c) ?? 0,
            int.tryParse(row) ?? 0,
            text,
            script.isEmpty ? null : script,
            cmd.isEmpty ? null : cmd,
          ),
    ];
  }

  /// A debug menu button pressed as DebugMenu_OnPressButton does: the
  /// menu's state, then in a system script state (the menu's, run until
  /// its logic scene is open) its
  /// [command] by DoString (ExecuteCommand), `Callback_DebugMenuLoadScript`
  /// (GameOverrides: "Script - Previous" = DebugMenu), and LoadScript of
  /// [script].
  /// (agent>target) pairs whose Location Info target was missing, logged once.
  final _missingAttach = <String>{};

  void bootDebugEntry(String episodeSet, String script, String? command) {
    initEngine();
    _seedMenuState(episodeSet);
    _init(system: true, engine: true, loaded: false);
    _titleContentUpdate();
    lua.sm.doString('require("EpisodeSystem.lua")');
    // The menu is pressed in a running game: Logic.lua's
    // SceneAdd("logic", "LogicInit") has opened the logic scene, so the
    // command's LogicSet calls have the logic props.
    for (var i = 0; i < 10; i++) {
      final r = lua.sm.doString('return tostring(SceneIsActive("logic"))');
      if (r.isNotEmpty && r.first == 'true') break;
      tick();
    }
    if (command != null && command.isNotEmpty) lua.sm.doString(command);
    lua.sm.doString('Callback_DebugMenuLoadScript:Run(${_luaQuote(script)})');
    loadScript(script.endsWith('.lua') ? script : '$script.lua', loaded: false);
    preloader?.warm();
  }

  static String _luaQuote(String s) =>
      '"${s.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"';

  /// A scene entered as the shipped debug menu enters it (Episode.lua's
  /// buttons, DebugMenu_OnPressButton): the menu's state, the button's
  /// LogicSet values on `logic_game`, `Script - Previous` = "DebugMenu"
  /// (GameOverrides.lua OnDebugMenuLoadScript), then `LoadScript` of the
  /// scene's script. For tests and route authoring of later scenes.
  void bootDebugScene(
    String episodeSet,
    String script, {
    Map<String, Object> logic = const {},
  }) {
    initEngine();
    _seedMenuState(episodeSet);
    void write(PropSet set, String key, Object value) {
      final crc = symbolOfLua(key);
      if (set.has(crc)) {
        lua.writeProp(set, crc, value);
      } else {
        set.setLocal(crc, inferPropType(value), value);
      }
    }

    for (final MapEntry(:key, :value) in logic.entries) {
      write(agentProps('logic_game'), key, value);
    }
    write(agentProps('logic_script'), 'Script - Previous', 'DebugMenu');
    loadScript(script.endsWith('.lua') ? script : '$script.lua', loaded: false);
    preloader?.warm();
  }

  /// `ScriptManager_Init(1,1)` then `RunScriptFile(script)` on the main
  /// state. A LoadScript issued in here waits for the next update.
  void _reset(String script, bool loaded) {
    _init(system: true, engine: true, loaded: loaded);
    lua.runFile(script.contains('.') ? script : '$script.lua');
  }

  // --- Snapshots (spec 2026-10-29-state-snapshots) ------------------------

  /// A snapshot of the session's own state, between frames. The runtime,
  /// dialogs, scenes, Lua state and subsystems are written through the
  /// references; caches of the slice's files and memos are left out.
  void snapWrite(SnapWriter w) {
    if (phase.isNotEmpty) throw SnapError('a snapshot inside a frame');
    final cursorNow = cursor, host = hostCursor, reset = _resetRequest;
    w
      ..ref(runtime)
      ..ref(dlg)
      ..ref(scenes)
      ..ref(subtitles)
      ..ref(lua)
      ..ref(rng)
      ..ref(padPoll)
      ..boolean(godMode)
      ..boolean(_godWasOn)
      ..boolean(identical(_godLua, lua))
      ..value(identical(_godLua, lua) ? _godFn : null)
      ..int_(renderQuality)
      ..value(renderQualityPin)
      ..boolean(focused)
      ..f64(cursorNow.x)
      ..f64(cursorNow.y)
      ..boolean(host != null);
    if (host != null) {
      w
        ..f64(host.x)
        ..f64(host.y);
    }
    w
      ..boolean(cursorHidden)
      ..ref(cursorProps)
      ..ref(rollover)
      ..iter(keysDown, w.int_)
      ..ref(_pad)
      ..map(_walkBoxes, w.str, (wb) {
        w.boolean(wb != null);
        if (wb != null) wb.snapWrite(w);
      })
      ..map(pathMovers, w.ref, w.ref)
      ..values(periodics)
      ..map(walkAnimators, w.ref, w.ref)
      ..list(triggers, w.ref)
      ..int_(placeStamp)
      ..map(navCams, w.ref, w.ref)
      ..map(texts, w.ref, w.ref)
      ..map(_textureOverrides, w.ref, w.ref)
      ..int_(textureOverrideVersion)
      ..int_(frame)
      ..f64(dt)
      ..f64(clock)
      ..strOrNull(_pendingScript)
      ..boolean(_pendingLoaded)
      ..str(gameName)
      ..value(physicsWorld)
      ..intOrNull(sessionIdValue)
      ..map(renderFeatureMap, w.str, w.boolean)
      ..map(apiCalls, w.str, w.int_)
      ..int_(saveDepth)
      ..str(saveFinished)
      ..int_(deviceWidth)
      ..int_(deviceHeight)
      ..f64(renderAspect)
      ..boolean(forceAspect)
      ..doubles(_frameTimes)
      ..str(language)
      ..ref(snapResourceSets)
      ..ref(snapPrefs)
      ..strs(visibilityChanged)
      ..strs(preloadRequests)
      ..strs(musicDrift)
      ..map(bundles, w.str, (m) {
        // As the store loaded it (every entry the same unchanged set): the
        // reader's own.
        final pristine =
            m.entries.every(
              (e) => !e.value.snapDirty && e.value.snapOrigin != null,
            ) &&
            m.isNotEmpty &&
            m.length == (_storeBundleSizes[m] ?? -1);
        w.boolean(pristine);
        if (!pristine) w.map(m, w.str, w.ref);
      })
      ..map(saveGames, w.str, w.ref)
      ..map(resourceLocations, w.str, w.str)
      ..map(bundleChildren, w.str, w.strs)
      ..str(currentScript)
      ..strOrNull(_loadRequest)
      ..list(pendingLocations, w.ref)
      ..strs(noSaveSets)
      ..boolean(reset != null);
    if (reset != null) {
      w
        ..str(reset.$1)
        ..ints(reset.$2);
    }
    w
      ..boolean(_closed)
      ..boolean(postUpdate)
      ..int_(renderDelay)
      ..f64(renderDelayTime)
      ..list(animations, w.ref)
      ..strs(_missingChores)
      ..map(_lastCamera, w.ref, w.ref)
      ..map(_lastCalledCamera, w.ref, w.ref)
      ..map(_layerHeld, w.ref, w.boolean)
      ..boolean(rendered)
      ..boolean(_filesMade != null)
      ..strs(registeredFiles)
      ..strs(createdResources)
      ..strs(_missingAttach)
      ..boolean(walkPrioritiesVer2)
      ..strOrNull(sliceEnded)
      ..ref(snapInput)
      ..ref(snapStyle)
      ..ref(snapEvents);
  }

  void snapRead(SnapReader r) {
    void same(Object? got, Object want, String what) {
      if (!identical(got, want)) throw SnapError('$what is not the fresh one');
    }

    same(r.ref<Runtime>(), runtime, 'the runtime');
    same(r.ref<DlgManager>(), dlg, 'the dialog manager');
    same(r.ref<SceneManager>(), scenes, 'the scene manager');
    same(r.ref<SubtitleManager>(), subtitles, 'the subtitles');
    same(r.ref<LuaContext>(), lua, 'the Lua state');
    same(r.ref<LuaRng>(), rng, 'the engine RNG');
    same(r.ref<PadPoll>(), padPoll, 'the pad poll');
    godMode = r.boolean();
    _godWasOn = r.boolean();
    final godIsLua = r.boolean();
    final godFn = r.value();
    _godLua = godIsLua ? lua : null;
    _godFn = godIsLua ? godFn : null;
    renderQuality = r.int_();
    renderQualityPin = r.value() as num?;
    focused = r.boolean();
    cursor = (x: r.f64(), y: r.f64());
    hostCursor = r.boolean() ? (x: r.f64(), y: r.f64()) : null;
    cursorHidden = r.boolean();
    cursorProps = r.ref<PropSet?>();
    rollover = r.ref<GameAgent?>();
    r.setInto(keysDown, r.int_);
    _pad = r.ref<PadState?>();
    _walkBoxes.clear();
    for (var i = r.uint(); i > 0; i--) {
      final key = r.str();
      _walkBoxes[key] = r.boolean()
          ? (_snapLoadWalkBoxes(key)..snapRead(r))
          : null;
    }
    r.mapInto(pathMovers, r.ref<GameAgent>, r.ref<PathMover>);
    r.listInto(periodics, r.ref<bool Function()>);
    r.mapInto(walkAnimators, r.ref<GameAgent>, r.ref<WalkAnimator>);
    r.listInto(triggers, r.ref<Trigger>);
    placeStamp = r.int_();
    r.mapInto(navCams, r.ref<GameAgent>, r.ref<NavCam>);
    r.mapInto(texts, r.ref<GameAgent>, r.ref<AgentText>);
    r.mapInto(_textureOverrides, r.ref<GameAgent>, r.ref<TextureOverrides>);
    textureOverrideVersion = r.int_();
    frame = r.int_();
    dt = r.f64();
    clock = r.f64();
    _pendingScript = r.strOrNull();
    _pendingLoaded = r.boolean();
    gameName = r.str();
    physicsWorld = r.value();
    sessionIdValue = r.intOrNull();
    r.mapInto(renderFeatureMap, r.str, r.boolean);
    final calls = r.map(r.str, r.int_);
    calls.forEach((k, v) => apiCalls[k] = v);
    saveDepth = r.int_();
    saveFinished = r.str();
    deviceWidth = r.int_();
    deviceHeight = r.int_();
    renderAspect = r.f64();
    forceAspect = r.boolean();
    r.listInto(_frameTimes, r.f64);
    language = r.str();
    final sets = r.ref<ResourceSets?>();
    if (sets != null) same(sets, resourceSets, 'the resource sets');
    final prefsSet = r.ref<PropSet?>();
    if (prefsSet != null) same(prefsSet, prefs, 'the prefs');
    r.setInto(visibilityChanged, r.str);
    r.listInto(preloadRequests, r.str);
    r.setInto(musicDrift, r.str);
    final freshBundles = Map.of(bundles);
    bundles.clear();
    for (var i = r.uint(); i > 0; i--) {
      final name = r.str();
      if (r.boolean()) {
        bundles[name] =
            freshBundles[name] ?? (throw SnapError('no store bundle $name'));
      } else {
        bundles[name] = r.map(r.str, r.ref<PropSet>);
      }
    }
    r.mapInto(saveGames, r.str, r.ref<SaveGame>);
    r.mapInto(resourceLocations, r.str, r.str);
    r.mapInto(bundleChildren, r.str, () => r.strs().toSet());
    currentScript = r.str();
    _loadRequest = r.strOrNull();
    r.listInto(pendingLocations, r.ref<SavedLocation>);
    r.setInto(noSaveSets, r.str);
    _resetRequest = r.boolean() ? (r.str(), r.ints()) : null;
    _closed = r.boolean();
    postUpdate = r.boolean();
    renderDelay = r.int_();
    renderDelayTime = r.f64();
    r.listInto(animations, r.ref<Controller>);
    r.setInto(_missingChores, r.str);
    r.mapInto(_lastCamera, r.ref<GameScene>, r.ref<GameAgent?>);
    r.mapInto(_lastCalledCamera, r.ref<GameScene>, r.ref<GameAgent?>);
    r.mapInto(_layerHeld, r.ref<GameScene>, r.boolean);
    rendered = r.boolean();
    if (r.boolean()) _files;
    final added = r.strs();
    registeredFiles.clear();
    for (final f in added) {
      _files[symbolOfLua(f)] = f;
      registeredFiles.add(f);
    }
    r.setInto(createdResources, r.str);
    r.setInto(_missingAttach, r.str);
    walkPrioritiesVer2 = r.boolean();
    sliceEnded = r.strOrNull();
    final input = r.ref<InputMappers?>();
    if (input != null) same(input, this.input, 'the input maps');
    final style = r.ref<StyleSystem?>();
    if (style != null) same(style, this.style, 'the style system');
    final events = r.ref<EventLogger?>();
    if (events != null) same(events, this.events, 'the event logger');
    _choreLayers.clear();
    _choreCameraMemo.clear();
  }

  /// The weak tables (Expandos) of the session, written after the rest of
  /// the snapshot: only the entries whose keys it holds.
  void snapWriteWeak(SnapWriter w) {
    w.traceMark('weak embeddedSets');
    embeddedSets.snapWrite(w, w.ref);
    w.traceMark('weak choreOf');
    choreOf.snapWrite(w, w.str);
    w.traceMark('weak playedOn');
    _playedOn.snapWrite(w, (v) => w.list(v, w.ref));
    w.traceMark('weak cameraPushed');
    _cameraPushed.snapWrite(w, w.boolean);
  }

  void snapReadWeak(SnapReader r) {
    embeddedSets.snapRead(r, r.ref<PropSet>);
    choreOf.snapRead(r, r.str);
    _playedOn.snapRead(r, () => r.list(r.ref<GameAgent>));
    _cameraPushed.snapRead(r, r.boolean);
  }

  /// [key]'s walk boxes loaded as [walkBoxesNamed] loads them (no warning:
  /// the snapshot holds only boxes that loaded).
  WalkBoxes _snapLoadWalkBoxes(String key) {
    final files = _wboxFiles ??= {
      for (final f
          in Directory('${slice.root}/json/wbox').existsSync()
              ? Directory(
                  '${slice.root}/json/wbox',
                ).listSync().whereType<File>()
              : const <File>[])
        f.uri.pathSegments.last.toLowerCase(): f,
    };
    final f = files['$key.json'];
    final wb = f == null
        ? null
        : WalkBoxes.load(
            (jsonDecode(f.readAsStringSync()) as Map)['root'] as Map,
          );
    if (wb == null) throw SnapError('walk boxes $key don\'t load');
    return wb;
  }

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

  /// A base-layer key's callback: the same animation or chore is left
  /// alone; otherwise the old controller is killed and the new one plays at
  /// the key's priority with no fade (the idle with its random scale and
  /// start, drawn before the anim/chore branch: 0x6dd513). An animation
  /// plays on [a] itself, bound to its scene's time scale (AddAnimation
  /// 0x95fae0 binds an unbound root to the agent's scene, 0x95fb2b).
  void _syncBaseLayer(GameAgent a, String key, Object? value) {
    if (!a.alive) return;
    final file = Runtime.baseLayerFile(value);
    final old = a.baseLayers[key];
    if (old != null && file != null && old.file == file) {
      return;
    }
    old?.kill();
    a.baseLayers.remove(key);
    // A hidden agent's WalkAnimator starts no layer (0x6dd3be: the agent's
    // hidden flag skips the play after the old one is killed); showing it
    // fires the callbacks again ([_showBaseLayers]).
    if (a.hidden && walkAnimators.containsKey(a)) return;
    final h = runtime.startBaseLayer(
      a.name,
      key,
      value,
      priority: walkPrioritiesVer2 ? _ver2Priorities[key] : null,
      // The WalkAnimator's remap (R7, REPORT-base-layer-remap).
      remap: Runtime.walkAnimatorRemap(
        a.name,
        propsOf(a).get(symbolOfLua('Idle Agent Remap'))?.value,
      ),
    );
    if (h == null) return;
    a.baseLayers[key] = h;
    if (file != null && file == Runtime.baseLayerAnim(value)) {
      h.controller.sceneTimeScale ??= sceneScaleOf(a.scene);
    }
    if (key == 'Walk Animation - Idle') _randomiseIdle(a, h.controller);
  }

  /// 0x7deb10's WalkAnimator part for each chore agent of [inst] (at the
  /// play and at a resume): an agent with an absoluteNode mixer marks its
  /// WalkAnimator chore-moved (0x6db490).
  void _markChoreMoved(ChoreInst inst) {
    for (final ai in inst.agents) {
      final a = scenes.findAgent(ai.sceneAgent);
      final wa = a == null ? null : walkAnimators[a];
      if (wa == null) continue;
      final moves = ai.agent.resources.any(
        (ri) =>
            ri >= 0 &&
            ri < inst.data.resources.length &&
            inst.data.resources[ri].controls.values.any(
              (c) => c.name == 'absoluteNode',
            ),
      );
      if (moves) wa.choreMoved = true;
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

  /// `Scene::PushCamera` (0x49b8c0): onto the front of its scene's layer if
  /// it isn't the top, then the change callbacks.
  void pushCamera(GameAgent cam) {
    final layer = cam.scene.cameraLayer;
    if (layer.isEmpty || !identical(layer.first, cam)) {
      layer.insert(0, cam);
      cameraChanged(cam.scene);
    }
  }

  /// `Scene::PopCamera` (0x49b9e0): out of the layer anywhere; the change
  /// callbacks only if it was the scene's camera.
  void popCamera(GameAgent cam) {
    final scene = cam.scene;
    final wasCurrent = identical(scene.camera, cam);
    scene.cameraLayer.removeWhere((c) => identical(c, cam));
    if (wasCurrent) cameraChanged(scene);
  }

  final _cameraPushed = SnapWeakMap<GameAgent, bool>('cameraPushed');
  static final _cameraPushKey = symbolOfLua('Camera Push');

  /// The camera's "Camera Push" key (0x5f8300, the name INFERRED,
  /// REPORT-api-engine): a change to true pushes it, to false pops it.
  void _cameraPush(GameAgent cam) {
    if (!cam.alive) return;
    final on = propsOf(cam).get(_cameraPushKey)?.value == true;
    if ((_cameraPushed[cam] ?? false) == on) return;
    _cameraPushed[cam] = on;
    on ? pushCamera(cam) : popCamera(cam);
  }

  /// `WalkAnimatorUsePrioritiesVer2` (0x74ea10, Project.lua:52): base
  /// layers then play eyes at −548 and the idle face at −1001.
  bool walkPrioritiesVer2 = false;

  /// The idle's start (0x6dd513): with "Idle Force Start" < 0 and a real
  /// "Idle Scale Range", a random time scale in it and a random start;
  /// otherwise scale 1 from max(force start, 0).
  void _randomiseIdle(GameAgent a, Controller c) {
    final p = propsOf(a);
    final force = switch (p.get(symbolOfLua('Idle Force Start'))?.value) {
      final num v => v.toDouble(),
      _ => -1.0,
    };
    final (lo, hi) = switch (p.get(symbolOfLua('Idle Scale Range'))?.value) {
      {'min': final num a, 'max': final num b} => (a.toDouble(), b.toDouble()),
      _ => (1.0, 1.0),
    };
    if (force < 0 && lo != hi) {
      final u = rng.next() / 4294967296.0, v = rng.next() / 4294967296.0;
      c.timeScale = f32(lo + (hi - lo) * u);
      c.time = f32(v * c.length);
    } else {
      c.time = f32(math.max(force, 0));
    }
  }

  /// `Agent::SetVisible` (0x4edb90): the hidden flag (and, for a scene
  /// agent, its scene's).
  void setVisible(GameAgent a, bool visible) {
    final changed = a.hidden == visible;
    if (changed) visibilityChanged.add(a.name);
    a.hidden = !visible;
    if (a.nameLower == a.scene.nameLower) {
      a.scene.hidden = !visible;
    }
    // Then the agent's WalkAnimator (0x4edc34 → 0x6dc5c0): hidden, its
    // base layers stop; shown, its key callbacks fire again and the layers
    // play [EXE; ORACLE 2026-10-28: Ep105 adv_newWorld's hidden group_mobs
    // plays no adv_newWorld_mobsFall idle until shown, and stops it when
    // hidden again]. The port played a hidden agent's idles on: group_mobs'
    // idle kept toggling the mobs-falling emitter, a mob-death poof every
    // 1-4 s at full volume through the scene (run 20261027-213511 dumps
    // 36, 38, 42).
    if (changed && a.alive && walkAnimators.containsKey(a)) {
      visible ? _showBaseLayers(a) : _stopBaseLayers(a);
    }
  }

  /// The WalkAnimator's three layer controllers in its own order (Eyes
  /// +0x18, Idle +0x10, Idle Face +0x14): how SetVisible stops and plays
  /// them (0x6dc613–0x6dc62b, 0x6dc66f–0x6dc687).
  static const _layerOrder = [
    'Walk Animation - Eyes',
    'Walk Animation - Idle',
    'Walk Animation - Idle Face',
  ];

  /// The hide (0x6dc5c0 with hidden true): `PlaybackController::Stop`
  /// (0x5fc310) on each layer. A stop is not a removal: the layers stay
  /// the agent's (`AgentGetWalkAnimatorIdleController` still returns the
  /// idle), keep their time, and their chores stay registered (held
  /// transient keys, style keys) [ORACLE 2026-10-30, Wine oracle, Ep101
  /// Town Fair: Axel's idle controller is the same object through
  /// `AgentHide` true and false, `ControllerIsPlaying` false while hidden
  /// with its time held at 1.6667, true again at the show, still 1.6667
  /// in the show's frame, then advancing].
  void _stopBaseLayers(GameAgent a) {
    for (final k in _layerOrder) {
      a.baseLayers[k]?.controller.stopNow();
    }
  }

  /// The show (0x6dc632–0x6dc687): the WalkAnimator's key callbacks fire
  /// again (0x42c6a0: the Eye Look-At targets, then each layer; a layer
  /// whose key still names its file is left alone, a changed one is
  /// killed and the new one plays with a new random start, one a hidden
  /// agent had skipped plays now), then `Play` (0x5fc2d0) on each layer:
  /// a stopped one resumes from its time with its chore's attachments
  /// re-applied (0x7deb10), no new play (no Location Info capture,
  /// play-time keys or style registration); a playing one is only made
  /// fresh again.
  void _showBaseLayers(GameAgent a) {
    final props = propsOf(a);
    _generateLookAtTargets(a, props.get(symbolOfLua('Eye Look-At Properties')));
    for (final k in Runtime.baseLayerKeys) {
      _syncBaseLayer(a, k, props.get(symbolOfLua(k))?.value);
    }
    for (final k in _layerOrder) {
      a.baseLayers[k]?.controller.play();
    }
  }

  /// The WalkAnimator's `Eye Look-At Properties` callback (0x6df620): with
  /// a loaded props value, pref "Project Generates Procedural Look At
  /// Targets" on (0x402620 on [0xdd5de8]) and a global function
  /// `GenerateLookAtTargets` (0x512500), a new main-state thread resumed at
  /// once (0x512b40) runs it with the agent and the props handle
  /// (ProceduralLookAt.lua: `obj_lookAt<Name>` created at the agent's `Eye
  /// Look-At Position` and attached to it, `obj_lookAt<Name>Eyes` to that).
  /// Chores' blocking then moves them; the procedural look-at aims at them.
  void _generateLookAtTargets(GameAgent a, PropValue? value) {
    if (_closed || !a.alive || value == null) return;
    // An empty handle, or one whose props don't load, is skipped
    // (0x6df659–0x6df688): the module default of the sheep and lights.
    final file = switch (value.value) {
      {'file': final String f} when f.isNotEmpty => f,
      _ => null,
    };
    if (file == null || runtime.props.resource(file) == null) return;
    if (prefs.get(_lookAtTargetsPref)?.value != true) return;
    final fn = lua.vm.globals.get('GenerateLookAtTargets');
    if (fn is! LuaFunction) return;
    lua.sm.start(fn, [
      lua.agentTable(a),
      lua.objects.pushTyped(value.type, value.value),
    ]);
  }

  static final _lookAtTargetsPref = symbolOfLua(
    'Project Generates Procedural Look At Targets',
  );

  /// The key callbacks agent setup binds on [a]'s props, by [kind]: 0
  /// "Runtime: Visible" (SetVisible), 1 "Scene: Location Info" (0x4ebfa0),
  /// 2 "Eye Look-At Properties", 3 "Idle Agent Remap", 4 base layer [arg]
  /// (of [Runtime.baseLayerKeys]), 5 "Scene Time Scale", 6 "Camera Push".
  /// Each carries its recipe (snapshots).
  EngineKeyCallback _agentKey(GameAgent a, int kind, [int arg = 0]) {
    final EngineKeyCallback fn = switch (kind) {
      0 => (PropSet set, int key) {
        if (a.alive) setVisible(a, set.get(key)?.value != false);
      },
      1 => (PropSet set, int key) => _locationChanged(a, set, key),
      2 => (PropSet _, int _) => _generateLookAtTargets(
        a,
        propsOf(a).get(symbolOfLua('Eye Look-At Properties')),
      ),
      3 => (PropSet _, int _) {
        final props = propsOf(a);
        for (final k in Runtime.baseLayerKeys) {
          _syncBaseLayer(a, k, props.get(symbolOfLua(k))?.value);
        }
      },
      4 => (PropSet _, int _) {
        final k = Runtime.baseLayerKeys[arg];
        _syncBaseLayer(a, k, propsOf(a).get(symbolOfLua(k))?.value);
      },
      5 => (PropSet _, int _) => _applySceneTimeScale(a),
      _ => (PropSet _, int _) => _cameraPush(a),
    };
    return snapFn(fn, 'game.agentKey', [this, a, kind, arg]);
  }

  /// [_agentKey] for snapshots (the recipe's factory).
  EngineKeyCallback snapAgentKey(GameAgent a, int kind, int arg) =>
      _agentKey(a, kind, arg);

  /// A scene agent's "Scene Time Scale" onto its scene.
  void _applySceneTimeScale(GameAgent a) {
    if (propsOf(a).get(symbolOfLua('Scene Time Scale'))?.value
        case final num v) {
      a.scene.timeScale = f32(v.toDouble());
    }
  }

  /// [scene]'s time scale, as a controller's root reads it
  /// (`ControllerSetScene`; a snapshot's recipe).
  static double Function() sceneScaleOf(GameScene scene) =>
      snapFn(() => scene.timeScale, 'game.sceneScale', [scene]);

  /// The Location Info callback (0x4ebfa0): re-parents the node and sets
  /// its local transform. An attachment agent that isn't live detaches the
  /// node to the scene root (0x6d8de0 finds no node; 0x4ebfa0 → 0x6b1fd0)
  /// with the info's transform.
  void _locationChanged(GameAgent a, PropSet set, int key) {
    if (!a.alive) return;
    final v = set.get(key)?.value;
    if (v is! Map) return;
    final to = v['mAttachmentAgent'] as String? ?? '';
    final p = to.isEmpty ? null : scenes.findAgent(to);
    // A target no scene has (an unresolved chore name such as "default")
    // is a data or remap problem worth seeing headless too.
    if (p == null && to.isNotEmpty && _missingAttach.add('${a.name}>$to')) {
      log('${a.name}: Location Info attach target $to not found (detached)');
    }
    final node = switch (p == null ? null : v['mAttachmentNode']) {
      {r'$sym': final String h} when h.length == 16 =>
        int.parse(h.substring(0, 8), radix: 16) << 32 |
            int.parse(h.substring(8), radix: 16),
      _ => 0,
    };
    // A chore's transient attach released (the cut ended) lands here too,
    // with the fallback's value (the stored Location Info, else the scene
    // file's): the node snaps to that placement; no world transform is
    // kept [ORACLE 2026-10-18, 0x4ebfa0].
    final t = v['mInitialLocalTransform'];
    List<double> l(Object? x) => [
      for (final e in (x as List? ?? const [])) (e as num).toDouble(),
    ];
    final r = t is Map ? l(t['mRot']) : const <double>[];
    final tr = t is Map ? l(t['mTrans']) : const <double>[];
    a.attachTo(p, node: node);
    if (tr.length == 3) a.position = tr;
    if (r.length == 4) a.rotation = r;
    // Applied once, here: the runtime world mustn't re-apply it later.
    if (LocationInfo.parse(v) case final li?) {
      runtime.world.noteLocation(a.name, p == null ? li.detached : li);
    }
  }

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

  void _hook(String name, GameScene s) {
    final fn = lua.vm.globals.get(name);
    if (fn is LuaFunction) lua.sm.start(fn, [lua.sceneTable(s)]);
  }
}

/// Whether a choice is keyed "Choice - Default" (the timeout's pick).
bool _isDefault(FlowChild c) {
  final crc = symbolOfLua('Choice - Default');
  return (c.props.user?.props ?? const <FlowProp>[]).any(
    (p) => p.key.crc == crc && p.value == true,
  );
}

/// A registered choice's "Choice Display Text" language id (its
/// presentation set: its own, or a visited case's), if it has one.
int? _displayTextId(ChoiceInstance c) {
  final v = c.presentation?[kChoiceDisplayText]?.value;
  if (v is Map && v['mID'] is num) return (v['mID'] as num).toInt();
  return null;
}

/// The session's slice: a chore the converter's data can't load plays as a
/// missing one, logged once by name, instead of failing the frame.
/// The session's slice class (snapshots register its codec by it).
Type sessionSliceType() => _SessionSlice;

class _SessionSlice extends SliceIndex {
  _SessionSlice(super.root, this._log);
  final void Function(String) _log;
  final _bad = <String>{};

  @override
  ChoreData? chore(String file) {
    try {
      return super.chore(file);
    } on FormatException catch (e) {
      if (_bad.add(file.toLowerCase())) {
        _log('ScriptError: $file: unreadable chore: ${e.message}');
      }
      return null;
    }
  }
}

/// The runtime world's anchors are the session's agent nodes (the exe's one
/// node per agent): chore movers write them, Lua's setters move them.
class _SessionNodes implements AgentNodes {
  _SessionNodes(this.s);
  final GameSession s;

  GameAgent? _live(String agent) {
    final a = s.scenes.findAgent(agent);
    return a != null && a.alive ? a : null;
  }

  @override
  JointValue? anchor(String agent) {
    final a = _live(agent);
    if (a == null) return null;
    // Straight from the node's lists (the same values localPos/localQuat
    // wrap; perf4: two fewer objects per read).
    final p = a.position, q = a.rotation;
    return JointValue(
      Quaternion(q[0], q[1], q[2], q[3]),
      Vector3(p[0], p[1], p[2]),
    );
  }

  @override
  void setAnchor(String agent, JointValue v) {
    final a = _live(agent);
    if (a == null) return;
    final t = v.translation, r = v.rotation;
    a.localPos = Vec(f32(t.x), f32(t.y), f32(t.z));
    a.localQuat = Quat(f32(r.x), f32(r.y), f32(r.z), f32(r.w));
  }
}

/// How the PC cursor draws (REPORT-ui-traces (d)): a [size]² window-pixel
/// quad whose top-left is (mouse x + [offsetX], mouse y − [offsetY]),
/// tinted by [color] (RGBA), no depth, after every scene.
class CursorLook {
  const CursorLook({
    required this.texture,
    required this.size,
    required this.offsetX,
    required this.offsetY,
    required this.color,
  });

  /// The texture's stem (`ui_cursor_default`; the slice's
  /// `textures/<stem>.png`).
  final String texture;
  final double size, offsetX, offsetY;
  final List<double> color;
}

/// One agent's slot-0 texture instances as the Shader* calls left them
/// (docs/formats/visual.md: 0x7386d0, 0x73a7c0, 0x73a950, 0x7383c0): an
/// instance is known by its own (original) texture stem.
class TextureOverrides {
  final _by = <String, String>{};
  String? _all;
  final _hidden = <String>{};

  void snapWrite(SnapWriter w) {
    w
      ..map(_by, w.str, w.str)
      ..strOrNull(_all)
      ..strs(_hidden);
  }

  void snapRead(SnapReader r) {
    r.mapInto(_by, r.str, r.str);
    _all = r.strOrNull();
    r.setInto(_hidden, r.str);
  }

  static String stemOf(String texture) {
    final dot = texture.lastIndexOf('.');
    return dot < 0 ? texture : texture.substring(0, dot);
  }

  /// The texture the instance of [stem] draws with (a stem).
  String textureFor(String stem) =>
      _by[stemOf(stem).toLowerCase()] ?? _all ?? stem;

  /// Whether the sets drawn with [stem]'s instance are hidden.
  bool hidden(String stem) => _hidden.contains(stemOf(stem).toLowerCase());

  /// `ShaderOverrideTexture(a, old, new)`.
  void override(String old, String texture) =>
      _by[stemOf(old).toLowerCase()] = stemOf(texture);

  /// `ShaderOverrideAllTextures(a, new)`: every instance.
  void overrideAll(String texture) {
    _by.clear();
    _all = stemOf(texture);
  }

  /// `ShaderRestoreAllTextures(a)`: every instance back to its own.
  void restoreAll() {
    _by.clear();
    _all = null;
  }

  /// `ShaderHideTexture(a, tex, hide)`.
  void hide(String texture, bool hide) {
    final k = stemOf(texture).toLowerCase();
    hide ? _hidden.add(k) : _hidden.remove(k);
  }
}

/// A shipped debug menu button (DebugMenu_AddButton): its grid place, label,
/// the scene script it loads (null for a heading) and the Lua it runs first.
class DebugMenuEntry {
  const DebugMenuEntry(
    this.column,
    this.row,
    this.text,
    this.script,
    this.command,
  );
  final int column, row;
  final String text;
  final String? script, command;
}
