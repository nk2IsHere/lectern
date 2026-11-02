import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:test/test.dart';

/// The exe's xorshift128 and its math.random/randomseed
/// (docs/formats/lua-runtime.md; values computed from the traced algorithm).
void main() {
  LuaNative mathFn(LuaVm vm, String name) =>
      (vm.globals.getStr('math') as LuaTable).getStr(name) as LuaNative;

  test('default-state steps', () {
    final r = LuaRng();
    expect(
      [for (var i = 0; i < 5; i++) r.next()],
      [3701687786, 458299110, 2500872618, 3633119408, 516391518],
    );
  });

  test('math.random forms (gameApp)', () {
    var vm = LuaVm(profile: LuaProfile.gameApp);
    final random = mathFn(vm, 'random');
    expect(
      [
        for (var i = 0; i < 5; i++) vm.call(random, [10.0]).single,
      ],
      [7.0, 1, 9, 9, 9],
    );
    vm = LuaVm(profile: LuaProfile.gameApp);
    expect(
      [
        for (var i = 0; i < 5; i++)
          vm.call(mathFn(vm, 'random'), [3.0, 7.0]).single,
      ],
      [4.0, 3, 6, 6, 6],
    );
    vm = LuaVm(profile: LuaProfile.gameApp);
    expect(
      [
        for (var i = 0; i < 3; i++)
          numberToString(
            vm.call(mathFn(vm, 'random'), const []).single as double,
            LuaProfile.stock,
          ),
      ],
      ['0.86186635494232', '0.10670607537031', '0.58227980136871'],
    );
  });

  test('math.randomseed (gameApp): n seeds, 0 resets', () {
    final vm = LuaVm(profile: LuaProfile.gameApp);
    vm.call(mathFn(vm, 'randomseed'), [12345.0]);
    expect(
      [vm.rng.x, vm.rng.y, vm.rng.z, vm.rng.w],
      [12345, 152399025, 170287977, 1966068321],
    );
    expect(
      [for (var i = 0; i < 3; i++) vm.rng.next()],
      [1957668101, 3598532549, 4017697608],
    );
    vm.call(mathFn(vm, 'randomseed'), [0.0]);
    expect(vm.rng.next(), 3701687786);
  });

  test('math.random errors (gameApp)', () {
    final vm = LuaVm(profile: LuaProfile.gameApp);
    final random = mathFn(vm, 'random');
    expect(
      () => vm.call(random, [0.0]),
      throwsA(
        isA<LuaError>().having(
          (e) => e.message,
          'message',
          "bad argument #1 to 'math.random' (interval is empty)",
        ),
      ),
    );
    expect(
      () => vm.call(random, [5.0, 1.0]),
      throwsA(
        isA<LuaError>().having((e) => e.message, 'message', contains('#2')),
      ),
    );
    expect(
      () => vm.call(random, [1.0, 2.0, 3.0]),
      throwsA(
        isA<LuaError>().having(
          (e) => e.message,
          'message',
          'wrong number of arguments',
        ),
      ),
    );
  });
}
