import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:test/test.dart';

/// Minecraft2.exe's Lua (docs/formats/s2/lua.md): the engine's patches as in
/// GameApp.exe, on an x64 build with the VS2015 UCRT. The probe against the
/// exe itself is mcsm_lua_native's s2_profile_test; these pin the parts by
/// calling the libraries directly.
void main() {
  late LuaVm vm;
  setUp(() => vm = LuaVm(profile: LuaProfile.minecraft2));

  Object? lib(String table, String name) =>
      (vm.globals.get(table) as LuaTable).get(name);
  List<Object?> call(String table, String name, List<Object?> args) =>
      vm.call(lib(table, name), args);
  Object? fmt(String f, Object? v) => call('string', 'format', [f, v]).single;

  test('number text is the UCRT\'s', () {
    expect(fmt('%.14g', f32(1e-5)), '9.9999997473788e-06');
    expect(fmt('%.14g', f32(1e15)), '9.999999869911e+14');
    expect(fmt('%g', double.infinity), 'inf');
    expect(fmt('%E', double.negativeInfinity), '-INF');
    expect(fmt('%f', luaNaN), '-nan(ind)');
    expect(fmt('%f', -luaNaN), 'nan');
    expect(fmt('%010.3f', double.infinity), '0000000inf');
    expect(fmt('%#.0f', double.infinity), 'i.nf');
    expect(fmt('%#.0e', double.negativeInfinity), '-.inf');
    // Exact digits, ties half up.
    expect(fmt('%.2f', 0.125), '0.13');
    expect(fmt('%.0f', 2.5), '3');
    expect(fmt('%.20f', f32(0.1)), '0.10000000149011611938');
    expect(fmt('%#g', 0.0), '0.000000');
    // %a: 13 hex digits, rounding up only past 8, a carry shows as 2.
    expect(fmt('%a', f32(0.1)), '0x1.99999a0000000p-4');
    expect(fmt('%.0a', 1.5), '0x1p+0');
    expect(fmt('%.1a', f32(0.49999991059303)), '0x2.0p-2');
    expect(fmt('%A', 1.0), '0X1.0000000000000P+0');
    expect(fmt('%#.0a', double.negativeInfinity), '-0x.inf');
  });

  test('a 64-bit lua_Integer; luaL_checkint keeps its low 32 bits', () {
    const s = 'abcdef';
    expect(call('string', 'sub', [s, 2.0, 3e9]).single, 'bcdef');
    expect(call('string', 'char', [4294967296.0]).single, '\u0000');
    expect(call('string', 'rep', ['x', 4294967298.0]).single, 'xx');
    expect(call('bit32', 'lshift', [1.0, 4294967299.0]).single, 8.0);
    expect(call('string', 'gsub', [s, '%w', 'x', 4294967298.0]), [
      'xxxxxx',
      6.0,
    ]);
    // GameApp.exe's 32-bit lua_Integer saturates instead.
    final s1 = LuaVm(profile: LuaProfile.gameApp);
    final sub = (s1.globals.get('string') as LuaTable).get('sub');
    expect(s1.call(sub, [s, 2.0, 3e9]).single, '');
  });

  test('float %, powf and NaN operands', () {
    expect(arithX64(4, 1.0, f32(0.1)), 0.0); // GameApp.exe: 0.0999999866
    expect(luaMod(1.0, f32(0.1)), isNot(0.0));
    final pos = -luaNaN;
    expect(numberToString(arithX64(0, pos, 1.0), vm.profile), 'nan');
    expect(numberToString(arithX64(1, luaNaN, pos), vm.profile), '-nan(ind)');
    expect(numberToString(arithX64(3, 0.0, 0.0), vm.profile), '-nan(ind)');
    expect(arithX64(5, 2.0, 0.5), f32(1.4142135623730951));
  });

  test('tonumber with a base rounds twice per digit', () {
    expect(
      vm.call(vm.globals.get('tonumber'), ['167772157', 10.0]).single,
      167772144.0,
    );
    final s1 = LuaVm(profile: LuaProfile.gameApp);
    expect(
      s1.call(s1.globals.get('tonumber'), ['167772157', 10.0]).single,
      167772160.0,
    );
  });

  test('math: the CRT\'s float functions and the engine generator', () {
    expect(call('math', 'log', [0.0, 0.0]).single, isNaN);
    expect(call('math', 'frexp', [double.infinity]), [double.infinity, -1.0]);
    expect(
      call('math', 'deg', [1.0]).single,
      f32(1 / f32(0.017453292519943295)),
    );
    call('math', 'randomseed', [1.0]);
    final r = LuaRng()..seed(1);
    expect(
      call('math', 'random', [100.0]).single,
      (r.next() % 100 + 1).toDouble(),
    );
    expect(
      call('math', 'random', [1.0, 3e9]).single,
      isA<double>().having((v) => v, 'value', greaterThan(0)),
    );
  });

  test('os.date: the UCRT gmtime range', () {
    Object? date(String f, double t) => call('os', 'date', [f, t]).single;
    expect(date('!%Y', -1), '1969');
    expect(date('!%H', -43200), '12');
    expect(date('!%Y', -43201), isNull);
    expect(date('!%Y', 32535289856), '3001');
    expect(date('!%Y', 32535291904), isNull);
  });

  test('the engine searcher names the missing script', () {
    final f = (vm.globals.get('package') as LuaTable).get('searchers');
    final searcher = (f as LuaTable).getInt(1);
    expect(
      () => vm.call(searcher, ['Missing.lua']),
      throwsA(
        isA<LuaError>().having(
          (e) => e.message,
          'message',
          "Couldn't open Data Stream for file: Missing.lua",
        ),
      ),
    );
  });
}
