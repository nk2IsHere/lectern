// PrismUI is the Lua API of a UI mod, after the Flutter UI design in
// docs/superpowers/specs. Bound only in a session whose stack holds a UI
// mod. Its objects and the mod's take Lua ids from a range of their own and
// it adds no global. The game's Lua state and its object ids stay as they
// are without the mod.
import 'package:mcsm_chore/mcsm_chore.dart' show Controller;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_lua/mcsm_lua.dart';

import 'prism_ui_state.dart';

/// Binds PrismUI over [ui] in [ctx], a new Lua state. `require` runs a
/// script's mod file after the script, with the PrismUI table as its
/// argument (`local PrismUI = ...`). The table's calls are in the Flutter UI
/// design's table (docs/superpowers/specs). A function of a mod file that
/// the game calls later makes no Lua object. The game's objects keep their
/// ids.
// alloc-setup: binds once; its closures are what the scripts call.
void bindPrismUiApi(LuaContext ctx, PrismUiState ui) {
  ui.reset();
  // alloc: the binding, made once per Lua state
  final t = prismUiTable(ctx, ui);
  final require = ctx.vm.globals.get('require');
  ctx.vm.globals.set(
    'require',
    // alloc: the binding, made once per Lua state
    LuaNative((L) {
      final name = L.toStr(1);
      // alloc: a module's load, not a frame's work
      final args = [for (var i = 1; i <= L.getTop(); i++) L.arg(i)];
      L
        ..setTop(0)
        ..push(require);
      for (final a in args) {
        L.push(a);
      }
      L.call(args.length, luaMultRet);
      if (name != null) {
        runModFile(ctx, ui, L, t, name);
        ui.mods?.scriptRan(ctx, L, name);
      }
      return L.getTop();
    }, 'require'),
  );
  ui.tables[ctx] = t;
  ui.mods?.bind(ctx);
}

// alloc-cold: once per module file and Lua state.
/// Runs the mod file of the script [name] once in this Lua state, after the
/// script ran, on thread [L] with the PrismUI table [t]. Its objects take
/// the mod's ids.
void runModFile(
  LuaContext ctx,
  PrismUiState ui,
  LuaThread? L,
  LuaTable t,
  String name,
) {
  final file = ctx.session.luaHost.modFileOf(name);
  if (file == null || !ui.applied.add(name.toLowerCase())) return;
  final (path, bytes) = file;
  // A mod file's error is logged and ends the file there. The shipped
  // module ran before it, and the game goes on as without the mod.
  ctx.session.extensions.apart(() {
    final LuaFunction chunk;
    try {
      chunk = ctx.vm.load(bytes, '@${path.split('/').last}');
    } on LuaLoadError catch (e) {
      ctx.session.log('ScriptError: ${e.message}');
      return;
    }
    if (L == null) {
      try {
        ctx.vm.call(chunk, [t]);
      } on LuaError catch (e) {
        ctx.session.log('ScriptError: ${e.message}');
      }
    } else {
      final top = L.getTop();
      L
        ..push(chunk)
        ..push(t);
      if (L.pcall(1, 0, 0) != luaOk) {
        ctx.session.log('ScriptError: ${L.toStr(-1) ?? 'an error'}');
      }
      L.setTop(top);
    }
  });
}

