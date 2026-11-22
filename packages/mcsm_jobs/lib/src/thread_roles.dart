// What each system is asked so a thread runs as the frame's work or as
// background work: the two roles macOS calls user-interactive and utility
// QoS (perf, thread ownership). Pure: the system calls come in through
// [ThreadCalls], so the mapping is tested on every platform; thread_qos.dart
// gives it the real ones.

/// The systems with a mapping.
enum ThreadOs { macos, windows, linux, none }

/// The raw calls about the calling thread. Its "level" is the system's own
/// number for where the thread runs: the QoS class (macOS
/// `qos_class_self`), the priority (Windows `GetThreadPriority`) or the nice
/// value (Linux `getpriority(PRIO_PROCESS, 0)`, which is per thread there).
abstract interface class ThreadCalls {
  int level();
  void setLevel(int level);

  /// Windows `SetThreadInformation(ThreadPowerThrottling)`, the execution
  /// speed bit: true EcoQoS (the efficiency cores, a lower clock), false
  /// opted out, null left to the system.
  void setEcoQos(bool? on);

  /// Linux `sched_getscheduler`/`sched_setscheduler` for the calling thread.
  int policy();
  void setPolicy(int policy);
}

/// macOS QoS classes (`sys/qos.h`).
const macUserInteractive = 0x21, macUtility = 0x11, macDefault = 0x15;

/// Windows thread priorities (`processthreadsapi.h`).
const winAboveNormal = 1, winBelowNormal = -1;

/// Linux scheduling policies (`sched.h`).
const linuxSchedOther = 0, linuxSchedBatch = 3;

/// How far the frame's threads sit above the process's nice on Linux, where
/// RLIMIT_NICE allows it (the engine's raster thread on Android is at -5),
/// and background threads below it (`nice`'s own default step).
const linuxFrameStep = 5, linuxBackgroundStep = 10;

// A restore token meaning "back to SCHED_OTHER" (nice tokens are -20..19).
const _batchToken = 1 << 16;

/// The two roles on one system, given its raw calls and the facts read once
/// per process.
class ThreadRoles {
  ThreadRoles(
    this.os,
    this.calls, {
    this.niced = false,
    this.processNice = 0,
    this.rlimitNice = 0,
  });

  final ThreadOs os;
  final ThreadCalls calls;

  /// The process runs below normal priority (`nice` above 0; a Windows
  /// priority class below normal). Unattended runs (heavy jobs, the land
  /// gate) run so: there a lowered thread ranks below every other such
  /// job's normal threads, and on a busy machine a scene load's workers
  /// starved for minutes. Such a process is already below interactive
  /// work, so its threads keep their place.
  final bool niced;

  /// Linux: the process's nice and RLIMIT_NICE's soft limit (an
  /// unprivileged thread may lower its nice only down to 20 - limit).
  final int processNice, rlimitNice;

  int get _lowestNice => (20 - rlimitNice).clamp(-20, 20);

  /// Linux: the nice the frame's threads run at; above the process's only
  /// where RLIMIT_NICE allows it.
  int get frameNice => (processNice - linuxFrameStep)
      .clamp(_lowestNice, 20)
      .clamp(-20, processNice);

  /// Linux: the nice background work runs at.
  int get backgroundNice => (processNice + linuxBackgroundStep).clamp(-20, 19);

  /// Gives the calling thread the frame's role: macOS user-interactive;
  /// Windows above normal and out of EcoQoS (the engine's raster thread's
  /// priority); Linux [frameNice] where that is allowed. Called per frame
  /// (Dart may run an isolate on any pool thread), so it reads first and
  /// sets only what differs.
  void raise() {
    switch (os) {
      case ThreadOs.macos:
        if (calls.level() != macUserInteractive) {
          calls.setLevel(macUserInteractive);
        }
      case ThreadOs.windows:
        if (calls.level() != winAboveNormal) {
          calls.setLevel(winAboveNormal);
          calls.setEcoQos(false);
        }
      case ThreadOs.linux:
        final target = frameNice;
        if (target >= _lowestNice && calls.level() > target) {
          calls.setLevel(target);
        }
      case ThreadOs.none:
    }
  }

  /// Gives the calling thread the background role for a while; returns
  /// what [restore] puts back (null: nothing changed). macOS utility;
  /// Windows below normal in EcoQoS (not background mode, whose very low
  /// I/O and memory priority would stall a load a frame waits on); Linux
  /// [backgroundNice] where the thread may come back from it, else
  /// SCHED_BATCH (pool threads serve other isolates next, and without
  /// RLIMIT_NICE a raised nice can't be lowered again).
  int? lower() {
    if (niced) return null;
    switch (os) {
      case ThreadOs.macos:
        final prev = calls.level();
        if (prev == macUtility) return null;
        calls.setLevel(macUtility);
        // Unspecified can't be set back; default is what such a thread
        // runs at.
        return prev == 0 ? macDefault : prev;
      case ThreadOs.windows:
        final prev = calls.level();
        // Above 15: GetThreadPriority's error value.
        if (prev <= winBelowNormal || prev > 15) return null;
        calls.setLevel(winBelowNormal);
        calls.setEcoQos(true);
        return prev;
      case ThreadOs.linux:
        final prev = calls.level();
        if (prev >= backgroundNice) return null;
        if (prev >= _lowestNice) {
          calls.setLevel(backgroundNice);
          return prev;
        }
        if (calls.policy() != linuxSchedOther) return null;
        calls.setPolicy(linuxSchedBatch);
        return _batchToken;
      case ThreadOs.none:
        return null;
    }
  }

  /// Puts back what [lower] returned.
  void restore(int? prev) {
    if (prev == null) return;
    switch (os) {
      case ThreadOs.macos:
        calls.setLevel(prev);
      case ThreadOs.windows:
        calls.setLevel(prev);
        // A frame thread was opted out; any other goes back to the system.
        calls.setEcoQos(prev >= winAboveNormal ? false : null);
      case ThreadOs.linux:
        if (prev == _batchToken) {
          calls.setPolicy(linuxSchedOther);
        } else {
          calls.setLevel(prev);
        }
      case ThreadOs.none:
    }
  }

  /// Whether the calling thread runs in the frame's role (null: unknown).
  bool? inFrameRole() => switch (os) {
    ThreadOs.macos => calls.level() == macUserInteractive,
    ThreadOs.windows => calls.level() >= winAboveNormal,
    ThreadOs.linux => calls.level() <= frameNice,
    ThreadOs.none => null,
  };
}
