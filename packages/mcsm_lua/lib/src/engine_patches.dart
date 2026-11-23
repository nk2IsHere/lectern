// The engine's patches of stock Lua at boot, the same in GameApp.exe and
// Minecraft2.exe (docs/formats/telltale/lua-runtime.md, "Environment patches
// at boot" and "Engine overrides of stock functions"; docs/formats/s2/lua.md).

import 'lib/base.dart' show loadBytes;
import 'profile.dart';
import 'runtime.dart';
import 'state.dart';
import 'table.dart';
import 'value.dart';
import 'vm.dart' show equalObj;

/// Applies the engine's patches to the standard libraries of [vm].
void patchEngineLibs(LuaVm vm) {
  final g = vm.globals;
  final string = g.get('string') as LuaTable;
  string.set('gfind', string.get('gmatch'));
  (g.get('math') as LuaTable).set(
    'mod',
    (g.get('math') as LuaTable).get('fmod'),
  );
  g.set('unpack', (g.get('table') as LuaTable).get('unpack'));
  g.set('loadstring', g.get('load'));
  _patchPackage(vm);
  _patchTable(g.get('table') as LuaTable);
  // debug.traceback: lua_pushlstring(L, "", 0); return 1.
  (g.get('debug') as LuaTable).set(
    'traceback',
    LuaNative((L) {
      L.push('');
      return 1;
    }, 'traceback'),
  );
  _patchBase(vm);
}

/// The exe's searcher: the resource named exactly as given; a miss raises
/// the profile's missing-script message (see formats/telltale/lua-runtime.md,
/// "Engine searcher", and formats/s2/lua.md).
int _searcherEngine(LuaThread L) {
  final name = L.checkString(1);
  final bytes = L.vm.host.readResource(name);
  if (bytes == null) L.throwError(L.vm.profile.missingScript(name));
  final (f, err) = loadBytes(L, bytes, '@$name', null);
  if (f == null) L.throwError(err);
  L.push(f);
  return 1;
}

/// The exe's searcher patch: every searcher removed, the engine searcher at
/// index 1 (see formats/telltale/lua-runtime.md, "Environment patches at
/// boot").
void _patchPackage(LuaVm vm) {
  final package = vm.globals.get('package');
  if (package is! LuaTable) return;
  final searchers = package.get('searchers');
  if (searchers is! LuaTable) return;
  for (var i = 1; searchers.getInt(i) != null; i++) {
    searchers.setInt(i, null);
  }
  searchers.setInt(1, LuaNative(_searcherEngine, 'searcher_engine'));
}

/// `table.getn`: the raw border. `getn`, `find` and `contains` are engine
/// functions (see formats/telltale/lua-runtime.md, "Engine overrides of stock
/// functions").
int _getn(LuaThread L) {
  L.checkType(1, 'table');
  L.push((L.arg(1) as LuaTable).length().toDouble());
  return 1;
}

/// `table.find`: the first key (in `next` order) whose value
/// equals arg 2 (`__eq` applies), or nil.
int _find(LuaThread L) {
  L.checkType(1, 'table');
  final t = L.arg(1) as LuaTable;
  final v = L.arg(2);
  Object? k;
  while (true) {
    final r = t.next(k);
    if (r == null) break;
    if (equalObj(L, v, r.$2)) {
      L.push(r.$1);
      return 1;
    }
    k = r.$1;
  }
  L.push(null);
  return 1;
}

/// `table.contains`.
int _contains(LuaThread L) {
  L.checkType(1, 'table');
  final t = L.arg(1) as LuaTable;
  final v = L.arg(2);
  Object? k;
  while (true) {
    final r = t.next(k);
    if (r == null) break;
    if (equalObj(L, v, r.$2)) {
      L.push(true);
      return 1;
    }
    k = r.$1;
  }
  L.push(false);
  return 1;
}

/// The exe's additions, registered by its static initialisers.
void _patchTable(LuaTable t) {
  t
    ..set('find', LuaNative(_find, 'find'))
    ..set('contains', LuaNative(_contains, 'contains'))
    ..set('getn', LuaNative(_getn, 'getn'));
}

String _plain(Object? v, LuaCRuntime rt) => switch (v) {
  null => 'nil',
  bool b => '$b',
  double d => rt.numberToString(d),
  String s => s,
  _ => luaTypeName(v),
};

/// `error` (see formats/telltale/lua-runtime.md, "Engine overrides of stock
/// functions"): never raises, returns nothing. The exe only
/// switches the console channel to ScriptError; we log the string arguments
/// there as a diagnostic.
int _errorGameApp(LuaThread L) {
  final n = L.getTop();
  final msgs = <String>[];
  for (var i = 1; i <= n; i++) {
    final v = L.arg(i);
    if (v is String || v is double) msgs.add(_plain(v, L.vm.runtime));
  }
  if (msgs.isNotEmpty) L.vm.host.log('ScriptError', msgs.join(' '));
  return 0;
}

/// `print` (an engine override, as `error`): a no-op. Logged (without calling
/// metamethods) as a diagnostic.
int _printGameApp(LuaThread L) {
  final n = L.getTop();
  L.vm.host.log(
    'print',
    [for (var i = 1; i <= n; i++) _plain(L.arg(i), L.vm.runtime)].join('\t'),
  );
  return 0;
}

/// The exe's replacements of base functions (applied after all libraries).
void _patchBase(LuaVm vm) {
  vm.globals
    ..set('error', LuaNative(_errorGameApp, 'error'))
    ..set('print', LuaNative(_printGameApp, 'print'));
}
