/// Lua 5.2.3 as GameApp.exe embeds it: float32 numbers, the exe's library
/// patches and overrides, threads, and the chunk codec.
library;

export 'src/codec.dart';
export 'src/compiler.dart';
export 'src/config.dart';
export 'src/crt_msvc.dart' show MsvcRuntime;
export 'src/crt_ucrt.dart' show UcrtRuntime, ucrtForcePoint;
export 'src/debug.dart'
    show LuaDebugInfo, chunkId, getFunctionInfo, getStackInfo, traceback;
export 'src/exe_chunks.dart';
export 'src/lib/math_stock.dart'
    show luaRestoreCounters, luaSnapCounters, luaStockRandSeed;
export 'src/host.dart';
export 'src/libs.dart' show openLibs;
export 'src/number.dart';
export 'src/opcodes.dart';
export 'src/profile.dart';
export 'src/profile_numbers.dart';
export 'src/proto.dart';
export 'src/rng.dart';
export 'src/runtime.dart';
export 'src/snapshot.dart';
export 'src/state.dart';
export 'src/table.dart';
export 'src/value.dart';
