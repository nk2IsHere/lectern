import 'package:mcsm_lua/mcsm_lua.dart';

/// Test-only stand-ins for print/setmetatable/type/next/pairs until the base
/// library exists (plan sp4a Task 8 replaces them).
void installMiniBase(LuaVm vm) {
  final g = vm.globals;
  baseErrorFunctions.forEach((k, f) => g.set(k, LuaNative(f, k)));
  g.set('coroutine', coroutineLibrary());
  String show(Object? v) {
    final ts = vm.metatableOf(v)?.getStr('__tostring');
    if (ts != null) return show(vm.call(ts, [v]).first);
    return switch (v) {
      null => 'nil',
      bool b => '$b',
      double d => numberToString(d, vm.profile),
      String s => s,
      _ => '${luaTypeName(v)}: ?',
    };
  }
  g.set('print', LuaNative((L) {
    final n = L.getTop();
    vm.host.write('${[for (var i = 1; i <= n; i++) show(L.arg(i))].join('\t')}\n');
    return 0;
  }));
  g.set('setmetatable', LuaNative((L) {
    L.checkTable(1).metatable = L.arg(2) as LuaTable?;
    L.setTop(1);
    return 1;
  }));
  g.set('type', LuaNative((L) {
    L.push(luaTypeName(L.arg(1)));
    return 1;
  }));
  final next = LuaNative((L) {
    final r = L.checkTable(1).next(L.arg(2));
    if (r == null) {
      L.push(null);
      return 1;
    }
    L.push(r.$1);
    L.push(r.$2);
    return 2;
  });
  g.set('next', next);
  g.set('pairs', LuaNative((L) {
    L.push(next);
    L.pushValue(1);
    L.push(null);
    return 3;
  }));
}
