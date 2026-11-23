import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:test/test.dart';

/// Dart exceptions from natives never corrupt a thread, and inputs that C
/// handles quietly don't raise Dart errors.
void main() {
  LuaTable lib(LuaVm vm, String name) => vm.globals.getStr(name) as LuaTable;

  test('a position capture in a back-reference fails the match (C size_t)', () {
    final vm = LuaVm(config: LuaProfile.stock);
    final find = lib(vm, 'string').getStr('find');
    expect(vm.call(vm.globals.getStr('pcall'), [find, 'abc', '()%1']), [
      true,
      null,
    ]);
  });

  test('a Dart exception through pcall restores the thread and propagates', () {
    final vm = LuaVm(config: LuaProfile.stock);
    final boom = LuaNative((L) => throw StateError('bug'));
    final L = vm.mainThread;
    for (var i = 0; i < 3; i++) {
      expect(
        () => vm.call(vm.globals.getStr('pcall'), [boom]),
        throwsStateError,
      );
      expect([L.ciIndex, L.nny, L.nCcalls, L.top], [0, 1, 0, 1]);
    }
  });

  test('a Dart exception in a coroutine kills it and propagates', () {
    final vm = LuaVm(config: LuaProfile.stock);
    final t = vm.newThread(LuaNative((L) => throw StateError('bug')));
    expect(() => t.resume(const []), throwsStateError);
    expect(t.statusFrom(vm.mainThread), 'dead');
    expect(vm.mainThread.nCcalls, 0);
  });

  test('os.date / os.difftime with non-finite times raise no Dart error', () {
    final vm = LuaVm(config: LuaProfile.stock);
    final os = lib(vm, 'os');
    expect(
      () => vm.call(os.getStr('date'), ['%Y', double.infinity]),
      returnsNormally,
    );
    expect(
      () => vm.call(os.getStr('difftime'), [double.infinity]),
      returnsNormally,
    );
  });

  test("gameApp debug.traceback returns ''", () {
    final vm = LuaVm(config: LuaProfile.gameApp);
    expect(vm.call(lib(vm, 'debug').getStr('traceback'), ['msg']), ['']);
    final stock = LuaVm(config: LuaProfile.stock);
    expect(
      stock.call(lib(stock, 'debug').getStr('traceback'), ['msg']).single,
      startsWith('msg\nstack traceback:'),
    );
  });
}
