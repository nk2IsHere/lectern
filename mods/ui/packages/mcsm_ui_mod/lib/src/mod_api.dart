// The `Mod` table that each file of a player's mod gets as its second
// argument.
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

import 'dialog_texts.dart';
import 'mod_events.dart';
import 'mod_scripts.dart';
import 'mod_values.dart';

// alloc-setup: binds once per Lua state; its closures are what the scripts
// call.
/// Makes the `Mod` table of [r] in [ctx].
LuaTable modTable(LuaContext ctx, ModScripts mods, ModRun r) {
  final t = LuaTable();
  // alloc: the binding, made once per Lua state
  void fn(String name, LuaCFunction f) => t.set(name, LuaNative(f, name));
  final slice = ctx.session.slice.root;
  // alloc: the lookup of the mod's files, made once per Lua state
  File? find(String rel) => r.mod.file(slice, rel);

  t
    ..set('Id', luaString(r.id))
    ..set('Version', luaString(r.mod.version))
    ..set('Api', PlayerMods.api.toDouble());

  fn('Option', (L) {
    final name = L.checkString(1);
    final v = r.options[luaText(name)];
    // alloc: an error
    if (v == null) L.luaError("Mod.Option: options.yml has no '$name'");
    L.push(v is String ? luaString(v) : v);
    return 1;
  });
  fn('Read', (L) {
    final f = modFile(L, find, L.checkString(1), 'Mod.Read');
    // alloc: a mod's read of a file
    L.push(f == null ? null : latin1.decode(f.readAsBytesSync()));
    return 1;
  });
  fn('Json', (L) {
    // alloc: a mod's read of a JSON text
    L.push(luaOfJsonText(L, luaText(L.checkString(1)), 'Mod.Json'));
    return 1;
  });
  fn('Branches', (L) {
    // The table is read once per Lua state. A mod that changes it changes
    // its own copy.
    const key = '#branches';
    if (!r.required.containsKey(key)) {
      final f = sliceGameFile(slice, 'cooked/branches.json');
      r.required[key] = f == null
          ? null
          // alloc: once per Lua state
          : luaOfJson(jsonDecode(f.readAsString()));
    }
    L.push(r.required[key]);
    return 1;
  });
  fn('Require', (L) {
    final rel = L.checkString(1);
    final f = modFile(L, find, rel, 'Mod.Require');
    // alloc: an error
    if (f == null) L.luaError("Mod.Require: the mod has no file '$rel'");
    // alloc: once per file and Lua state
    final key = rel.toLowerCase();
    if (!r.required.containsKey(key)) {
      r.required[key] = mods.runFile(ctx, L, r, rel);
    }
    L.push(r.required[key]);
    return 1;
  });
  fn('EveryTick', (L) {
    final f = L.arg(1);
    if (f is! LuaFunction) L.typeErrorArg(1, 'function');
    r.ticks.add(f);
    return 0;
  });
  fn('On', (L) {
    final event = L.checkString(1), f = L.arg(2);
    if (!modEvents.contains(event)) {
      // alloc: an error
      final all = modEvents.join(', ');
      // alloc: an error
      L.luaError("Mod.On: there is no event '$event'. The events are $all");
    }
    if (f is! LuaFunction) L.typeErrorArg(2, 'function');
    // alloc: when a mod adds a function
    (r.events[event] ??= []).add(f);
    return 0;
  });
  fn('Get', (L) {
    final text = r.kept[luaText(L.checkString(1))];
    // alloc: a mod's read of a value
    L.push(text == null ? null : luaOfJson(jsonDecode(text)));
    return 1;
  });
  fn('Set', (L) {
    final key = luaText(L.checkString(1));
    if (!mods.keep(r, key, jsonOfLua(L, L.arg(2), 'Mod.Set'))) {
      L.luaError('Mod.Set: the values of a mod have at most 1 MB');
    }
    return 0;
  });
  fn('Episode', (L) {
    // alloc: a mod's read of the episode
    L.push(luaOfJson(episodeFacts(ctx.session)));
    return 1;
  });
  fn('Lines', (L) {
    final dialog = L.checkNumber(1).truncate();
    // alloc: a mod's read of a dialog's lines
    final list = LuaTable();
    var count = 0;
    for (final s in ctx.session.subtitles.byId.values) {
      if (s.dialogInstance == dialog) list.setInt(++count, s.id.toDouble());
    }
    L.push(list);
    return 1;
  });
  fn('QuietLine', (L) {
    final id = L.checkNumber(1).truncate();
    // Stopped, it moves no mouth. The voice of Season One starts all the same.
    ctx.session.subtitles.byId[id]?.binding.controller
      ?..ownSoundVolume = 0
      ..stopNow();
    return 0;
  });
  fn('Send', (L) {
    final name = L.checkString(1);
    // alloc: a message of the mod
    mods.send(L, r, luaText(name), L.arg(2));
    return 0;
  });
  fn('OnMessage', (L) {
    final f = L.arg(1);
    if (f is! LuaFunction) L.typeErrorArg(1, 'function');
    r.messages.add(f);
    return 0;
  });
  fn('PauseEntry', (L) {
    final label = luaText(L.checkString(1));
    // alloc: when a mod adds a pause entry
    final screen = '${r.prefix}${luaText(L.checkString(2))}';
    // alloc: when a mod adds a pause entry
    final at = r.pause.indexWhere((p) => p.$2 == screen);
    // alloc: when a mod adds a pause entry
    at < 0 ? r.pause.add((label, screen)) : r.pause[at] = (label, screen);
    mods.showPause(r);
    return 0;
  });
  fn('Log', (L) {
    // alloc: a mod's line in the log
    ctx.session.log('mod ${r.id}: ${luaText(L.toLString(1) ?? '')}');
    return 0;
  });
  return t;
}
