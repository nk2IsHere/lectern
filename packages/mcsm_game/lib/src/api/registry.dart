// The engine's Lua functions: all registered names, bound or stubbed, with a
// coverage count (spec "Engine API", success criterion 4).
import 'package:mcsm_lua/mcsm_lua.dart';

import '../lua/script_manager.dart';

/// Every engine name exists as an ordinary global (scripts wrap and reassign
/// them). An unbound name is a stub: it returns no values, is logged once
/// and counted.
class EngineApi {
  /// [calls] and [bound] may be shared by successive states (a session's
  /// coverage spans its LoadScript resets).
  EngineApi(
    this.vm,
    this.scripts, {
    void Function(String)? log,
    Map<String, int>? calls,
    Set<String>? bound,
  }) : _log = log ?? ((_) {}),
       _calls = calls ?? {},
       _bound = bound ?? {};

  final LuaVm vm;
  final ScriptManager scripts;
  final void Function(String) _log;
  final Map<String, int> _calls;
  final Set<String> _bound;

  /// Registers each of [names] as a stub (bound names keep their binding).
  void registerAll(Iterable<String> names) {
    for (final n in names) {
      if (_bound.contains(n)) continue;
      vm.globals.set(
        n,
        LuaNative((L) {
          final c = _calls[n] = (_calls[n] ?? 0) + 1;
          if (c == 1) _log('ScriptError: $n not implemented');
          return 0;
        }, n),
      );
      _calls.putIfAbsent(n, () => 0);
    }
  }

  /// Binds [name] to [fn], counting its calls.
  void bind(String name, LuaCFunction fn) {
    _bound.add(name);
    _calls.putIfAbsent(name, () => 0);
    vm.globals.set(
      name,
      LuaNative((L) {
        _calls[name] = _calls[name]! + 1;
        try {
          return fn(L);
        } catch (e, st) {
          if (isLuaSignal(e)) rethrow;
          // A host-side failure stays silent to Lua (nothing returned) but
          // not to us: the dev log has it with the Dart stack.
          final at = '$st'.split('\n').take(3).join(' | ');
          _log('ScriptError: $name failed: $e ($at)');
          L.setTop(0);
          return 0;
        }
      }, name),
    );
  }

  bool isBound(String name) => _bound.contains(name);

  /// Name → (calls, implemented), for every registered or bound name.
  Map<String, (int, bool)> coverage() => {
    for (final MapEntry(:key, :value) in _calls.entries)
      key: (value, _bound.contains(key)),
  };
}
