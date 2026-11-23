// Chore and PlaybackController bindings.
import 'package:mcsm_chore/mcsm_chore.dart' show ChoreInst, Controller;
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:prismarine_snap/prismarine_snap.dart';

import '../lua/objects.dart';
import '../lua/script_manager.dart';
import '../lua/script_thread.dart';
import '../scenes/season.dart' show GameExe;
import '../session/session.dart';

/// A chore name as `LuaToHandle_Chore` resolves it: a handle's file, or a
/// string with `.chore` set.
String? choreFileOf(LuaContext ctx, Object? v) {
  final h = ctx.objects.handleOf(v);
  if (h != null) return h.file;
  final String name;
  if (v is String) {
    name = v;
  } else if (v is double) {
    name = numberToString(v, ctx.vm.profile);
  } else {
    return null;
  }
  return name.toLowerCase().endsWith('.chore') ? name : '$name.chore';
}

/// `ChorePlay`, `ChorePlayAndWait`, `ChoreGetAgents` and the `Controller*`
/// bindings, `ControllerWait`.
// alloc-setup: binds once; its closures are what the scripts call.
void bindChoreApi(LuaContext ctx) {
  final s = ctx.session;
  final b = ctx.api.bind;

  /// ChorePlay's arguments: the default priority only when nargs == 1; the
  /// remap pairs at 3, 5, … while i < nargs (see formats/telltale/
  /// engine-api/scenes.md, "Start, end, kill and stop").
  Controller? play(LuaThread L) {
    final n = L.getTop();
    final file = choreFileOf(ctx, L.arg(1));
    final priority = n == 1 ? 100 : (L.toNumber(2) ?? 0).truncate();
    final remap = <String, String>{};
    for (var i = 3; i < n; i += 2) {
      remap[L.toStr(i) ?? ''] = L.toStr(i + 1) ?? '';
    }
    L.setTop(0);
    if (file == null) return null;
    final c = s.playChore(file, priority: priority, remap: remap);
    c?.looping = false;
    return c;
  }

  // PlayAnimation(agent, anim [, prio = 0 [, loop = false [, b5]]])
  // (see formats/telltale/engine-api/saves.md, "PlayAnimation"): optionals
  // only if present, prio truncated; the controller
  // table, or nil for a missing agent or animation.
  b('PlayAnimation', (L) {
    final n = L.getTop();
    final a = ctx.toAgent(L.arg(1));
    final anm = L.toStr(2);
    final priority = n >= 3 ? (L.toNumber(3) ?? 0).truncate() : 0;
    final loop = n >= 4 && L.arg(4) != null && L.arg(4) != false;
    L.setTop(0);
    final c = a == null || anm == null
        ? null
        : s.playAnimation(a, anm, priority: priority, loop: loop);
    L.push(c == null ? null : ctx.controllerTable(c));
    return 1;
  });

  int waitEnd(LuaThread L, Controller c) => waitOnController(ctx, L, c);

  b('ChorePlay', (L) {
    final c = play(L);
    L.push(c == null ? null : ctx.controllerTable(c));
    return 1;
  });
  b('ChorePlayAndWait', (L) {
    final c = play(L);
    if (c == null) return 0;
    return waitEnd(L, c);
  });
  b('ChoreGetAgents', (L) {
    final file = choreFileOf(ctx, L.arg(1));
    final d = file == null ? null : s.slice.chore(file);
    if (d == null) {
      L.push(null);
      return 1;
    }
    final t = LuaTable();
    for (var i = 0; i < d.agents.length; i++) {
      t.set(i.toDouble(), luaString(d.agents[i].name));
    }
    L.push(t);
    return 1;
  });
  // ChoreGetAgentNames(chore): ChoreGetAgents' names as an array from 1
  // (that one counts from 0); nil for no chore. LightComposerCharacter.lua
  // caches its rigs' zone blockings through it and asks whether a dialog's
  // chore holds a character. [ORACLE2 ep201 Sea Temple Interior: the
  // dialog chore's 50 names from [1] = Jesse, ChoreGetAgents' from [0];
  // {Jesse} for "skM1_idle_jesse.chore"; nil for a missing file and nil]
  // alloc: the binding, made once when the bindings are
  b('ChoreGetAgentNames', (L) {
    final file = choreFileOf(ctx, L.arg(1));
    final d = file == null ? null : s.slice.chore(file);
    if (d == null) {
      L.push(null);
      return 1;
    }
    // alloc: the table the call hands to Lua
    final t = LuaTable();
    for (var i = 0; i < d.agents.length; i++) {
      // alloc: the table the call hands to Lua, its keys boxed
      t.set((i + 1).toDouble(), luaString(d.agents[i].name));
    }
    L.push(t);
    return 1;
  });
  b('ControllerWait', (L) {
    final c = ctx.toController(L.arg(1));
    L.setTop(0);
    if (c == null || !c.playing) return 0;
    return waitEnd(L, c);
  });

  /// A getter: [get] of the live controller, else [missing].
  void getter(
    String name,
    Object? Function(Controller c) get,
    Object? missing,
  ) {
    b(name, (L) {
      final c = ctx.toController(L.arg(1));
      L.push(c == null ? missing : get(c));
      return 1;
    });
  }

  /// A setter on a live controller; returns nothing.
  void setter(String name, void Function(LuaThread L, Controller c) set) {
    b(name, (L) {
      final c = ctx.toController(L.arg(1));
      if (c != null) set(L, c);
      return 0;
    });
  }

  // ControllerGetChore: the chore object Chore::Play put on the controller,
  // the file's master cut when it has one, so not equal to the file's own
  // handle; every chore the engine plays has one, not only Lua's (see
  // formats/telltale/engine-api/combat.md, "ControllerGetChore").
  getter('ControllerGetChore', (c) {
    final f = s.choreOf[c];
    if (f == null) return null;
    final name = s.masterCutName(f);
    return ctx.objects.handleTable(
      ctx.objects.handleRef(symbolOfLua(name), name),
    );
  }, null);
  getter('ControllerGetLength', (c) => f32(c.length), null);
  getter('ControllerGetPriority', (c) => c.priority.toDouble(), null);
  getter('ControllerGetTime', (c) => f32(c.time), 0.0);
  getter('ControllerGetContribution', (c) => f32(c.ownContribution), 0.0);
  getter('ControllerIsPlaying', (c) => c.playing, false);
  getter('ControllerIsPaused', (c) => c.parent?.paused ?? c.paused, false);
  setter('ControllerKill', (L, c) => c.kill());
  setter('ControllerPause', (L, c) => c.pause());
  setter('ControllerPlay', (L, c) => c.play());
  setter('ControllerStop', (L, c) => c.stopNow());
  setter('ControllerSetEndPause', (L, c) {
    final v = L.arg(2);
    c.endPause = v != null && v != false;
  });
  setter('ControllerSetPriority', (L, c) {
    c.priority = (L.toNumber(2) ?? 0).truncate();
  });
  setter('ControllerSetScene', (L, c) {
    final scene = ctx.toScene(L.arg(2));
    if (scene == null) return;
    var root = c;
    while (root.parent != null) {
      root = root.parent!;
    }
    root.sceneClock = scene;
  });
  setter('ControllerSetTime', (L, c) => c.setTime(L.toNumber(2) ?? 0));
  setter(
    'ControllerSetTimePercent',
    // length × p in float32 (mulss).
    (L, c) => c.setTime(f32(f32(L.toNumber(2) ?? 0) * f32(c.length))),
  );
  setter('ControllerSetTimeScale', (L, c) {
    c.timeScale = f32(L.toNumber(2) ?? 0);
  });
  setter('ControllerSetContribution', (L, c) {
    c.ownContribution = f32(L.toNumber(2) ?? 0);
  });
  setter('ControllerSetLooping', (L, c) {
    final v = L.arg(2);
    c.looping = v != null && v != false;
  });
  setter('ControllerFadeOut', (L, c) {
    final e = L.arg(3);
    c.fadeOut(L.toNumber(2) ?? 0, eased: e != null && e != false);
  });
  setter('ControllerFadeTo', (L, c) {
    final p = L.arg(4);
    c.fadeTo(
      L.toNumber(3) ?? 0,
      L.toNumber(2) ?? 0,
      pauseAtEnd: p != null && p != false,
    );
  });

  // Traced in Minecraft2.exe only (formats/s2/bindings.md); on another exe
  // the names keep the bindings above or their stubs.
  final mc2 = ctx.api.tracedIn(GameExe.minecraft2);
  // ControllerFind(chore name): the newest live controller playing that
  // chore, as the exe's list of controllers keeps them oldest first and the
  // search takes the last match; nil without one (formats/s2/bindings.md,
  // "Past CaveWonders"). The sea temple's peek and its centre's QTE prompts
  // ask it. A nested chore's resource controller, made after its chore's
  // own, is newer: a chore played as its master cut is found as the cut's
  // original, on the original's time [ORACLE2 ep205 Tower Office,
  // cs_Exit_1].
  mc2('ControllerFind', (L) {
    final want = ctx.objects.symbols.luaToSymbol(L.arg(1));
    L.setTop(0);
    Controller? hit;
    for (final c in s.runtime.engine.playing) {
      final f = s.choreOf[c.controller] ?? c.data.name;
      if (symbolOfLua(f) == want) hit = c.controller;
      hit = _nestedController(c, want) ?? hit;
    }
    L.push(hit == null ? null : ctx.controllerTable(hit));
    return 1;
  });
}

