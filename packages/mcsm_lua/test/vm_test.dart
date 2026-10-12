import "dart:typed_data";
import 'dart:io';

import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:test/test.dart';

void main() {
  LuaClosure fixture(LuaVm vm, String name) => vm.load(
    File('test/fixtures/$name.luac').readAsBytesSync(),
    '@$name.lua',
  );

  test('vm.call returns all results', () {
    final vm = LuaVm();
    final fns = vm.call(fixture(vm, 'multi'), const []);
    expect(vm.call(fns[0], [1.0, 2.0]), [1.0, 2.0, 3.0]);
    expect(vm.mainThread.top, 1);
  });

  test('C stack overflow for deeply nested native -> Lua calls', () {
    final vm = LuaVm();
    final fns = vm.call(fixture(vm, 'multi'), const []);
    late LuaNative deeper;
    deeper = LuaNative((L) {
      final n = L.checkNumber(1);
      L.push(fns[1]);
      L.push(deeper);
      L.push(n + 1);
      L.call(2, 1);
      return 1;
    });
    expect(
      () => vm.call(deeper, [0.0]),
      throwsA(isA<LuaError>().having((e) => e.message, 'message', contains('C stack overflow'))),
    );
    // The main thread is usable again afterwards.
    expect(vm.call(fns[0], [1.0, 1.0]), [1.0, 1.0, 2.0]);
  });

  test('stack overflow for runaway recursion', () {
    final vm = LuaVm();
    final f = vm.call(fixture(vm, 'recurse'), const []).single;
    expect(
      () => vm.call(f, const []),
      throwsA(isA<LuaError>().having((e) => e.message, 'message', 'recurse.lua:2: stack overflow')),
    );
  });

  test('loading text is the interim error until sp4b', () {
    expect(
      () => LuaVm().load(Uint8List.fromList('return 1'.codeUnits), '=x'),
      throwsA(isA<LuaLoadError>()),
    );
  });
}
