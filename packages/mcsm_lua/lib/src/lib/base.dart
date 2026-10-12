// Ported from Lua 5.2.3 lbaselib.c (MIT; see LICENSE-lua).

import '../state.dart';
import '../vm.dart' show isFalse;

int _error(LuaThread L) {
  final level = L.optInteger(2, 1);
  L.setTop(1);
  final v = L.arg(1);
  if ((v is String || v is double) && level > 0) {
    L.set(1, '${L.where(level)}${L.toStr(1)}');
  }
  return L.error();
}

int _finishPcall(LuaThread L, bool ok) {
  L.push(ok);
  L.replace(1);
  return L.getTop();
}

int _pcall(LuaThread L) {
  L.checkAny(1);
  L.push(null);
  L.insert(1);
  final status = L.pcall(L.getTop() - 2, luaMultRet, 0);
  return _finishPcall(L, status == luaOk);
}

int _xpcall(LuaThread L) {
  final n = L.getTop();
  if (n < 2) L.argError(2, 'value expected');
  L.pushValue(1);
  L.copy(2, 1);
  L.replace(2);
  final status = L.pcall(n - 2, luaMultRet, 1);
  return _finishPcall(L, status == luaOk);
}

int _assert(LuaThread L) {
  if (isFalse(L.arg(1))) L.luaError(L.optString(2, 'assertion failed!')!);
  return L.getTop();
}

/// The base library's error functions (lbaselib.c), stock behaviour.
final baseErrorFunctions = <String, LuaCFunction>{
  'assert': _assert,
  'error': _error,
  'pcall': _pcall,
  'xpcall': _xpcall,
};
