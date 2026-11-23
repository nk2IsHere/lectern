import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:test/test.dart';

void main() {
  Object? fmt(LuaVm vm, List<Object?> args) {
    final format = (vm.globals.getStr('string') as LuaTable).getStr('format');
    return vm.call(format, args).single;
  }

  test(
    "%d uses the profile's long: 32-bit in the exe, 64-bit in the oracle",
    () {
      expect(fmt(LuaVm(config: LuaProfile.stock), ['%d', 3e9]), '3000000000');
      expect(
        () => fmt(LuaVm(config: LuaProfile.gameApp), ['%d', 3e9]),
        throwsA(
          isA<LuaError>().having(
            (e) => e.message,
            'message',
            contains('not a number in proper range'),
          ),
        ),
      );
      expect(fmt(LuaVm(config: LuaProfile.gameApp), ['%x', 3e9]), 'b2d05e00');
      expect(
        fmt(LuaVm(config: LuaProfile.gameApp), ['%d', -2147483648.0]),
        '-2147483648',
      );
    },
  );

  test('inf/NaN text and tie rounding follow the profile CRT', () {
    final inf = f32(1e39);
    expect(fmt(LuaVm(config: LuaProfile.stock), ['%5.1f', inf]), '  inf');
    expect(fmt(LuaVm(config: LuaProfile.gameApp), ['%g', inf]), '1.#INF');
    expect(fmt(LuaVm(config: LuaProfile.stock), ['%.2f', 0.125]), '0.12');
    expect(fmt(LuaVm(config: LuaProfile.gameApp), ['%.2f', 0.125]), '0.13');
  });

  test('the exe patches string.gfind = string.gmatch', () {
    final s =
        LuaVm(config: LuaProfile.gameApp).globals.getStr('string') as LuaTable;
    expect(s.getStr('gfind'), same(s.getStr('gmatch')));
    expect(
      (LuaVm(config: LuaProfile.stock).globals.getStr('string') as LuaTable)
          .getStr('gfind'),
      isNull,
    );
  });

  test('%s stops at the first NUL (C sprintf) unless copied whole', () {
    expect(
      fmt(LuaVm(config: LuaProfile.stock), [
        '%s|%.3s|%5s|',
        'a\u0000b',
        'a\u0000bcd',
        'a\u0000b',
      ]),
      'a|a|    a|',
    );
    final long = 'x' * 120 + '\u0000y';
    expect(
      (fmt(LuaVm(config: LuaProfile.stock), ['%s', long]) as String).length,
      long.length,
    );
  });

  test('tonumber(s, base) rounds once per digit, like the exe x87 code', () {
    final vm = LuaVm(config: LuaProfile.stock);
    expect(
      vm.call(vm.globals.getStr('tonumber'), ['374068124', 10.0]).single,
      374068128.0,
    );
  });
}
