// Thread and wait bindings (see formats/telltale/engine-api/frame.md,
// "Script threads and waits").
import 'package:mcsm_lua/mcsm_lua.dart';

import '../lua/script_manager.dart';

void _set(LuaVm vm, String name, LuaCFunction fn) =>
    vm.globals.set(name, LuaNative(fn, name));

/// `Yield`, `Sleep`, `WaitForNextFrame`, `WaitForCallbacks`, `ThreadStart`,
/// `ThreadKill`, `ThreadIsRunning`, `GetCurrentThread`, `ThreadSleep`,
/// `ThreadWake`, `ThreadSleepAll`/`ThreadWakeAll` (no-ops), as globals.
/// [bind] defaults to setting the global directly (an [EngineApi] passes its
/// counting binder).
// alloc-setup: binds once; its closures are what the scripts call.
void bindThreadApi(
  LuaVm vm,
  ScriptManager sm, {
  required double Function() frameTime,
  void Function(String name, LuaCFunction fn)? bind,
  void Function(LuaThread L)? onFrameTime,
}) {
  final b = bind ?? (String n, LuaCFunction f) => _set(vm, n, f);
  b('Yield', sm.yieldPlain);
  b('Sleep', (L) {
    final s = L.arg(1);
    final secs = s is double
        ? s
        : (s is String ? double.tryParse(s) ?? 0 : 0.0);
    L.setTop(0);
    return sm.yieldSleep(L, secs);
  });
  b('WaitForNextFrame', sm.yieldNextFrame);
  b('WaitForCallbacks', sm.yieldCallbacks);
  // DoString: ScriptManager.doString's strings, one per value.
  b('DoString', (L) {
    final text = L.toStr(1) ?? '';
    L.setTop(0);
    final out = sm.doString(text);
    for (final v in out) {
      L.push(v);
    }
    return out.length;
  });
  b('ThreadStart', (L) {
    final n = L.getTop();
    final fn = L.arg(1);
    final args = [for (var i = 2; i <= n; i++) L.arg(i)];
    L.setTop(0);
    final t = sm.start(fn, args, from: L);
    if (t == null) return 0;
    L.push(t.handle);
    return 1;
  });
  b('ThreadKill', (L) {
    final t = sm.fromHandle(L.arg(1));
    if (t != null && !t.finished) sm.kill(t);
    return 0;
  });
  b('ThreadIsRunning', (L) {
    final n = L.getTop();
    var running = false;
    if (L.arg(1) != null) {
      for (var i = 1; i <= n; i++) {
        if (sm.isRunningHandle(L.arg(i))) running = true;
      }
    }
    L.push(running);
    return 1;
  });
  b('GetCurrentThread', (L) {
    final t = sm.threadOf(L);
    if (t == null) return 0;
    L.push(t.handle);
    return 1;
  });
  b('ThreadSleep', (L) {
    final t = sm.fromHandle(L.arg(1));
    if (t != null && !t.finished) sm.sleep(t);
    return 0;
  });
  b('ThreadWake', (L) {
    final t = sm.fromHandle(L.arg(1));
    if (t != null && !t.finished) sm.wake(t);
    return 0;
  });
  b('ThreadSleepAll', (L) => 0);
  b('ThreadWakeAll', (L) => 0);
  b('GetFrameTime', (L) {
    onFrameTime?.call(L);
    L.push(frameTime());
    return 1;
  });
}
