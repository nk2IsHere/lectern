// The ScriptManager: script threads, their walk and waits (see
// formats/telltale/engine-api/frame.md, "Script threads and waits").
import 'dart:convert';
import 'dart:typed_data';

import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:prismarine_snap/prismarine_snap.dart';

import 'script_thread.dart';

/// Engine-managed Lua threads: a list in creation order (new ones at the
/// tail), started with a nested immediate resume, released by the walk's
/// wait checks or by engine callbacks.
class ScriptManager {
  ScriptManager(
    this.vm, {
    required this.frameNumber,
    required this.flushCounter,
    void Function(String)? log,
  }) : _log = log ?? ((_) {});

  final LuaVm vm;
  final int Function() frameNumber;
  final int Function() flushCounter;
  final void Function(String) _log;

  ScriptThread? _head, _tail;
  final _byCo = <LuaThread, ScriptThread>{};

  /// The thread being resumed, restored after each resume.
  ScriptThread? current;

  /// The handles' shared empty metatable.
  final handleMeta = LuaTable();

  /// A snapshot of the thread list, its index by coroutine, and the
  /// current thread.
  void snapWrite(SnapWriter w) {
    w
      ..ref(_head)
      ..ref(_tail)
      ..map(_byCo, w.ref, w.ref)
      ..ref(current)
      ..ref(handleMeta);
  }

  void snapRead(SnapReader r) {
    _head = r.ref<ScriptThread?>();
    _tail = r.ref<ScriptThread?>();
    r.mapInto(_byCo, r.ref<LuaThread>, r.ref<ScriptThread>);
    current = r.ref<ScriptThread?>();
    if (!identical(r.ref<LuaTable>(), handleMeta)) {
      throw SnapError('the thread handle metatable is not the boot one');
    }
  }

  /// The live threads in list order.
  Iterable<ScriptThread> get threads sync* {
    for (var t = _head; t != null; t = t.next) {
      yield t;
    }
  }

  /// The ScriptThread running on [L], or null on the main state or a
  /// coroutine the engine didn't start.
  ScriptThread? threadOf(LuaThread L) => _byCo[L];

  /// The thread a handle names, live or not; null for anything else.
  ScriptThread? fromHandle(Object? h) {
    if (h is! LuaTable || !identical(h.metatable, handleMeta)) return null;
    final ud = h.getInt(2);
    return ud is LuaUserdata && ud.payload is ScriptThread
        ? ud.payload as ScriptThread
        : null;
  }

  bool isRunningHandle(Object? h) {
    final t = fromHandle(h);
    return t != null && !t.finished;
  }

  /// `ThreadStart`: a new thread at the tail, resumed now
  /// (nested). Null when [fn] isn't a function. [results] receives the
  /// values it returned or yielded.
  ScriptThread? start(
    Object? fn,
    List<Object?> args, {
    LuaThread? from,
    List<Object?>? results,
  }) {
    if (fn is! LuaFunction) return null;
    final co = vm.newThread(fn);
    final ud = LuaUserdata();
    final handle = LuaTable()
      ..setInt(1, co)
      ..setInt(2, ud)
      ..metatable = handleMeta;
    final t = ScriptThread(co, handle);
    ud.payload = t;
    _append(t);
    _byCo[co] = t;
    _resume(t, args, from ?? current?.co ?? vm.mainThread, results);
    return t;
  }

  /// Resumes [t] with [args] as `LuaThread.resume` does, the values it
  /// returned or yielded added to [results] and taken off its stack.
  void _resume(
    ScriptThread t,
    List<Object?> args,
    LuaThread from, [
    List<Object?>? results,
  ]) {
    final saved = current;
    current = t;
    final co = t.co;
    final int status;
    try {
      co.checkStack(args.length);
      for (var i = 0; i < args.length; i++) {
        co.stack[co.top++] = args[i];
      }
      status = co.resumeRaw(from, args.length);
    } finally {
      current = saved;
    }
    if (status != luaOk && status != luaYield) {
      _log('ScriptError: ${_text(co.stack[--co.top])}');
      _finish(t);
      return;
    }
    final n = co.top - (co.ci.func + 1);
    if (results != null) {
      for (var i = co.top - n; i < co.top; i++) {
        results.add(co.stack[i]);
      }
    }
    co.top -= n;
    if (status != luaYield) _finish(t);
  }

  void _finish(ScriptThread t) {
    t.flags |= ScriptThread.finishedFlag;
    t.detach?.call();
    t.detach = null;
  }

  void _append(ScriptThread t) {
    t.prev = _tail;
    t.next = null;
    if (_tail == null) {
      _head = t;
    } else {
      _tail!.next = t;
    }
    _tail = t;
    t.linked = true;
  }

  void _destroy(ScriptThread t) {
    if (!t.linked) return;
    t.linked = false;
    if (t.prev == null) {
      _head = t.next;
    } else {
      t.prev!.next = t.next;
    }
    if (t.next == null) {
      _tail = t.prev;
    } else {
      t.next!.prev = t.prev;
    }
    _byCo.remove(t.co);
    t.handle.setInt(2, null);
  }

  /// The walk: `next` is taken before each update; a finished
  /// thread is destroyed right after its visit.
  void walk(double dt) {
    var cur = _head;
    while (cur != null) {
      final next = cur.next;
      _update(cur, dt);
      if (cur.finished) _destroy(cur);
      cur = next;
    }
  }

