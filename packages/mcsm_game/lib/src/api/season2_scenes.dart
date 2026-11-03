// S2's scene, walk and property bindings on the treasure room's path,
// traced in Minecraft2.exe (formats/s2/bindings.md "On the treasure room's
// path"). Bound for S2 sessions only.
import 'package:mcsm_lua/mcsm_lua.dart';

import '../lua/objects.dart';
import '../scenes/scenes.dart';
import '../session/session.dart';

/// What S2's engine keeps beside S1's for these bindings.
class Season2State {
  /// Each added scene's agent priority (SceneAddWithOptions'
  /// `agentPriority`, 1000 unless given), by lower-cased name.
  final agentPriority = <String, int>{};

  /// The walk-animation component's running byte (AgentSetRunning).
  final running = <GameAgent>{};

  /// The engine's free-walk flag (SetFreewalkEnabled).
  bool freewalk = false;
}

void bindSeason2Scenes(LuaContext ctx) {
  final s = ctx.session;
  final st = s.season2;
  final b = ctx.api.bind;

  // The top camera of the scene's first camera layer (the bottom of its
  // layer list), where SceneGetCamera answers the top layer's: the Lua
  // layer the scene's start pushed, so a chore's camera never answers.
  b('SceneGetSceneCamera', (L) {
    final sc = ctx.toScene(L.arg(1));
    L.setTop(0);
    GameAgent? cam;
    for (final c in sc?.cameraLayer ?? const <GameAgent>[]) {
      if (c.alive) {
        cam = c;
        break;
      }
    }
    L.push(cam == null ? null : ctx.agentTable(cam));
    return 1;
  });

  // SceneAdd's helper with an options table: `agentPriority` (1000 when
  // absent), `callCallbacks` and `async`; the entry function and its
  // argument follow the table. An async add opens as a plain add here.
  b('SceneAddWithOptions', (L) {
    final n = L.getTop();
    final name = L.toStr(1) ?? '';
    final opts = L.arg(2);
    var prio = 1000;
    if (opts is LuaTable) {
      final p = opts.get('agentPriority');
      if (p is double) prio = p.truncate();
    }
    final code = sceneCode(
      name,
      n >= 3 ? n - 1 : 1,
      L.arg(3),
      n >= 4 ? L.toStr(4) : null,
      open: false,
    );
    L.setTop(0);
    st.agentPriority[sceneFileName(name).toLowerCase()] = prio;
    s.scenes.add(name, code);
    return 0;
  });
  b('SceneGetAgentPriority', (L) {
    final sc = ctx.toScene(L.arg(1));
    L.setTop(0);
    if (sc == null) return 0;
    L.push((st.agentPriority[sc.name.toLowerCase()] ?? 1000).toDouble());
    return 1;
  });
  b('SceneSetAgentPriorities', (L) {
    final t = L.arg(1);
    L.setTop(0);
    if (t is! LuaTable) return 0;
    Object? k;
    while (true) {
      final next = t.next(k);
      if (next == null) break;
      k = next.$1;
      final sc = ctx.toScene(k);
      final v = next.$2;
      if (sc != null && v is double) {
        st.agentPriority[sc.name.toLowerCase()] = v.truncate();
      }
    }
    return 0;
  });

  // The byte the walk animation reads to pick run cycles; Navigate's own
  // Lua swaps the walk props.
  b('AgentSetRunning', (L) {
    final a = ctx.toAgent(L.arg(1));
    final on = L.arg(2) != null && L.arg(2) != false;
    L.setTop(0);
    if (a != null) on ? st.running.add(a) : st.running.remove(a);
    return 0;
  });
  b('SetFreewalkEnabled', (L) {
    st.freewalk = L.arg(1) != null && L.arg(1) != false;
    L.setTop(0);
    return 0;
  });
  b('GetFreewalkEnabled', (L) {
    L.setTop(0);
    L.push(st.freewalk);
    return 1;
  });

  // AgentImportAgentPropertyKeyValues(to, from, prop): every key of the
  // property set [prop] (its parents' too) takes from's value on to.
  b('AgentImportAgentPropertyKeyValues', (L) {
    final to = ctx.toAgent(L.arg(1)), from = ctx.toAgent(L.arg(2));
    final keys = ctx.toPropSet(L.arg(3))?.keys() ?? const <int>[];
    L.setTop(0);
    if (to == null || from == null) return 0;
    final src = s.agentProps(from.name), dst = s.agentProps(to.name);
    for (final k in keys) {
      final v = src.get(k);
      if (v != null) dst.set(k, v.value);
    }
    return 0;
  });
}
