// Scene, agent-lookup and script-loading bindings (REPORT-engine Q5,
// REPORT-api-engine §A/§B).
import 'package:mcsm_lua/mcsm_lua.dart';

import '../lua/objects.dart';
import '../scenes.dart';
import '../session.dart';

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

  b('SceneOpen', (L) {
    final (name, code) = queued(L, open: true);
    final pre = ctx.vm.globals.get('EngineOnScenePreOpen');
    if (pre is LuaFunction) ctx.sm.pcallMain(pre, [name]);
    s.scenes.open(name, code);
    return 0;
  });
  b('SceneAdd', (L) {
    final (name, code) = queued(L, open: false);
    s.scenes.add(name, code);
    return 0;
  });
  b('SceneRemove', (L) {
    final name = L.arg(1);
    if (name is String) s.scenes.remove(name);
    return 0;
  });
  // SceneFind (0x73b8c0): the Handle<Scene> (loaded; need not be active),
  // or nil (REPORT-api-rest A).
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
      // Without `true` the exe repeats the head's name (SceneGetActiveSceneNames
      // 0x73b0a0; REPORT-engine Q5).
      t.setInt(i + 1, luaString((withExt ? active[i] : active[0]).name));
    }
    L.push(t);
    return 1;
  });
  b('SceneGetSceneAgent', (L) {
    final sc = ctx.toScene(L.arg(1));
    GameAgent? agent;
    for (final a in sc?.agents ?? const <GameAgent>[]) {
      if (a.name.toLowerCase() == sc!.name.toLowerCase()) agent = a;
    }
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
