// The values and the files that a mod's Lua takes from outside, the same for
// the scripts in the game (`Mod`) and the player script (`Player`).
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart' show luaString, luaText;
import 'package:mcsm_lua/mcsm_lua.dart';

/// The longest string of a Lua state with mods and the largest file that a
/// mod reads.
const modMaxString = 16 << 20;

/// The longest JSON text of one message between a mod's two scripts.
const modMaxMessage = 64 << 10;

/// The characters that the values of `Mod.Set` of a mod may have.
const modMaxKept = 1 << 20;

/// The deepest table of [luaOfJson] and of [jsonOfLua].
const _maxDepth = 100;

// alloc-cold: a mod's read of a file.
/// The file [rel] of a mod as [find] gives it, or null when it has none. A
/// path that leaves the mod's folder is an error of [call].
File? modFile(
  LuaThread L,
  File? Function(String rel) find,
  String rel,
  String call,
) {
  final parts = rel.split('/');
  if (rel.contains('\\') ||
      rel.contains(':') ||
      parts.any((p) => p.isEmpty || p == '.' || p == '..')) {
    L.luaError("$call: '$rel' is no path in the mod's folder");
  }
  final f = find(rel);
  if (f != null && f.lengthSync() > modMaxString) {
    L.luaError("$call: '$rel' is larger than 16 MB");
  }
  return f;
}

// alloc-cold: a mod's read of a JSON text.
/// The Lua value of the JSON text [text], for [call].
Object? luaOfJsonText(LuaThread L, String text, String call) {
  final Object? json;
  try {
    json = jsonDecode(text);
  } on FormatException catch (e) {
    L.luaError('$call: ${luaString(e.message)}');
  }
  if (_depthOf(json) > _maxDepth) L.luaError('$call: nested too deep');
  return luaOfJson(json);
}

int _depthOf(Object? v) => switch (v) {
  final List l => l.fold(0, (d, e) => _max(d, _depthOf(e))) + 1,
  final Map m => m.values.fold(0, (d, e) => _max(d, _depthOf(e))) + 1,
  _ => 0,
};

int _max(int a, int b) => a > b ? a : b;

// alloc-cold: a mod's read of a JSON value.
/// The Lua value of the JSON [v]. A list counts from 1 and null is nil. A
/// number has the precision of the game's numbers.
Object? luaOfJson(Object? v) {
  switch (v) {
    case final num n:
      return luaNumber(n.toDouble(), true);
    case final String s:
      return luaString(s);
    case final List l:
      final t = LuaTable(l.length, 0);
      for (var i = 0; i < l.length; i++) {
        t.setInt(i + 1, luaOfJson(l[i]));
      }
      return t;
    case final Map m:
      final t = LuaTable(0, m.length);
      for (final MapEntry(:key, :value) in m.entries) {
        t.set(luaString('$key'), luaOfJson(value));
      }
      return t;
    default:
      return v;
  }
}

// alloc-cold: a value that a mod sends or keeps.
/// The JSON value of the Lua value [v], for [call]. A table is a list from 1
/// or has texts as its keys. Functions and other values are an error.
Object? jsonOfLua(LuaThread L, Object? v, String call, [int depth = 0]) {
  if (depth > _maxDepth) L.luaError('$call: a table is nested too deep');
  switch (v) {
    case null || bool():
      return v;
    case final double n:
      if (!n.isFinite) L.luaError('$call: a number is not finite');
      return n;
    case final String s:
      return luaText(s);
    case final LuaTable t:
      final list = <Object?>[];
      for (var i = 1; t.getInt(i) != null; i++) {
        list.add(jsonOfLua(L, t.getInt(i), call, depth + 1));
      }
      final map = <String, Object?>{};
      var entries = 0;
      for (var e = t.next(null); e != null; e = t.next(e.$1)) {
        entries++;
        if (e.$1 case final String key) {
          map[luaText(key)] = jsonOfLua(L, e.$2, call, depth + 1);
        }
      }
      if (list.isNotEmpty && entries == list.length) return list;
      if (map.length == entries) return map;
      L.luaError('$call: a table is a list from 1 or has texts as its keys');
    default:
      L.luaError('$call: a ${luaTypeName(v)} is no value to send or keep');
  }
}
