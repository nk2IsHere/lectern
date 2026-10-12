import 'dart:io';

import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:test/test.dart';

/// The exe's overrides and patches (docs/formats/lua-runtime.md).
void main() {
  test('gameApp: non-raising error, silent print, engine require/dofile', () {
    final host = MemoryLuaHost(resources: {
      'Mod.lua': File('test/fixtures/mod.luac').readAsBytesSync(),
    });
    final vm = LuaVm(profile: LuaProfile.gameApp, host: host);
    final f = vm.load(File('test/fixtures/gameapp.luac').readAsBytesSync(), '@gameapp.lua');
    final log = vm.call(f, const []).single as LuaTable;
    expect([for (var i = 1; i <= log.length(); i++) log.getInt(i)], [
      'after error',
      'true',
      'nil',
      'mod',
      'true',
      "false Couldn't read file: Missing.lua",
      'mod',
      '1',
    ]);
    expect(host.out.toString(), isEmpty);
    expect(host.logs, contains(('ScriptError', 'boom')));
    expect(host.logs, contains(('print', 'hidden')));
  });

  test('stock: error raises and print writes', () {
    final host = MemoryLuaHost(resources: {
      'Mod.lua': File('test/fixtures/mod.luac').readAsBytesSync(),
    });
    final vm = LuaVm(host: host);
    final f = vm.load(File('test/fixtures/gameapp.luac').readAsBytesSync(), '@gameapp.lua');
    expect(
      () => vm.call(f, const []),
      throwsA(isA<LuaError>().having((e) => e.message, 'message', 'gameapp.lua:3: boom')),
    );
  });

  test('gameApp: table.getn/find/contains, math.mod, unpack', () {
    final vm = LuaVm(profile: LuaProfile.gameApp);
    final f = vm.load(File('test/fixtures/tablex.luac').readAsBytesSync(), '@tablex.lua');
    expect(vm.call(f, const []), [4.0, 4.0, null, 'x', true, false, 1.0, 5.0, 6.0]);
  });
}
