// The priority of a run of the tool that stages an episode beside a new
// season's first episode. The run takes the processors and the disk that
// the first episode leaves.
//
// macOS starts the process with the utility class of service
// (`taskpolicy -c utility`), which lowers its processor priority and its
// disk's tier for its whole run. The background band throttled a stage
// until it did nearly nothing beside a first episode. Linux starts the
// process under `nice -n 10` with the lowest disk priority of the
// best-effort class. A process without privileges may only lower its
// priority there, and the run keeps it until it ends. Windows gives the
// process the priority class BelowNormal and then Normal again through
// PowerShell.

import 'dart:io';

/// The steps that lower and raise the priority of a run of the tool.
abstract interface class RunPriority {
  /// The words that the run's command line starts with.
  List<String> get prefix;

  /// Lowers the priority of the process [pid].
  Future<void> lower(int pid);

  /// Gives the process [pid] its normal priority again where the system
  /// allows it.
  Future<void> raise(int pid);

  /// The priority of this system.
  static RunPriority get system => Platform.isMacOS
      ? const _MacPriority()
      : Platform.isWindows
      ? const _WindowsPriority()
      : _LinuxPriority();
}

/// Leaves every run at normal priority, as tests do.
final class NoPriority implements RunPriority {
  const NoPriority();
  @override
  List<String> get prefix => const [];
  @override
  Future<void> lower(int pid) async {}
  @override
  Future<void> raise(int pid) async {}
}

/// Runs [exe] with [args] and ignores a failure. A run at the wrong
/// priority makes the same files.
Future<void> _quiet(String exe, List<String> args) async {
  try {
    await Process.run(exe, args);
  } on ProcessException {
    return;
  }
}

final class _MacPriority implements RunPriority {
  const _MacPriority();
  @override
  List<String> get prefix => const ['taskpolicy', '-c', 'utility'];
  @override
  Future<void> lower(int pid) async {}
  @override
  Future<void> raise(int pid) async {}
}

final class _LinuxPriority implements RunPriority {
  @override
  late final List<String> prefix = [
    if (_on('nice')) ...['nice', '-n', '10'],
    if (_on('ionice')) ...['ionice', '-c', '2', '-n', '7'],
  ];

  /// Whether the program [name] is in one of the folders of `PATH`.
  static bool _on(String name) => (Platform.environment['PATH'] ?? '')
      .split(':')
      .any((d) => d.isNotEmpty && File('$d/$name').existsSync());

  @override
  Future<void> lower(int pid) async {}
  @override
  Future<void> raise(int pid) async {}
}

final class _WindowsPriority implements RunPriority {
  const _WindowsPriority();
  @override
  List<String> get prefix => const [];
  Future<void> _set(int pid, String level) => _quiet('powershell', [
    '-NoProfile',
    '-NonInteractive',
    '-Command',
    '(Get-Process -Id $pid).PriorityClass = "$level"',
  ]);
  @override
  Future<void> lower(int pid) => _set(pid, 'BelowNormal');
  @override
  Future<void> raise(int pid) => _set(pid, 'Normal');
}
