// The calling thread's QoS class on macOS (pthread QoS; perf, thread
// ownership): background work moves to utility, which macOS schedules on
// the efficiency cores, then restores. A no-op elsewhere: Linux can't raise
// a lowered priority back without privileges, and the pool's threads serve
// other isolates afterwards.
import 'dart:ffi';
import 'dart:io' show Platform;

const _utility = 0x11, _default = 0x15;

/// Lowers the calling thread to utility QoS; returns the class to restore
/// (null: nothing changed). Not in a niced process ([processNiced]).
int? lowerThreadQos() {
  final f = _fns;
  if (f == null || processNiced) return null;
  final prev = f.get();
  if (prev == _utility) return null;
  f.set(_utility, 0);
  // Unspecified can't be set back; default is what such a thread runs at.
  return prev == 0 ? _default : prev;
}

/// Restores [prev] from [lowerThreadQos].
void restoreThreadQos(int? prev) {
  if (prev == null) return;
  _fns?.set(prev, 0);
}

/// Whether this process runs below normal priority (`nice`; macOS only).
/// Unattended runs of agents and the land gate run at nice 15
/// (data/work/coordinator/heavy.sh): there a utility-QoS thread ranks below
/// every other nice-15 job's default-QoS threads, and with the machine busy
/// a scene load's workers starved for minutes (the realtime isolate
/// integration test's second session, 2026-10-31: its texture mip chains and
/// .fscene parse waited behind other jobs past the test's 120 s). Such a
/// process is already below the user's work, so its threads keep their
/// class.
final bool processNiced = () {
  if (!Platform.isMacOS) return false;
  try {
    final getpriority = DynamicLibrary.process()
        .lookupFunction<Int32 Function(Int32, Uint32), int Function(int, int)>(
          'getpriority',
        );
    return getpriority(0, 0) > 0; // PRIO_PROCESS, this process
  } on Object {
    return false;
  }
}();

final ({int Function() get, int Function(int, int) set})? _fns = () {
  if (!Platform.isMacOS) return null;
  try {
    final lib = DynamicLibrary.process();
    return (
      get: lib.lookupFunction<Uint32 Function(), int Function()>(
        'qos_class_self',
      ),
      set: lib
          .lookupFunction<
            Int32 Function(Uint32, Int32),
            int Function(int, int)
          >('pthread_set_qos_class_self_np'),
    );
  } on Object {
    return null;
  }
}();
