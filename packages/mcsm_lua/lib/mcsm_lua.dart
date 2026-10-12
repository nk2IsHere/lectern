/// Lua 5.2.3 as GameApp.exe embeds it: float32 numbers, the exe's library
/// patches and overrides, threads, and the chunk codec.
library;

export 'src/codec.dart';
export 'src/debug.dart' show LuaDebugInfo, chunkId, getFunctionInfo, getStackInfo, traceback;
export 'src/lib/base.dart' show baseErrorFunctions;
export 'src/lib/coroutine.dart' show coroutineLibrary;
export 'src/number.dart';
export 'src/opcodes.dart';
export 'src/profile.dart';
export 'src/proto.dart';
export 'src/state.dart';
export 'src/table.dart';
export 'src/value.dart';
