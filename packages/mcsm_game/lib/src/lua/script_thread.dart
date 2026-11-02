// A ScriptThread (see formats/telltale/engine-api/frame.md, "Script threads
// and waits").
import 'package:mcsm_lua/mcsm_lua.dart';

/// One engine-managed coroutine: its wait flags, timers and handle.
class ScriptThread {
  ScriptThread(this.co, this.handle);

  final LuaThread co;

  /// The Lua handle: `{[1] = co, [2] = <userdata>}` with the shared empty
  /// metatable; `[2]` is cleared when the thread is destroyed.
  final LuaTable handle;

  int flags = 0;
  int sleepCount = 0;
  double timer = 0;
  int frame = 0, callbackCount = 0;

  /// Detaches a controller or dialog wait registration.
  void Function()? detach;

  ScriptThread? prev, next;
  bool linked = false;

  static const sleeping = 0x2;
  static const finishedFlag = 0x4;
  static const sleepWait = 0x20;
  static const controllerWait = 0x40;
  static const dlgWait = 0x80;
  static const waitObject = 0x100;
  static const nextFrameWait = 0x200;
  static const callbacksWait = 0x400;
  static const noSleep = 0x1000;

  /// Flags that keep a thread from resuming (0x7f6).
  static const blocking = 0x7f6;

  bool get finished => flags & finishedFlag != 0;
}
