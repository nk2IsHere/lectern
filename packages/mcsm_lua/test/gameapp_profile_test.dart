import 'dart:io';

import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:test/test.dart';

/// The exe's overrides and patches (docs/formats/lua-runtime.md).
void main() {
  test('gameApp: non-raising error, silent print, engine require/dofile', () {
    final host = MemoryLuaHost(
      resources: {'Mod.lua': File('test/fixtures/mod.luac').readAsBytesSync()},
    );
    final vm = LuaVm(config: LuaProfile.gameApp, host: host);
    final f = vm.load(
      File('test/fixtures/gameapp.luac').readAsBytesSync(),
      '@gameapp.lua',
    );
    final log = vm.call(f, const []).single as LuaTable;
    expect(
      [for (var i = 1; i <= log.length(); i++) log.getInt(i)],
      [
        'after error',
        'true',
        'nil',
        'mod',
        'true',
        "false Couldn't read file: Missing.lua",
        'mod',
        '1',
      ],
    );
    expect(host.out.toString(), isEmpty);
    expect(host.logs, contains(('ScriptError', 'boom')));
    expect(host.logs, contains(('print', 'hidden')));
  });

  test('stock: error raises and print writes', () {
    final host = MemoryLuaHost(
      resources: {'Mod.lua': File('test/fixtures/mod.luac').readAsBytesSync()},
    );
    final vm = LuaVm(config: LuaProfile.stock, host: host);
    final f = vm.load(
      File('test/fixtures/gameapp.luac').readAsBytesSync(),
      '@gameapp.lua',
    );
    expect(
      () => vm.call(f, const []),
      throwsA(
        isA<LuaError>().having(
          (e) => e.message,
          'message',
          'gameapp.lua:3: boom',
        ),
      ),
    );
  });

  test('gameApp: table.getn/find/contains, math.mod, unpack', () {
    final vm = LuaVm(config: LuaProfile.gameApp);
    final f = vm.load(
      File('test/fixtures/tablex.luac').readAsBytesSync(),
      '@tablex.lua',
    );
    expect(vm.call(f, const []), [
      4.0,
      4.0,
      null,
      'x',
      true,
      false,
      1.0,
      5.0,
      6.0,
    ]);
  });

  group('mixed-type equality', () {
    late int calls;
    List<Object?> run(LuaProfile profile) {
      calls = 0;
      final vm = LuaVm(config: profile);
      final u = LuaUserdata('key');
      u.metatable = LuaTable()
        ..set(
          '__eq',
          LuaNative((L) {
            calls++;
            final a = L.arg(1), b = L.arg(2);
            String text(Object? v) => v is LuaUserdata
                ? v.payload as String
                : (v is String ? v.toLowerCase() : '');
            L.push(text(a) == text(b));
            return 1;
          }, 'eq'),
        );
      final t = LuaTable();
      t.metatable = LuaTable()
        ..set(
          '__eq',
          LuaNative((L) {
            calls++;
            L.push(L.arg(2) == 5.0 || L.arg(1) == 5.0);
            return 1;
          }, 'teq'),
        );
      final f = vm.load(
        File('test/fixtures/eq_mixed.luac').readAsBytesSync(),
        '@eq_mixed.lua',
      );
      final r = vm.call(f, [u, t]).single as LuaTable;
      return [for (var i = 1; i <= r.length(); i++) r.getInt(i)];
    }

    test('gameApp: __eq of either operand decides', () {
      expect(run(LuaProfile.gameApp), [
        true,
        true,
        false,
        false,
        false,
        true,
        false,
        false,
        true,
      ]);
      // u==key, key==u, u==other, u~=key, u==nil, t==5, contains: 7 calls.
      expect(calls, 7);
    });

    test('stock: mixed types are never equal and __eq is not called', () {
      expect(run(LuaProfile.stock), [
        false,
        false,
        false,
        true,
        false,
        false,
        false,
        false,
        false,
      ]);
      expect(calls, 0);
    });
  });
}
