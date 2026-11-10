// S2's scene, walk and property bindings on the treasure room's path,
// traced in Minecraft2.exe (formats/s2/bindings.md "On the treasure room's
// path"). Bound for S2 sessions only.
import 'dart:convert';
import 'dart:typed_data';

import 'package:mcsm_lua/mcsm_lua.dart';

import '../scenes/scenes.dart';
import '../session/session.dart';
import 'season2_localization.dart';

/// What S2's engine keeps beside S1's for these bindings.
class Season2State {
  /// Each added scene's agent priority (SceneAddWithOptions'
  /// `agentPriority`, 1000 unless given), by lower-cased name.
  final agentPriority = <String, int>{};

  /// The walk-animation component's running byte (AgentSetRunning).
  final running = <GameAgent>{};

  /// The engine's free-walk flag (SetFreewalkEnabled).
  bool freewalk = false;

  /// The localization registry's state (installed bits, scripted
  /// properties).
  final localization = S2Localization();

  /// The agents whose Mover AgentEnableMover disabled, by lower-cased name
  /// (a destroyed agent's goes with it).
  final disabledMovers = <String>{};

  /// The input mapper's pressed event codes (InputMapperKeyPressed): a
  /// begin adds its code, an end removes it, as each queued event is
  /// dispatched; a mouse move (0x400, 0x401) with no motion adds nothing.
  final pressedCodes = <int>{};

  /// The pressed set's step for one dispatched event.
  void notePressed(int code, int type, double x, double y) {
    if (type == 1) {
      pressedCodes.remove(code);
      return;
    }
    if (type != 0 || pressedCodes.contains(code)) return;
    bool still(double v) =>
        v >= -9.999999974752427e-7 && v <= 9.999999974752427e-7;
    if ((code == 0x400 || code == 0x401) && still(x) && still(y)) return;
    pressedCodes.add(code);
  }

  /// ScenePreload callbacks due at the end of this frame; empty between
  /// frames, so snapshots never hold one.
  final preloadCallbacks = <LuaFunction>[];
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
    final key = sceneFileName(name).toLowerCase();
    if ((st.agentPriority[key] ?? 1000) != prio) {
      st.agentPriority[key] = prio;
      s.scenes.agentPrioritiesChanged();
    }
    s.scenes.add(name, code);
    if (s.scenes.scene(name) case final sc?) s.s2ReadAheadFrom(sc.name);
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
        if ((st.agentPriority[key] ?? 1000) != v.truncate()) {
          st.agentPriority[key] = v.truncate();
          changed = true;
        }
      }
    }
    if (changed) s.scenes.agentPrioritiesChanged();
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

  // SceneRemoveAsync(scene [, callback]): the remove queue's entry with its
  // async flag; the queue's processing takes the scene out of the active
  // list at once and destroys its agents over the next frames, then calls
  // the callback (formats/s2/bindings.md "Scene swaps"). The scene goes as
  // SceneRemove's does here; the callback runs once it has gone, from a
  // thread of its own.
  b('SceneRemoveAsync', (L) {
    final name = L.toStr(1);
    final cb = L.arg(2);
    L.setTop(0);
    if (name == null) return 0;
    s.scenes.remove(name);
    if (cb is LuaFunction) {
      ctx.sm.start(_afterRemove[ctx.vm] ??= _afterRemoveFn(ctx), [name, cb]);
    }
    return 0;
  });

  // The current script's name (ScriptManagerGetCurrentScriptName's), which
  // Game_SwapScene sets for the scene it swaps to.
  b('ScriptManagerSetCurrentScriptName', (L) {
    final name = L.toStr(1);
    L.setTop(0);
    if (name != null) s.currentScript = name;
    return 0;
  });

  // Records a scene for the effect preload lists, which only the
  // recording build does: false.
  b('RenderEffectPreloadRecordScene', (L) {
    L.setTop(0);
    L.push(false);
    return 1;
  });

  // Removes the first camera-change callback of that name (exact case);
  // whether one was removed.
  b('SceneRemoveOnCameraChangeCallback', (L) {
    final sc = ctx.toScene(L.arg(1));
    final fn = L.toStr(2);
    L.setTop(0);
    L.push(sc != null && fn != null && sc.cameraCallbacks.remove(fn));
    return 1;
  });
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
