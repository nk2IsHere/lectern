import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:test/test.dart';

void main() {
  Object? fmt(LuaVm vm, List<Object?> args) {
    final format = (vm.globals.getStr('string') as LuaTable).getStr('format');
    return vm.call(format, args).single;
  }

  test("%d uses the profile's long: 32-bit in the exe, 64-bit in the oracle", () {
    expect(fmt(LuaVm(), ['%d', 3e9]), '3000000000');
    expect(
      () => fmt(LuaVm(profile: LuaProfile.gameApp), ['%d', 3e9]),
      throwsA(isA<LuaError>().having(
          (e) => e.message, 'message', contains('not a number in proper range'))),
    );
    expect(fmt(LuaVm(profile: LuaProfile.gameApp), ['%x', 3e9]), 'b2d05e00');
    expect(fmt(LuaVm(profile: LuaProfile.gameApp), ['%d', -2147483648.0]), '-2147483648');
  });

  test('inf/NaN text and tie rounding follow the profile CRT', () {
    final inf = f32(1e39);
    expect(fmt(LuaVm(), ['%5.1f', inf]), '  inf');
    expect(fmt(LuaVm(profile: LuaProfile.gameApp), ['%g', inf]), '1.#INF');
    expect(fmt(LuaVm(), ['%.2f', 0.125]), '0.12');
    expect(fmt(LuaVm(profile: LuaProfile.gameApp), ['%.2f', 0.125]), '0.13');
  });

  test('the exe patches string.gfind = string.gmatch', () {
    final s = LuaVm(profile: LuaProfile.gameApp).globals.getStr('string') as LuaTable;
    expect(s.getStr('gfind'), same(s.getStr('gmatch')));
    expect((LuaVm().globals.getStr('string') as LuaTable).getStr('gfind'), isNull);
  });
}
