// The swap of the installed bundle for another one: a new release's after
// an update or the kept one after Go Back. It runs in a helper process
// after the player has quit.
import 'dart:async';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart' show slashed;
import 'package:win32/win32.dart' as win;

/// Waits until the process [pid] has ended, at most [limit]. Returns
/// whether it ended.
Future<bool> waitForExit(
  int pid, {
  Duration limit = const Duration(seconds: 60),
}) async {
  final clock = Stopwatch()..start();
  if (Platform.isWindows) {
    const synchronize = 0x00100000;
    final h = win.OpenProcess(synchronize, win.FALSE, pid);
    // No handle means that no process has the id any more.
    if (h == 0) return true;
    try {
      while (clock.elapsed < limit) {
        if (win.WaitForSingleObject(h, 100) == win.WAIT_OBJECT_0) return true;
        await Future<void>.delayed(Duration.zero);
      }
      return false;
    } finally {
      win.CloseHandle(h);
    }
  }
  while (clock.elapsed < limit) {
    final r = await Process.run('kill', ['-0', '$pid']);
    if (r.exitCode != 0) return true;
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  return false;
}

/// Swaps the installed bundle [into] for the bundle [from]. Waits for the
/// process [waitPid] to end first, keeps the installed bundle in the folder
/// [keep] and starts [relaunch] at the end. The folder above [keep] holds
/// one version. The others are deleted, except the one that holds [from].
/// Each step is a line to [log]. Returns 0 on success. A failed move puts
/// the installed bundle back and starts it again.
Future<int> swapBundle({
  required String from,
  required String into,
  required String keep,
  int? waitPid,
  String? relaunch,
  required void Function(String line) log,
  Duration waitLimit = const Duration(seconds: 60),
}) async {
  from = slashed(from);
  into = slashed(into);
  keep = slashed(keep);
  if (waitPid != null) {
    log('self-update: waiting for process $waitPid to end');
    if (!await waitForExit(waitPid, limit: waitLimit)) {
      log(
        'self-update: process $waitPid did not end in $waitLimit, '
        'nothing changed',
      );
      return 1;
    }
  }
  if (FileSystemEntity.typeSync(from) == FileSystemEntityType.notFound) {
    log('self-update: no bundle at $from, nothing changed');
    await _start(relaunch, log);
    return 1;
  }
  final versions = Directory(keep).parent;
  versions.createSync(recursive: true);
  for (final e in versions.listSync()) {
    final p = slashed(e.path);
    if (p == keep || from.startsWith('$p/')) continue;
    log('self-update: deleting the older kept version $p');
    _delete(p);
  }
  if (FileSystemEntity.typeSync(keep) != FileSystemEntityType.notFound) {
    _delete(keep);
  }
  Directory(keep).createSync(recursive: true);
  final kept = '$keep/${into.split('/').last}';
  log('self-update: moving $into to $kept');
  if (!await _move(into, kept, log)) {
    log('self-update: $into could not be moved, nothing changed');
    await _start(relaunch, log);
    return 1;
  }
  log('self-update: moving $from to $into');
  if (!await _move(from, into, log)) {
    log('self-update: $from could not be moved, putting $kept back');
    if (!await _move(kept, into, log)) {
      log('self-update: $kept could not be put back to $into');
      return 2;
    }
    await _start(relaunch, log);
    return 1;
  }
  if (Platform.isMacOS) {
    await Process.run('xattr', ['-dr', 'com.apple.quarantine', into]);
  }
  final fromParent = Directory(from).parent;
  if (slashed(fromParent.path).startsWith('${slashed(versions.path)}/') &&
      fromParent.listSync().isEmpty) {
    fromParent.deleteSync();
  }
  log('self-update: done');
  await _start(relaunch, log);
  return 0;
}

/// Moves [from] to [to], a file or a folder. Retries for ten seconds while
/// Windows still holds a file of the bundle open, then copies when the two
/// are on different disks.
Future<bool> _move(String from, String to, void Function(String) log) async {
  final clock = Stopwatch()..start();
  while (true) {
    try {
      _rename(from, to);
      return true;
    } on FileSystemException catch (e) {
      // EXDEV on macOS and Linux, ERROR_NOT_SAME_DEVICE on Windows.
      final crossDevice =
          e.osError?.errorCode == 18 ||
          (Platform.isWindows && e.osError?.errorCode == 17);
      if (crossDevice) return _copyThenDelete(from, to, log);
      if (clock.elapsed > const Duration(seconds: 10)) {
        log('self-update: $e');
        return false;
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
  }
}

void _rename(String from, String to) =>
    switch (FileSystemEntity.typeSync(from, followLinks: false)) {
      FileSystemEntityType.directory => Directory(from).renameSync(to),
      _ => File(from).renameSync(to),
    };

bool _copyThenDelete(String from, String to, void Function(String) log) {
  final r = Platform.isWindows
      ? Process.runSync('robocopy', [from, to, '/E', '/NFL', '/NDL', '/NJH'])
      : Process.runSync('cp', ['-a', from, to]);
  // robocopy ends with 0 to 7 when it copied without errors.
  final ok = Platform.isWindows ? r.exitCode < 8 : r.exitCode == 0;
  if (!ok) {
    log('self-update: copying $from to $to failed: ${r.stderr}');
    _delete(to);
    return false;
  }
  _delete(from);
  return true;
}

void _delete(String path) {
  try {
    switch (FileSystemEntity.typeSync(path, followLinks: false)) {
      case FileSystemEntityType.directory:
        Directory(path).deleteSync(recursive: true);
      case FileSystemEntityType.notFound:
        break;
      default:
        File(path).deleteSync();
    }
  } on FileSystemException {
    // A kept version that does not delete stays until the next swap.
  }
}

Future<void> _start(String? path, void Function(String) log) async {
  if (path == null) return;
  log('self-update: starting $path');
  try {
    if (Platform.isMacOS) {
      // A start through `open` gets the environment of the session. The
      // player's own variables go along, such as the data folder in
      // MCSM_DATA.
      await Process.run('open', [
        for (final MapEntry(:key, :value) in Platform.environment.entries)
          if (key.startsWith('MCSM_')) ...['--env', '$key=$value'],
        path,
      ]);
      return;
    }
    await Process.start(
      path,
      const [],
      workingDirectory: File(path).parent.path,
      mode: ProcessStartMode.detached,
    );
  } on ProcessException catch (e) {
    log('self-update: $path did not start: ${e.message}');
  }
}
