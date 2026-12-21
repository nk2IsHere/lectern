// The `Mod` table that each file of a player's mod gets as its second
// argument.
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

import 'mod_scripts.dart';

// alloc-setup: binds once per Lua state; its closures are what the scripts
// call.
/// Makes the `Mod` table of [r] in [ctx].
LuaTable modTable(LuaContext ctx, ModScripts mods, ModRun r) {
  final t = LuaTable();
  // alloc: the binding, made once per Lua state
  void fn(String name, LuaCFunction f) => t.set(name, LuaNative(f, name));
  final slice = ctx.session.slice.root;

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
    final f = _file(L, r, slice, L.checkString(1), 'Read');
    // alloc: a mod's read of a file
    L.push(f == null ? null : latin1.decode(f.readAsBytesSync()));
    return 1;
  });
  fn('Json', (L) {
    final Object? json;
    try {
      // alloc: a mod's read of a JSON text
      json = jsonDecode(luaText(L.checkString(1)));
    } on FormatException catch (e) {
      // alloc: an error
      L.luaError('Mod.Json: ${luaString(e.message)}');
    }
    L.push(_luaOf(L, json, 0));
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
          : _luaOf(L, jsonDecode(f.readAsString()), 0);
    }
    L.push(r.required[key]);
    return 1;
  });
  fn('Require', (L) {
    final rel = L.checkString(1);
    final f = _file(L, r, slice, rel, 'Require');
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

/// The largest file that `Mod.Read` gives.
const _maxFile = modMaxString;

// alloc-cold: a mod's read of a file.
/// The file [rel] of the mod, or null when it has none. A path that leaves
/// the mod's folder is an error.
File? _file(LuaThread L, ModRun r, String slice, String rel, String name) {
  final parts = rel.split('/');
  if (rel.contains('\\') ||
      rel.contains(':') ||
      parts.any((p) => p.isEmpty || p == '.' || p == '..')) {
    L.luaError("Mod.$name: '$rel' is no path in the mod's folder");
  }
  final f = r.mod.file(slice, rel);
  if (f != null && f.lengthSync() > _maxFile) {
    L.luaError("Mod.$name: '$rel' is larger than 16 MB");
  }
  return f;
}

// alloc-cold: a mod's read of a JSON text.
/// The Lua value of the JSON [v]. A list counts from 1 and null is nil. A
/// number has the precision of the game's numbers.
Object? _luaOf(LuaThread L, Object? v, int depth) {
  if (depth > 100) L.luaError('Mod.Json: nested too deep');
  switch (v) {
    case final num n:
      return L.number(n.toDouble());
    case final String s:
      return luaString(s);
    case final List l:
      final t = LuaTable(l.length, 0);
      for (var i = 0; i < l.length; i++) {
        t.setInt(i + 1, _luaOf(L, l[i], depth + 1));
      }
      return t;
    case final Map m:
      final t = LuaTable(0, m.length);
      for (final MapEntry(:key, :value) in m.entries) {
        t.set(luaString('$key'), _luaOf(L, value, depth + 1));
      }
      return t;
    default:
      return v;
  }
}