// alloc-setup: binds once; its closures are what the scripts call.
/// Makes the PrismUI table over [ui]. A player's mod gets a table of its own
/// whose screens have [prefix] before their names in the model.
LuaTable prismUiTable(LuaContext ctx, PrismUiState ui, {String prefix = ''}) {
  final model = ui.model;
  final t = LuaTable();
  String str(LuaThread L, int i) => luaText(L.toStr(i) ?? '');
  String screenOf(LuaThread L) =>
      // alloc: a mod's own call
      prefix.isEmpty ? str(L, 1) : '$prefix${str(L, 1)}';
  // alloc: the binding, made once per Lua state
  void fn(String name, LuaCFunction f) => t.set(name, LuaNative(f, name));

  fn('Open', (L) {
    model.open(screenOf(L));
    return 0;
  });
  fn('Close', (L) {
    model.close(screenOf(L));
    return 0;
  });
  fn('DebugMenuAllowed', (L) {
    L.push(ctx.session.debugMenuAllowed);
    return 1;
  });
  fn('IsOpen', (L) {
    L.push(model.isOpen(screenOf(L)));
    return 1;
  });
  fn('Set', (L) {
    final v = L.arg(4);
    model.set(screenOf(L), str(L, 2), str(L, 3), switch (v) {
      final String s => luaText(s),
      final double _ || final bool _ || null => v,
      _ => L.luaError('PrismUI.Set: a value is a bool, number or string'),
    });
    return 0;
  });
  fn('Get', (L) {
    final v = model.get(screenOf(L), str(L, 2), str(L, 3));
    L.push(v is String ? luaString(v) : v);
    return 1;
  });
  fn('Bind', (L) {
    final screen = screenOf(L), item = str(L, 2), key = str(L, 3);
    final kind = switch (L.toStr(4)) {
      'prop' => UiBindKind.prop,
      'text' => UiBindKind.text,
      'visible' => UiBindKind.visible,
      'progress' => UiBindKind.progress,
      'agent' => UiBindKind.agent,
      'chore' => UiBindKind.chore,
      'mirror' => UiBindKind.mirror,
      'inputs' => UiBindKind.inputs,
      // alloc: the message of a wrong call
      final k => L.luaError('PrismUI.Bind: no binding kind $k'),
    };
    final source = L.arg(5);
    final controller = kind == UiBindKind.progress
        ? ctx.objects.cache.objectOf(source)
        : null;
    if (kind == UiBindKind.progress && controller is! Controller) {
      L.luaError('PrismUI.Bind: a progress binding takes a controller');
    }
    _unbind(ui, screen, item, key);
    ui.bindings.add(
      // alloc: a binding, made when a mod file loads
      UiBinding(
        screen,
        item,
        key,
        kind,
        agent: source is String ? source : '',
        prop: L.toStr(6) ?? '',
        component: (L.toNumber(7) ?? 0).toInt(),
        controller: controller as Controller?,
      ),
    );
    return 0;
  });
  fn('Unbind', (L) {
    _unbind(ui, screenOf(L), str(L, 2), str(L, 3));
    return 0;
  });
  fn('Replace', (L) {
    // alloc: a scene's name, given when a mod file loads
    model.replace(str(L, 1).toLowerCase());
    return 0;
  });
  fn('Restore', (L) {
    // alloc: a scene's name, given when a mod file loads
    model.restore(str(L, 1).toLowerCase());
    return 0;
  });
  fn('OnInput', (L) {
    final screen = screenOf(L);
    final f = L.arg(2);
    f is LuaFunction ? ui.inputs[screen] = f : ui.inputs.remove(screen);
    return 0;
  });
  return t;
}

// alloc-cold: a binding replaced when a mod file loads.
void _unbind(PrismUiState ui, String screen, String item, String key) => ui
    .bindings
    .removeWhere((b) => b.screen == screen && b.item == item && b.key == key);

// alloc-cold: only on a tick with UI input.
/// Delivers the UI events the host posted before this tick in order, each
/// to its screen's `OnInput` function on a new script thread. An event of a
/// screen without one is logged and dropped.
void deliverUiEvents(GameSession s, PrismUiState ui) {
  if (ui.pending.isEmpty) return;
  for (final e in ui.pending) {
    if (ui.mods?.deliver(s, e) ?? false) continue;
    final f = ui.inputs[e.screen];
    if (f == null) {
      s.log('ScriptError: UI input for ${e.screen}, which takes none');
      continue;
    }
    final v = e.value;
    s.lua.sm.start(f, [
      luaString(e.item),
      luaString(e.action),
      v is String ? luaString(v) : v,
    ]);
  }
  ui.pending.clear();
}