/// The newest controller in [c] of a nested chore resource whose file's
/// Symbol is [want], nested levels after their parents (ControllerFind).
Controller? _nestedController(ChoreInst c, Object? want) {
  Controller? hit;
  for (final ai in c.agents) {
    for (final b in ai.bindings) {
      final n = b.nested;
      if (n == null) continue;
      final f = b.resource.file;
      if (f != null && symbolOfLua(f) == want) hit = b.controller;
      hit = _nestedController(n, want) ?? hit;
    }
  }
  return hit;
}

/// A one-shot release on [c]'s end callbacks (ControllerWait,
/// ChorePlayAndWait, PathAgentToAndWait).
int waitOnController(LuaContext ctx, LuaThread L, Controller c) =>
    ctx.sm.yieldOn(L, ScriptThread.controllerWait, (t) {
      final wait = ControllerWait(ctx.sm, t, c);
      c.onEnded.add(wait.releaseFn);
      t.detach = wait.detachFn;
    });

/// A thread's wait on a controller's end: its release callback (on the
/// controller) and its detach (on the thread), with recipes for snapshots.
class ControllerWait {
  ControllerWait(this.sm, this.thread, this.controller);
  final ScriptManager sm;
  final ScriptThread thread;
  final Controller controller;

  late final void Function() releaseFn = snapFn(
    _release,
    'game.ctrlWaitRelease',
    [this],
  );
  late final void Function() detachFn = snapFn(
    () => controller.onEnded.remove(releaseFn),
    'game.ctrlWaitDetach',
    [this],
  );

  void _release() {
    controller.onEnded.remove(releaseFn);
    sm.release(thread, ScriptThread.controllerWait);
  }
}
