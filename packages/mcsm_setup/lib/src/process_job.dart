// Windows does not end the processes that a process started when it ends.
// A job object with JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE ends them all once
// its last handle closes, which the system does for an ended process.
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

/// A Windows job object that holds a process and every process that it
/// starts. The processes end when [terminate] is called or when the
/// process that holds the job ends. On macOS and Linux no job is made.
final class ProcessJob {
  ProcessJob._(this._handle);

  final int _handle;

  /// Puts the process [pid] in a new job of this process. Returns null on
  /// macOS and Linux or when Windows refuses. A process that [pid] started
  /// before the call stays outside the job.
  static ProcessJob? of(int pid) {
    if (!Platform.isWindows) return null;
    final process = OpenProcess(
      PROCESS_SET_QUOTA | PROCESS_TERMINATE,
      FALSE,
      pid,
    );
    if (process == 0) return null;
    try {
      return _assigned(process);
    } finally {
      CloseHandle(process);
    }
  }

  /// Puts this process in a new job that only this process holds, so the
  /// processes that it starts end with it. Does nothing on macOS and Linux.
  /// Returns whether a job holds this process.
  static bool holdChildren() {
    if (!Platform.isWindows) return false;
    // The job's handle stays open for the life of the process.
    return _assigned(GetCurrentProcess()) != null;
  }

  static ProcessJob? _assigned(int process) {
    final job = CreateJobObject(nullptr, nullptr);
    if (job == 0) return null;
    // JOBOBJECT_EXTENDED_LIMIT_INFORMATION is 144 bytes on 64-bit Windows,
    // its LimitFlags at 16.
    final info = calloc<Uint8>(_extendedLimitSize);
    try {
      (info + 16).cast<Uint32>().value = _killOnJobClose;
      final ok =
          SetInformationJobObject(
                job,
                JobObjectExtendedLimitInformation,
                info.cast(),
                _extendedLimitSize,
              ) !=
              0 &&
          AssignProcessToJobObject(job, process) != 0;
      if (!ok) {
        CloseHandle(job);
        return null;
      }
      return ProcessJob._(job);
    } finally {
      calloc.free(info);
    }
  }

  /// Ends every process of the job.
  void terminate() => TerminateJobObject(_handle, 1);

  /// Closes this process's handle of the job, which ends every process of
  /// the job that still runs.
  void close() => CloseHandle(_handle);
}

const _killOnJobClose = 0x2000;
const _extendedLimitSize = 144;
