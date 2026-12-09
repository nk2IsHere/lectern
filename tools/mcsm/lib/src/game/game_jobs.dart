// Several overlays of the game folder made or migrated at once. The slicer
// and the cook run on one isolate, so each overlay gets a process of this
// tool of its own, and a machine's processors work side by side.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:prismarine_jobs/prismarine_jobs.dart';

/// The memory one overlay's process holds at its peak, measured at 1.1 to
/// 1.7 GB for S1's remakes, and the memory left to the system.
const _jobMb = 2048, _systemMb = 2048;

/// The overlays made or migrated at once by default: one per processor but
/// one, as each process keeps about one busy, and as many as the memory
/// that the system has [memory] for. macOS gives no available memory next to
/// its file cache, so half the machine's memory stands for it there.
int defaultJobs({MemoryReadings? memory}) {
  final m = memory ?? readMemory();
  final room = [
    m.availableMb ?? m.physicalMb ~/ 2,
    ?m.cgroupRoomMb,
    ?m.commitRoomMb,
  ].reduce(min);
  final byMemory = (room - _systemMb) ~/ _jobMb;
  return min(Platform.numberOfProcessors - 1, byMemory).clamp(1, 16);
}

/// The command line that starts this tool again: a compiled executable
/// alone, or the Dart VM with its own arguments and this script.
List<String> selfCommand() {
  final exe = Platform.resolvedExecutable;
  final script = Platform.script.toFilePath();
  if (script == exe) return [exe];
  return [exe, ...Platform.executableArguments, script];
}

/// Runs this tool with [argsOf] of each of [names] in a process of its own,
/// at most [jobs] at once, and returns the names whose run failed. A free
/// slot takes the first name whose run can start: a name that [after] maps
/// to another of [names] waits until that run ended well and fails without
/// a process when it failed. A child's `progress:` lines go to [progress]
/// without its count, its `game:` lines to [out] under its name and its
/// other lines to [out]. Each child gets `--stop-with-stdin` from the
/// caller and ends when its standard input closes with this process.
/// [environment], or the name's own [environmentOf], is added to a child's.
/// [onEnd] gets each name with whether its run succeeded, before a run that
/// waits for it starts. [command] replaces this tool's command in tests.
Future<Set<String>> runEach(
  List<String> names,
  List<String> Function(String name) argsOf, {
  required int jobs,
  required StringSink out,
  required void Function(String) progress,
  Map<String, String> environment = const {},
  Map<String, String> Function(String name)? environmentOf,
  Map<String, String> after = const {},
  void Function(String name, bool ok)? onEnd,
  List<String>? command,
}) async {
  final cmd = command ?? selfCommand();
  final failed = <String>{}, done = <String>{};
  final queue = [...names];
  var running = 0;
  Completer<void>? changed;
  void ended(String name, bool ok) {
    onEnd?.call(name, ok);
    (ok ? done : failed).add(name);
    changed?.complete();
    changed = null;
  }

  // The first name whose run waits for nothing that may still end well.
  String? next() {
    for (final n in queue) {
      final a = after[n];
      if (a == null || !names.contains(a) || done.contains(a)) return n;
      if (failed.contains(a)) return n;
    }
    return null;
  }

  Future<void> worker() async {
    while (queue.isNotEmpty) {
      final name = next();
      if (name == null) {
        // Every name left waits for a run of another slot.
        if (running == 0) return;
        await (changed ??= Completer()).future;
        continue;
      }
      queue.remove(name);
      if (after[name] case final a? when failed.contains(a)) {
        out.writeln('$name: not made, as $a was not made');
        ended(name, false);
        continue;
      }
      running++;
      final code = await runTool(
        name,
        [...cmd, ...argsOf(name)],
        environment: environmentOf?.call(name) ?? environment,
        out: out,
        progress: progress,
      );
      running--;
      ended(name, code == 0);
    }
  }

  final n = jobs.clamp(1, names.isEmpty ? 1 : names.length);
  await Future.wait([for (var i = 0; i < n; i++) worker()]);
  return failed;
}

/// Starts [line], a command line of this tool, for the run [name] and
/// passes its lines as [runEach] describes. [started] gets the process once
/// it runs. Returns the run's exit code, or null when it did not start.
Future<int?> runTool(
  String name,
  List<String> line, {
  required StringSink out,
  required void Function(String) progress,
  Map<String, String> environment = const {},
  void Function(Process p)? started,
}) async {
  final Process p;
  try {
    p = await Process.start(
      line.first,
      line.skip(1).toList(),
      environment: environment,
    );
  } on ProcessException catch (e) {
    out.writeln('$name: could not start the tool ($e)');
    return null;
  }
  started?.call(p);
  void forward(String l) {
    if (l.startsWith('progress: ')) {
      final rest = l.substring('progress: '.length);
      final space = rest.indexOf(' ');
      progress(space < 0 ? rest : rest.substring(space + 1));
    } else if (l.startsWith('game: ')) {
      out.writeln('$name: ${l.substring('game: '.length)}');
    } else {
      out.writeln(l);
    }
  }

  Future<void> lines(Stream<List<int>> s) => s
      .transform(utf8.decoder)
      .transform(const LineSplitter())
      .forEach(forward);
  final read = Future.wait([lines(p.stdout), lines(p.stderr)]);
  final code = await p.exitCode;
  await read;
  await p.stdin.close();
  return code;
}
