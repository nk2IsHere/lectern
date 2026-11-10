// Scene, agent-lookup and script-loading bindings.
import 'package:mcsm_lua/mcsm_lua.dart';

import '../lua/objects.dart';
import '../scenes/scenes.dart';
import '../session/session.dart';

/// `SceneOpen`, `SceneAdd`, `SceneRemove`, the scene queries,
/// `SceneAddOnCameraChangeCallback`, `EngineAddOnAgentSetupCallback`,
/// `LoadScript`, `AgentFind`, `AgentGetName`, `ResourceGetName`.
void bindSceneApi(LuaContext ctx) {
  final s = ctx.session;
  final b = ctx.api.bind;

  String? str(LuaThread L, int i) => L.toStr(i);
  bool truthy(Object? v) => v != null && v != false;

  (String, String) queued(LuaThread L, {required bool open}) {
    final n = L.getTop();
    final name = str(L, 1) ?? '';
    final code = sceneCode(
      name,
      n,
      L.arg(2),
      n >= 3 ? str(L, 3) : null,
      open: open,
    );
    L.setTop(0);
    return (name, code);
  }

  // ScenePreload(scene, timeNeeded, sceneNeeded, block) (Preload.lua
  // Preload_Scene): the scene is queued for the player's
  // host to load ahead of its open, and its entry dialog's chores
  // (`Scene - Dialog` / `Scene - Dialog Node`) go to the preloader.
  b('ScenePreload', (L) {
    final name = str(L, 1);
    // S2's Preload_Scene passes a callback for the preload's end, which
    // the reference makes the end of the call's frame (s2/bindings.md
    // "Scene swaps").
    final done = L.arg(5);
    L.setTop(0);
    if (done is LuaFunction && s.runtime.engine.minecraft2) {
      s.season2.preloadCallbacks.add(done);
    }
    if (name == null) return 0;
    final scene = s.scenes.scene(name);
    if (scene == null) return 0;
    if (!s.preloadRequests.any(
      (r) => r.toLowerCase() == scene.name.toLowerCase(),
    )) {
      s.preloadRequests.add(scene.name);
    }
    final p = s.preloader;
    p?.scene(scene.name);
    p?.scenePackage(scene.name);
    // S2: its agents' mesh and material reads ahead of its add.
    if (s.slice.jobs case final pool? when p != null) {
      s.s2MaterialRuntime?.preloadScene(scene.name, pool, p.defer);
    }
    s.s2ReadAheadFrom(scene.name);
    final entry = s.slice.agent(scene.name, scene: scene.name);
    if (p == null || entry == null) return 0;
    final dlg = s.slice.agentValueOf(entry, 'Scene - Dialog');
    final node = s.slice.agentValueOf(entry, 'Scene - Dialog Node');
    final d = ctx.dlgOf(dlg is Map ? dlg['file'] : dlg);
    final start = node is String ? ctx.dlgStartOf(node) : null;
    if (d == null || start == null) return 0;
    final (n, child) = s.dlg.resolve(d, start);
    p.dialog(d, n, child);
    return 0;
  });
  // SoundStartMusicDriftForSceneChange(scene): the scene's music track
  // drifts (+0x3c) until the scene is gone. The scene is any scene argument:
  // Game.lua's EndScene passes the scene object SceneFind returned, so a
  // name-only lookup would let no music drift across a dialog's scene change
  // (see formats/telltale/sound-runtime.md, "Pause").
  b('SoundStartMusicDriftForSceneChange', (L) {
    final scene = ctx.toScene(L.arg(1));
    L.setTop(0);
    if (scene != null) s.musicDrift.add(scene.name);
    return 0;
  });
  b('SceneOpen', (L) {
    final (name, code) = queued(L, open: true);
    final pre = ctx.vm.globals.get('EngineOnScenePreOpen');
    if (pre is LuaFunction) ctx.sm.pcallMain(pre, [name]);
    s.scenes.open(name, code);
    if (s.scenes.scene(name) case final sc?) s.s2ReadAheadFrom(sc.name);
    return 0;
  });
  b('SceneAdd', (L) {
    final (name, code) = queued(L, open: false);
    s.scenes.add(name, code);
    if (s.scenes.scene(name) case final sc?) s.s2ReadAheadFrom(sc.name);
    return 0;
  });
  b('SceneRemove', (L) {
    final name = L.arg(1);
    if (name is String) s.scenes.remove(name);
    return 0;
  });
  // SceneFind: the Handle<Scene> (loaded; need not be active), or nil.
  b('SceneFind', (L) {
    final v = L.arg(1);
    final sc = v is String ? s.scenes.scene(v) : ctx.toScene(v);
    L.setTop(0);
    L.push(sc == null ? null : ctx.sceneTable(sc));
    return 1;
  });
  b('SceneIsActive', (L) {
    L.push(ctx.toScene(L.arg(1))?.active ?? false);
    return 1;
  });
  b('SceneHide', (L) {
    final sc = ctx.toScene(L.arg(1));
    if (sc != null) sc.hidden = truthy(L.arg(2));
    return 0;
  });
  b('SceneIsHidden', (L) {
    L.push(ctx.toScene(L.arg(1))?.hidden);
    return 1;
  });
  b('SceneGetBottomScene', (L) {
    final sc = s.scenes.bottomScene;
    L.push(sc == null ? null : ctx.sceneTable(sc));
    return 1;
  });
  b('SceneGetActiveSceneNames', (L) {
    final withExt = truthy(L.arg(1));
    final t = LuaTable();
    final active = s.scenes.active;
    for (var i = 0; i < active.length; i++) {
      // Without `true` the exe repeats the head's name (see formats/telltale/
      // engine-api/scenes.md, "Open, add and remove").
      t.setInt(i + 1, luaString((withExt ? active[i] : active[0]).name));
    }
    L.push(t);
    return 1;
  });
  b('SceneGetSceneAgent', (L) {
    final sc = ctx.toScene(L.arg(1));
    final agent = sc == null ? null : s.scenes.lastSceneAgent(sc);
    L.push(agent == null ? null : ctx.agentTable(agent));
    return 1;
  });
  b('SceneGetAgents', (L) {
    final sc = ctx.toScene(L.arg(1));
    final t = LuaTable();
    var i = 1;
    for (final a in sc?.agents ?? const <GameAgent>[]) {
      t.setInt(i++, ctx.agentTable(a));
    }
    L.push(t);
    return 1;
  });
  b('SceneAddOnCameraChangeCallback', (L) {
    final sc = ctx.toScene(L.arg(1));
    final fn = str(L, 2);
    if (sc != null && fn != null) sc.cameraCallbacks.add(fn);
    return 0;
  });
  b('EngineAddOnAgentSetupCallback', (L) {
    final fn = L.arg(1);
    if (fn is LuaFunction) ctx.agentSetupCallbacks.add(fn);
    return 0;
  });
  b('LoadScript', (L) {
    final name = str(L, 1);
    if (name != null) s.loadScript(name);
    return 0;
  });
  b('AgentFind', (L) {
    final crc = ctx.objects.symbols.luaToSymbol(L.arg(1));
    final a = crc == 0 ? null : _findBySymbol(s, L.arg(1), crc);
    L.push(a == null ? null : ctx.agentTable(a));
    return 1;
  });
  b('AgentGetName', (L) {
    L.push(luaString(ctx.toAgent(L.arg(1))?.name ?? ''));
    return 1;
  });
  b('ResourceGetName', (L) {
    final v = L.arg(1);
    final h = ctx.objects.handleOf(v);
    final String? name;
    if (h != null) {
      name = h.file == null ? null : s.resourceName(h.file!);
    } else if (v is String || v is double) {
      name = s.resourceName(str(L, 1)!);
    } else {
      name = null;
    }
    L.push(name == null ? null : luaString(name));
    return 1;
  });
}

/// `Agent::Find` by Symbol: a string or number names the agent; a Symbol
/// userdata matches a live agent's name Symbol.
GameAgent? _findBySymbol(GameSession s, Object? arg, int crc) {
  if (arg is String) return s.scenes.findAgent(arg);
  for (final sc in s.scenes.active) {
    for (final a in sc.agents) {
      if (symbolOfLua(a.name) == crc) return a;
    }
  }
  return null;
}
