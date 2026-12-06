// Several overlays of the game folder made or migrated at once. The slicer
// and the cook run on one isolate, so each overlay gets a process of this
// tool of its own, and a machine's processors work side by side.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// The overlays made or migrated at once by default: half the processors,
/// at most four, as a slicer process holds a few GB at its peak.
int defaultJobs() => (Platform.numberOfProcessors ~/ 2).clamp(1, 4);

/// The command line that starts this tool again: a compiled executable
/// alone, or the Dart VM with its own arguments and this script.
List<String> selfCommand() {
  final exe = Platform.resolvedExecutable;
  final script = Platform.script.toFilePath();
  if (script == exe) return [exe];
  return [exe, ...Platform.executableArguments, script];
}

/// Runs this tool with [argsOf] of each of [names] in a process of its own,
/// at most [jobs] at once, and returns the names whose process failed. A
/// child's `progress:` lines go to [progress] without its own count, its
/// `game:` lines to [out] under its name and its other lines to [out] as
/// they are. Each child gets `--stop-with-stdin` from the caller's
/// arguments and ends when this process ends, as its standard input closes
/// then. [command] replaces the tool's own command line in tests.
Future<Set<String>> runEach(
  List<String> names,
  List<String> Function(String name) argsOf, {
  required int jobs,
  required StringSink out,
  required void Function(String) progress,
  List<String>? command,
}) async {
  final cmd = command ?? selfCommand();
  final failed = <String>{};
  final queue = [...names];
  void forward(String name, String line) {
    if (line.startsWith('progress: ')) {
      final rest = line.substring('progress: '.length);
      final space = rest.indexOf(' ');
      progress(space < 0 ? rest : rest.substring(space + 1));
    } else if (line.startsWith('game: ')) {
      out.writeln('$name: ${line.substring('game: '.length)}');
    } else {
      out.writeln(line);
    }
  }

  Future<void> worker() async {
    while (queue.isNotEmpty) {
      final name = queue.removeAt(0);
      final Process p;
      try {
        p = await Process.start(cmd.first, [...cmd.skip(1), ...argsOf(name)]);
      } on ProcessException catch (e) {
        out.writeln('$name: could not start the tool ($e)');
        failed.add(name);
        continue;
      }
      Future<void> lines(Stream<List<int>> s) => s
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .forEach((l) => forward(name, l));
      final read = Future.wait([lines(p.stdout), lines(p.stderr)]);
      final code = await p.exitCode;
      await read;
      await p.stdin.close();
      if (code != 0) failed.add(name);
    }
  }

  final n = jobs.clamp(1, names.isEmpty ? 1 : names.length);
  await Future.wait([for (var i = 0; i < n; i++) worker()]);
  return failed;
}
