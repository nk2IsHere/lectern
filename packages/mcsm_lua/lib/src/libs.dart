// Ported from Lua 5.2.3 linit.c (MIT; see LICENSE-lua): the standard
// libraries in luaL_openlibs order, then GameApp.exe's patches
// (docs/formats/lua-runtime.md).

import 'lib/base.dart';
import 'lib/bit32.dart';
import 'lib/coroutine.dart';
import 'lib/dblib.dart';
import 'lib/io.dart';
import 'lib/math.dart';
import 'lib/os.dart';
import 'lib/package.dart';
import 'lib/string.dart';
import 'lib/table.dart';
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
  lib('table', openTable(LuaTable(0, 7)));
  lib('io', openIo(vm, LuaTable(0, 11)));
  lib('os', openOs(LuaTable(0, 11)));
  final string = openString(vm, LuaTable(0, 14));
  lib('string', string);
  lib('bit32', openBit32(LuaTable(0, 12)));
  lib(
    'math',
    openMath(LuaTable(0, 28), gameApp: vm.profile == LuaProfile.gameApp),
  );
  lib('debug', openDebug(LuaTable(0, 16)));
  if (vm.profile == LuaProfile.gameApp) {
    // Environment patches, then the engine overrides (see
    // formats/telltale/lua-runtime.md, "Environment patches at boot").
    final g = vm.globals;
    string.set('gfind', string.get('gmatch'));
    (g.get('math') as LuaTable).set(
      'mod',
      (g.get('math') as LuaTable).get('fmod'),
    );
    g.set('unpack', (g.get('table') as LuaTable).get('unpack'));
    g.set('loadstring', g.get('load'));
    patchPackageGameApp(vm);
    patchTableGameApp(g.get('table') as LuaTable);
    // debug.traceback: lua_pushlstring(L, "", 0); return 1.
    (g.get('debug') as LuaTable).set(
      'traceback',
      LuaNative((L) {
        L.push('');
        return 1;
      }, 'traceback'),
    );
    patchBaseGameApp(vm);
  }
}
