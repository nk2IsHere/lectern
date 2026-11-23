import 'dart:typed_data';

import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:prismarine_lua_native/prismarine_lua_native.dart';
import 'package:test/test.dart';

/// The exe's loader accepts text and binary resources alike.
void main() {
  Uint8List text(String s) => Uint8List.fromList(s.codeUnits);

  test('gameApp: require/dofile/loadfile/loadstring with text resources', () {
    final host = MemoryLuaHost(
      resources: {
        'Mod.lua': text('return {value = "mod"}'),
        'Bad.lua': text('return = 1'),
      },
    );
    final vm = LuaVm(
      config: LuaProfile.gameApp,
      host: host,
      compiler: const NativeLuaCompiler(mode: LuaNumberMode.float32),
    );
    final f = vm.load(
      text('''
local log = {}
log[#log + 1] = require("Mod.lua").value
log[#log + 1] = dofile("Mod.lua").value
log[#log + 1] = loadfile("Mod.lua")().value
log[#log + 1] = loadstring("return 7")()
local ok, e = pcall(require, "Bad.lua")
log[#log + 1] = tostring(ok) .. " " .. e
return log
'''),
      '=t',
    );
    final log = vm.call(f, const []).single as LuaTable;
    expect(
      [for (var i = 1; i <= log.length(); i++) log.getInt(i)],
      ['mod', 'mod', 'mod', 7.0, "false Bad.lua:1: unexpected symbol near '='"],
    );
  });
}
