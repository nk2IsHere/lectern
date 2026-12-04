// Scene, agent-lookup and script-loading bindings.
import 'dart:convert';
import 'dart:typed_data';

import 'package:mcsm_lua/mcsm_lua.dart';

import '../lua/objects.dart';
import '../scenes/scenes.dart';
import '../scenes/schedule.dart';
import '../scenes/season.dart' show GameExe;
import '../session/session.dart';

/// `SceneOpen`, `SceneAdd`, `SceneRemove`, the scene queries,
/// `SceneAddOnCameraChangeCallback`, `EngineAddOnAgentSetupCallback`,
/// `LoadScript`, `AgentFind`, `AgentGetName`, `ResourceGetName`.
// alloc-setup: binds once; its closures are what the scripts call.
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
    // Preload.lua's timeNeeded: the seconds until the scene shows.
    final needed = switch (L.arg(2)) {
      final num t => t.toDouble(),
      _ => 0.0,
    };
    L.setTop(0);
    if (done is LuaFunction && s.runtime.engine.rules.preloadEndCallbacks) {
      s.preloadCallbacks.add(done);
    }
    if (name == null) return 0;
    // A scene not added yet is scheduled by its name.
    s.scheduler?.scene(name, s.clock, s.clock + needed, NeedSource.preload);
    final scene = s.scenes.scene(name);
    if (scene == null) return 0;
    if (!s.preloadRequests.any(
      (r) => r.toLowerCase() == scene.name.toLowerCase(),
    )) {
      s.preloadRequests.add(scene.name);
    }
    final p = s.preloader;
    p?.scene(scene.name);
    p?.scenePackage(scene.name, added: true);
    // Its agents' mesh and material reads ahead of its add (T3 materials).
    if (s.slice.jobs case final pool? when p != null) {
      s.materialRuntime?.preloadScene(scene.name, pool, p.defer);
    }
    s
      ..readAheadFrom(scene.name)
      ..readBoundsAhead(scene.name);
    final entry = s.slice.agent(scene.name, scene: scene.name);
    if ((p == null && s.scheduler == null) || entry == null) return 0;
    final dlg = s.slice.agentValueOf(entry, 'Scene - Dialog');
    final node = s.slice.agentValueOf(entry, 'Scene - Dialog Node');
    final d = ctx.dlgOf(dlg is Map ? dlg['file'] : dlg);
    final start = node is String ? ctx.dlgStartOf(node) : null;
    if (d == null || start == null) return 0;
    final (n, child) = s.dlg.resolve(d, start);
    // Its agents are the scene's, not live before its add.
    p?.dialog(d, n, child, scene: scene.name);
    if ((n?.id ?? child?.link.id) case final id?) {
      s.scheduler?.node(d.dlog, id, s.clock, NeedSource.preload, lead: needed);
    }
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
    if (s.scenes.scene(name) case final sc?) s.readAheadFrom(sc.name);
    return 0;
  });
  b('SceneAdd', (L) {
    final (name, code) = queued(L, open: false);
    s.scenes.add(name, code);
    if (s.scenes.scene(name) case final sc?) s.readAheadFrom(sc.name);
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

  // `Agent::Find(name, scene)`: the agent of that name in that scene, as
  // AgentFind is for the open scenes (formats/s2/bindings.md, "On the
  // treasure room's path"). The name becomes a Symbol, so case does not
  // count: ui_panicMeter's scene agent is ui_panicmeter, which the sea
  // temple's light composer finds by its scene's name.
  GameAgent? inScene(LuaThread L) {
    final crc = ctx.objects.symbols.luaToSymbol(L.arg(1));
    final sc = ctx.toScene(L.arg(2));
    if (crc == 0 || sc == null) return null;
    final name = L.arg(1);
    final lower = name is String ? name.toLowerCase() : null;
    for (final a in sc.agents) {
      if (lower != null ? a.nameLower == lower : a.nameSymbol == crc) {
        return a;
      }
    }
    return null;
  }

  // Traced in Minecraft2.exe only (formats/s2/bindings.md); on another exe
  // the names keep the bindings above or their stubs.
  final mc2 = ctx.api.tracedIn(GameExe.minecraft2);
  mc2('AgentFindInScene', (L) {
    final a = inScene(L);
    L.setTop(0);
    L.push(a == null ? null : ctx.agentTable(a));
    return 1;
  });
  mc2('AgentExistsInScene', (L) {
    final a = inScene(L);
    L.setTop(0);
    L.push(a != null);
    return 1;
  });
  // The agent's properties in that scene's own set, as
  // AgentGetSceneProperties has them for a live agent; the scene is a
  // resource handle, so a scene that is not open answers from its file
  // (Game_AddScene asks before adding one) [ORACLE2 ep201 new game].
  // GameApp.exe answers the same [ORACLE ep101 adv_forestTreehouse].
  ctx.api.bind('SceneGetAgentSceneProps', (L) {
    final a1 = L.arg(1);
    final sc = ctx.toScene(a1);
    final v = L.arg(2);
    final name = v is String ? v : ctx.toAgent(v)?.name;
    L.setTop(0);
    GameAgent? a;
    for (final x in sc?.agents ?? const <GameAgent>[]) {
      if (x.name == name) a = x;
    }
    if (a != null) {
      L.push(ctx.propSetTable(s.runtime.agentSceneSet(a.name, entry: a.data)));
      return 1;
    }
    final low = name?.toLowerCase();
    final entry = sc == null || sc.active || low == null
        ? null
        : sc.agentData.where((d) => d.nameLower == low).firstOrNull;
    if (entry == null) {
      L.push(null);
      return 1;
    }
    final set = s.runtime.agentSceneSet(entry.name, entry: entry);
    if (set.ownKeys.isEmpty && set.parents.isEmpty) {
      s.runtime.fillAgentSet(set, entry.json);
    }
    L.push(ctx.propSetTable(set));
    return 1;
  });
  // The top camera of the scene's first camera layer (the bottom of its
  // layer list), where SceneGetCamera answers the top layer's: the Lua
  // layer the scene's start pushed, so a chore's camera never answers.
  mc2('SceneGetSceneCamera', (L) {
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
  mc2('SceneAddWithOptions', (L) {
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
    final key = sceneFileName(name).toLowerCase();
    if ((s.agentPriority[key] ?? 1000) != prio) {
      s.agentPriority[key] = prio;
      s.scenes.agentPrioritiesChanged();
    }
    s.scenes.add(name, code);
    if (s.scenes.scene(name) case final sc?) s.readAheadFrom(sc.name);
    return 0;
  });
  mc2('SceneGetAgentPriority', (L) {
    final sc = ctx.toScene(L.arg(1));
    L.setTop(0);
    if (sc == null) return 0;
    L.push((s.agentPriority[sc.name.toLowerCase()] ?? 1000).toDouble());
    return 1;
  });
  mc2('SceneSetAgentPriorities', (L) {
    final t = L.arg(1);
    L.setTop(0);
    if (t is! LuaTable) return 0;
    Object? k;
    var changed = false;
    while (true) {
      final next = t.next(k);
      if (next == null) break;
      k = next.$1;
      final sc = ctx.toScene(k);
      final v = next.$2;
      // A negative priority or the scene's own is left (the exe's test).
      if (sc != null && v is double && v >= 0) {
        final key = sc.name.toLowerCase();
        if ((s.agentPriority[key] ?? 1000) != v.truncate()) {
          s.agentPriority[key] = v.truncate();
          changed = true;
        }
      }
    }
    if (changed) s.scenes.agentPrioritiesChanged();
    return 0;
  });
  // SceneRemoveAsync(scene [, callback]): the remove queue's entry with its
  // async flag; the queue's processing takes the scene out of the active
  // list at once and destroys its agents over the next frames, then calls
  // the callback (formats/s2/bindings.md "Scene swaps"). The agents go at
  // the next processing; the callback runs once the scene has left the
  // active list, from a thread of its own.
  mc2('SceneRemoveAsync', (L) {
    final name = L.toStr(1);
    final cb = L.arg(2);
    L.setTop(0);
    if (name == null) return 0;
    s.scenes.removeAsync(name);
    if (cb is LuaFunction) {
      ctx.sm.start(_afterRemove[ctx.vm] ??= _afterRemoveFn(ctx), [name, cb]);
    }
    return 0;
  });
  // The current script's name (ScriptManagerGetCurrentScriptName's), which
  // Game_SwapScene sets for the scene it swaps to.
  mc2('ScriptManagerSetCurrentScriptName', (L) {
    final name = L.toStr(1);
    L.setTop(0);
    if (name != null) s.currentScript = name;
    return 0;
  });
  // Records a scene for the effect preload lists, which only the
  // recording build does: false.
  mc2('RenderEffectPreloadRecordScene', (L) {
    L.setTop(0);
    L.push(false);
    return 1;
  });
  // Removes the first camera-change callback of that name (exact case);
  // whether one was removed.
  mc2('SceneRemoveOnCameraChangeCallback', (L) {
    final sc = ctx.toScene(L.arg(1));
    final fn = L.toStr(2);
    L.setTop(0);
    L.push(sc != null && fn != null && sc.cameraCallbacks.remove(fn));
    return 1;
  });
}

/// `Agent::Find` by Symbol: a string or number names the agent; a Symbol
/// userdata matches a live agent's name Symbol.
GameAgent? _findBySymbol(GameSession s, Object? arg, int crc) {
  if (arg is String) return s.scenes.findAgent(arg);
  for (final sc in s.scenes.active) {
    for (final a in sc.agents) {
      if (a.nameSymbol == crc) return a;
    }
  }
  return null;
}

/// The waiting function of [LuaContext]'s state for SceneRemoveAsync.
final _afterRemove = Expando<LuaFunction>('after remove');

LuaFunction _afterRemoveFn(LuaContext ctx) =>
    ctx.vm.load(
          Uint8List.fromList(
            latin1.encode(
              'local name, cb = ... '
              'repeat WaitForNextFrame() until not SceneIsActive(name) '
              'cb()',
            ),
          ),
          '=SceneRemoveAsync',
        )
        as LuaFunction;
