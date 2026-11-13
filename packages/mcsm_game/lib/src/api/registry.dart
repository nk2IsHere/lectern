// The engine's Lua functions: all registered names, bound or stubbed, with a
// coverage count (spec "Engine API", success criterion 4).
import 'dart:collection';

import 'package:mcsm_lua/mcsm_lua.dart';

import '../lua/script_manager.dart';
import '../scenes/season.dart' show GameExe;

/// Engine API calls by name: a count cell per name, which each binding
/// increments directly (perf: was two string-keyed map operations per call,
/// thousands of calls a frame). Reads as a map of name → count.
final class ApiCallCounts extends MapBase<String, int> {
  final _cells = <String, ApiCallCount>{};

  /// [name]'s cell (made at 0).
  ApiCallCount cell(String name) => _cells[name] ??= ApiCallCount();

  @override
  int? operator [](Object? key) => _cells[key]?.n;

  @override
  void operator []=(String key, int value) => cell(key).n = value;

  @override
  Iterable<String> get keys => _cells.keys;

  @override
  int? remove(Object? key) => _cells.remove(key)?.n;

  @override
  void clear() => _cells.clear();
}

final class ApiCallCount {
  int n = 0;
}

/// Every engine name exists as an ordinary global (scripts wrap and reassign
/// them). An unbound name is a stub: it returns no values, is logged once
/// and counted. A binding takes only where the session's exe has the name
/// ([exeNames], the slice's `engine_api.json`; all names without one) and,
/// for a binding traced in one exe ([bind]'s `tracedIn`), only on that
/// exe.
class EngineApi {
  /// [calls] and [bound] may be shared by successive states (a session's
  /// coverage spans its LoadScript resets).
  EngineApi(
    this.vm,
    this.scripts, {
    void Function(String)? log,
    ApiCallCounts? calls,
    Set<String>? bound,
    this.exe,
    Set<String>? exeNames,
  }) : _exeNames = exeNames == null || exeNames.isEmpty ? null : exeNames,
       _log = log ?? ((_) {}),
       _calls = calls ?? ApiCallCounts(),
       _bound = bound ?? {};

  final LuaVm vm;
  final ScriptManager scripts;
  final void Function(String) _log;
  final ApiCallCounts _calls;
  final Set<String> _bound;

  /// The session's exe; null binds every traced binding.
  final GameExe? exe;
  final Set<String>? _exeNames;

  /// Registers each of [names] as a stub (bound names keep their binding).
  void registerAll(Iterable<String> names) {
    for (final n in names) {
      if (_bound.contains(n)) continue;
      final count = _calls.cell(n);
      vm.globals.set(
        n,
        LuaNative((L) {
          if (++count.n == 1) _log('ScriptError: $n not implemented');
          return 0;
        }, n),
      );
    }
  }

  /// Binds [name] to [fn], counting its calls, where the exe has [name];
  /// with [tracedIn], only on that exe (another exe keeps the binding made
  /// before, or the stub).
  void bind(String name, LuaCFunction fn, {GameExe? tracedIn}) {
    if (!takes(name, tracedIn: tracedIn)) return;
    _bound.add(name);
    final count = _calls.cell(name);
    vm.globals.set(
      name,
      LuaNative((L) {
        count.n++;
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

  /// Whether [bind] binds [name] (with [tracedIn]) in this session.
  bool takes(String name, {GameExe? tracedIn}) =>
      (tracedIn == null || exe == null || tracedIn == exe) &&
      (_exeNames?.contains(name) ?? true);

  /// [bind] for bindings traced in [exe] only.
  void Function(String, LuaCFunction) tracedIn(GameExe exe) =>
      (name, fn) => bind(name, fn, tracedIn: exe);

  bool isBound(String name) => _bound.contains(name);

  /// Name → (calls, implemented), for every registered or bound name.
  Map<String, (int, bool)> coverage() => {
    for (final MapEntry(:key, :value) in _calls.entries)
      key: (value, _bound.contains(key)),
  };
}
