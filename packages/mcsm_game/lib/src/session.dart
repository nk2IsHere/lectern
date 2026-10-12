// The game session: a slice, its runtime, the dialog manager, the scenes and
// the Lua state the game scripts run in, with LoadScript's reset (REPORT-engine
// Q5 "LoadScript", ScriptManager_Init 0x51bfd0).
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_flow/mcsm_flow.dart' hide f32;
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_lua_native/mcsm_lua_native.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';

import 'api/frame.dart';
import 'api/registry.dart';
import 'api/scenes.dart';
import 'api/threads.dart';
import 'lua/objects.dart';
import 'lua/script_manager.dart';
import 'lua/slice_host.dart';
import 'scenes.dart';
import 'session_flow_host.dart';

/// One Lua state with its engine side: rebuilt by every LoadScript reset.
class LuaContext {
  LuaContext(this.session) {
    vm = LuaVm(
      profile: LuaProfile.gameApp,
      host: session.luaHost,
      compiler: const NativeLuaCompiler(),
    );
    sm = ScriptManager(
      vm,
      frameNumber: () => session.frame,
      flushCounter: () => session.runtime.props.counter,
      log: session.log,
    );
    objects = LuaObjects(vm)..properties = _Properties(this);
    api = EngineApi(vm, sm, log: session.log)
      ..registerAll(session.engineNames);
    bindThreadApi(vm, sm, frameTime: () => session.dt, bind: api.bind);
    bindSceneApi(this);
    bindFrameApi(this);
  }

  final GameSession session;
  late final LuaVm vm;
  late final ScriptManager sm;
  late final LuaObjects objects;
  late final EngineApi api;

  /// `EngineAddOnAgentSetupCallback` refs, in registration order.
  final agentSetupCallbacks = <Object>[];

  final _agentProps = <String, HandleRef>{};

  /// An agent's Lua table: `{__ScriptObject, mProps}`, no metatable.
  LuaTable agentTable(GameAgent a) => objects.cache.push(
    a,
    fields: {'mProps': objects.handleTable(agentPropsRef(a.name))},
  );

  /// The agent's props handle (one per name; the set persists across scene
  /// closes).
  HandleRef agentPropsRef(String name) => _agentProps.putIfAbsent(
    name.toLowerCase(),
    () => HandleRef.owned(
      symbolOfLua('$name.prop'),
      '$name.prop',
      session.agentProps(name),
    ),
  );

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