  /// A thread's visit: one wait branch, then a resume in the same visit when
  /// nothing blocks.
  void _update(ScriptThread t, double dt) {
    if (t.finished) return;
    final f = t.flags;
    if (f & ScriptThread.waitObject != 0) {
      // No wait objects are modelled (network, platform waits).
    } else if (f & ScriptThread.sleepWait != 0) {
      // The timer and the frame dt are floats.
      t.timer = f32(t.timer - f32(dt));
      if (t.timer <= 0) {
        t.timer = 0;
        t.flags &= ~ScriptThread.sleepWait;
      }
    } else if (f & ScriptThread.nextFrameWait != 0) {
      if (frameNumber() != t.frame) t.flags &= ~ScriptThread.nextFrameWait;
    } else if (f & ScriptThread.callbacksWait != 0) {
      if (flushCounter() != t.callbackCount) {
        t.flags &= ~ScriptThread.callbacksWait;
      }
    }
    if (t.flags & ScriptThread.blocking == 0) {
      _resume(t, const [], vm.mainThread);
    }
  }

  /// `Yield`: no flag; a no-op outside a ScriptThread.
  int yieldPlain(LuaThread L) => threadOf(L) == null ? 0 : L.yield(0);

  /// `Sleep(s)`: the frame dt counts it down; a no-op outside a
  /// ScriptThread.
  int yieldSleep(LuaThread L, double seconds) {
    final t = threadOf(L);
    if (t == null) return 0;
    t.timer = f32(seconds);
    t.flags |= ScriptThread.sleepWait;
    return L.yield(0);
  }

  /// `WaitForNextFrame`; outside a ScriptThread a (silent)
  /// ScriptError, no yield.
  int yieldNextFrame(LuaThread L) {
    final t = threadOf(L);
    if (t == null) {
      _log('ScriptError: WaitForNextFrame outside a script thread');
      return 0;
    }
    t.frame = frameNumber();
    t.flags |= ScriptThread.nextFrameWait;
    return L.yield(0);
  }

  /// `WaitForCallbacks`: released after the next flush.
  int yieldCallbacks(LuaThread L) {
    final t = threadOf(L);
    if (t == null) {
      _log('ScriptError: WaitForCallbacks outside a script thread');
      return 0;
    }
    t.callbackCount = flushCounter();
    t.flags |= ScriptThread.callbacksWait;
    return L.yield(0);
  }

  /// A controller or dialog wait: [register] attaches the release callback.
  /// On the main state the yield raises the VM's error, as the exe's does.
  int yieldOn(LuaThread L, int flag, void Function(ScriptThread) register) {
    final t = threadOf(L);
    if (t != null) {
      t.flags |= flag;
      register(t);
    }
    return L.yield(0);
  }

  /// A controller or dialog callback releasing [t]: resumed now (nested)
  /// unless ThreadSleep'd or otherwise blocked.
  void release(ScriptThread t, int flag) {
    if (t.finished) return;
    t.flags &= ~flag;
    t.detach = null;
    if (t.flags & ScriptThread.blocking == 0) {
      _resume(t, const [], current?.co ?? vm.mainThread);
    }
  }

  /// `ThreadKill`: finished and detached; unlinked at its next visit.
  void kill(ScriptThread t) => _finish(t);

  /// `ThreadSleep`.
  void sleep(ScriptThread t) {
    t.sleepCount++;
    t.flags |= ScriptThread.sleeping;
  }

  /// `ThreadWake`: at count 0 the thread resumes now if nothing else blocks.
  void wake(ScriptThread t) {
    if (t.sleepCount == 0) return;
    if (--t.sleepCount > 0) return;
    t.flags &= ~ScriptThread.sleeping;
    if (!t.finished && t.flags & ScriptThread.blocking == 0) {
      _resume(t, const [], current?.co ?? vm.mainThread);
    }
  }

  /// The LoadScript reset: every thread killed and destroyed.
  void killAll() {
    for (final t in [...threads]) {
      _finish(t);
      _destroy(t);
    }
    current = null;
  }

  /// `DoString`: compiled with the text as chunk name; `FAILED`
  /// on a compile error; else run as a thread whose returned or first
  /// yielded values come back as strings, the thread then killed if there
  /// were any.
  List<String> doString(String text) {
    final LuaClosure fn;
    try {
      fn = vm.load(Uint8List.fromList(latin1.encode(text)), text);
    } on LuaLoadError catch (e) {
      _log('ScriptOutput: $e');
      return const ['FAILED'];
    }
    final values = <Object?>[];
    final t = start(fn, const [], results: values)!;
    final out = [for (final v in values) _text(v)];
    if (values.isNotEmpty && !t.finished) kill(t);
    return out;
  }

  /// A main-state pcall (agent-setup and camera callbacks, EnginePostUpdate,
  /// script files at a reset): errors and refused yields are swallowed.
  List<Object?> pcallMain(Object? fn, List<Object?> args) {
    try {
      return vm.call(fn, args);
    } on LuaError catch (e) {
      _log('ScriptError: ${e.message}');
      return const [];
    }
  }

  /// `luaL_tolstring` of [v] (nil → "nil").
  String tolstring(Object? v) => _text(v);

  /// `luaL_tolstring` of [v].
  String _text(Object? v) {
    final L = vm.mainThread;
    final base = L.top;
    try {
      L.push(v);
      return L.toLString(-1) ?? '';
    } on LuaError catch (e) {
      _log('ScriptError: ${e.message}');
      return '';
    } finally {
      L.top = base;
    }
  }
}
