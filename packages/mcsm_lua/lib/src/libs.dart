// Ported from Lua 5.2.3 linit.c (MIT; see LICENSE-lua): the standard
// libraries in luaL_openlibs order, then GameApp.exe's patches
// (docs/formats/lua-runtime.md).

import 'lib/base.dart';
import 'lib/coroutine.dart';
import 'lib/package.dart';
import 'profile.dart';
import 'state.dart';
import 'table.dart';

/// Opens the libraries into [vm]'s globals in `luaL_openlibs` order (each
/// also stored in `package.loaded`), then applies the profile's patches.
/// Libraries this plan has not reached yet are empty tables, so the globals
/// table is laid out as in the oracle.
void openLibs(LuaVm vm) {
  final loaded = LuaTable();
  vm.registry.set('_LOADED', loaded);
  openBase(vm);
  loaded.set('_G', vm.globals);
  void lib(String name, LuaTable t) {
    loaded.set(name, t);
    vm.globals.set(name, t);
  }

  lib('package', openPackage(vm));
  lib('coroutine', coroutineLibrary());
  lib('table', LuaTable());
  lib('io', LuaTable());
  lib('os', LuaTable());
  final string = LuaTable();
  lib('string', string);
  // createmetatable (lstrlib.c): strings index the string table.
  vm.typeMetatables['string'] = LuaTable(0, 1)..set('__index', string);
  lib('bit32', LuaTable());
  lib('math', LuaTable());
  lib('debug', LuaTable());
  if (vm.profile == LuaProfile.gameApp) {
    // Environment patches (0x51c13c–0x51c45e), then the engine overrides.
    final g = vm.globals;
    string.set('gfind', string.get('gmatch'));
    (g.get('math') as LuaTable).set('mod', (g.get('math') as LuaTable).get('fmod'));
    g.set('unpack', (g.get('table') as LuaTable).get('unpack'));
    g.set('loadstring', g.get('load'));
    patchPackageGameApp(vm);
    patchBaseGameApp(vm);
  }
}