  /// Loads a script resource and runs it on the main state (a pcall);
  /// false when it isn't there or doesn't load.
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
    sm.pcallMain(fn, const []);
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
    if (s == null) return;
    final crc = ctx.objects.symbols.luaToSymbol(key);
    final cur = s.get(crc);
    if (cur == null) return;
    final (ok, v) = ctx.objects.toTyped(cur.type, value);
    if (ok) s.set(crc, v);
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
  }) : slice = SliceIndex(slicePath),
       log = log ?? ((_) {}) {
    luaHost = SliceLuaHost(slicePath, log: this.log);
    final api = File('$slicePath/engine_api.json');
    engineNames = api.existsSync()
        ? (jsonDecode(api.readAsStringSync()) as List).cast<String>()
        : const [];
    runtime = Runtime(slice);
    dlg = DlgManager(SessionFlowHost(this));
    scenes = SceneManager(slice, this);
    lua = _newLua();
  }

  final SliceIndex slice;
  final void Function(String) log;

  /// Called with every new Lua state, after the engine bindings and before
  /// any script runs (tests and tools add globals here).
  final void Function(LuaContext)? onNewLua;
  late final SliceLuaHost luaHost;

  /// The engine's registered Lua names (the slice's `engine_api.json`).
  late final List<String> engineNames;
  late final Runtime runtime;
  late final DlgManager dlg;
  late final SceneManager scenes;
  late LuaContext lua;

  /// The frame number and the frame's dt.
  int frame = 0;
  double dt;

  /// Σ dt (`GetTotalTime`, Time conditions).
  double clock = 0;

  String? _pendingScript;

  /// The frame step running now (`controllers`, `flush1`, …, `render`;
  /// empty between frames) and a hook called as each starts.
  String phase = '';
  void Function(String phase)? onPhase;

  /// `SetDoPostUpdateScriptCall` (`[0xe02d51]`).
  bool postUpdate = false;

  /// `RenderDelay` frames left (render bookkeeping).
  int renderDelay = 0;

  /// Agents created at run time, set up at frame step 9.
  final pendingSetup = <GameAgent>[];

  /// An agent's property set: created from the slice's data on first use,
  /// kept for the session (INFERRED: the props resource outlives the agent).
  PropSet agentProps(String name) {
    final a = slice.agent(name);
    final s = runtime.props.agent(a?.name ?? name);
    if (a != null && s.ownKeys.isEmpty && s.parents.isEmpty) {
      runtime.fillAgentSet(s, a.json);
    }
    return s;
  }

  /// A loadable resource's stored file name (with extension), or null:
  /// scenes, `.prop` sets, chores and scripts the slice has.
  String? resourceName(String name) {
    final lower = name.toLowerCase();
    if (lower.endsWith('.scene')) return scenes.sceneExact(name)?.name;
    if (lower.endsWith('.prop')) {
      return runtime.props.resource(name) == null ? null : name;
    }
    if (lower.endsWith('.chore')) return slice.chore(name) == null ? null : name;
    if (lower.endsWith('.lua')) {
      return luaHost.readResource(name) == null ? null : name;
    }
    return null;
  }

  LuaContext _newLua() {
    final ctx = LuaContext(this);
    onNewLua?.call(ctx);
    return ctx;
  }

  void _step(String p) {
    phase = p;
    onPhase?.call(p);
  }

  /// One frame (0x655f90; REPORT-engine Q1). [step] replaces the frame's
  /// dt.
  void tick([double? step]) {
    frame++;
    if (step != null) dt = step;
    clock = f32(clock + dt);
    _step('controllers');
    runtime.advanceControllers(dt);
    if (dt <= 0) {
      phase = '';
      return;
    }
    _step('flush1');
    flush();
    _step('input');
    _step('flush2');
    flush();
    _step('scenes');
    scenes.process(dt);
    _step('agentSetup');
    if (pendingSetup.isNotEmpty) {
      final agents = [...pendingSetup];
      pendingSetup.clear();
      agents.forEach(setUpAgent);
      flush();
    }
    _step('scripts');
    scriptManagerStep();
    _step('flush3');
    flush();
    _step('flush4');
    flush();
    _step('chores');
    runtime.updateChores();
    _step('apply');
    runtime.applyChoreProperties();
    _step('flush5');
    flush();
    _step('triggers');
    _step('periodics');
    dlg.update();
    runtime.idle.step(dt);
    _step('postUpdate');
    if (postUpdate) {
      final fn = lua.vm.globals.get('EnginePostUpdate');
      if (fn is LuaFunction) lua.sm.pcallMain(fn, const []);
    }
    _step('flush6');
    flush();
    _step('render');
    runtime.updateWorld();
    if (renderDelay > 0) renderDelay--;
    phase = '';
  }

  /// A property-callback flush (0x42d460): Lua callbacks run as new threads
  /// with the key Symbol and the value re-read now.
  void flush() => runtime.props.flush((set, key, fn) {
    if (fn is EngineKeyCallback) return fn(set, key);
    final v = set.get(key);
    lua.sm.start(fn, [
      lua.objects.symbols.push(key),
      v == null ? null : lua.objects.pushTyped(v.type, v.value),
    ]);
  });

  /// Runs [src] on the main state (a main pcall).
  void runMain(String src) => lua.sm.pcallMain(
    lua.vm.load(Uint8List.fromList(latin1.encode(src)), '=main'),
    const [],
  );

  /// `LoadScript`: the reset runs at the next ScriptManager update.
  void loadScript(String name) => _pendingScript = name;

  /// Frame step 11's script part: the pending LoadScript reset, then the
  /// thread walk.
  void scriptManagerStep() {
    final name = _pendingScript;
    if (name != null) {
      _pendingScript = null;
      _reset(name);
    }
    lua.sm.walk(dt);
  }

  /// `ScriptManager_Init(1,1)`: shutdown (input maps off, engine refs and
  /// threads dropped), a new state, `_engine.lua`, `_system.lua`, the
  /// globals, then [script] on the main state. A LoadScript issued in here
  /// waits for the next update.
  void _reset(String script) {
    lua.sm.doString('InputMapperDeactivateAll()');
    runtime.props.clearCallbacks();
    dlg.callbacks.clear();
    for (final s in scenes.scenes) {
      s.cameraCallbacks.clear();
    }
    lua.sm.killAll();
    lua = _newLua();
    lua.runFile('_engine.lua');
    lua.runFile('_system.lua');
    lua.vm.globals
      ..set('loaded', false)
      ..set('sceneOpenedFromTool', false);
    lua.runFile(script.contains('.') ? script : '$script.lua');
  }

  // --- SceneHooks -------------------------------------------------------------

  @override
  void stopAllDialogs() => dlg.stopAll();

  @override
  void setUpAgent(GameAgent a) {
    for (final fn in [...lua.agentSetupCallbacks]) {
      lua.sm.pcallMain(fn, [lua.agentTable(a)]);
    }
  }

  @override
  void destroyAgent(GameAgent a) => lua.objects.cache.kill(a);

  @override
  void runSceneCode(String code) {
    if (code.isNotEmpty) lua.sm.doString(code);
  }

  @override
  void sceneOpenFinished(GameScene s) =>
      _hook('EngineOnSceneOpenFinished', s);

  @override
  void sceneAddFinished(GameScene s) => _hook('EngineOnSceneAddFinished', s);

  void _hook(String name, GameScene s) {
    final fn = lua.vm.globals.get(name);
    if (fn is LuaFunction) lua.sm.start(fn, [lua.sceneTable(s)]);
  }
}
