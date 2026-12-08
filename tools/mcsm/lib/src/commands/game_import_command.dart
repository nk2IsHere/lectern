import 'dart:io';
import 'dart:isolate';

import 'package:args/command_runner.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

import '../game/game_foreign.dart';
import '../game/game_import.dart';
import 'stdin_watch.dart';

/// `import <folder>… [--replace]` takes overlays from another computer
/// into the game folder, from a whole game folder or single overlay
/// folders. Each is rebased over this folder's season from its own files and
/// the files that it read there, found in its game folder or in this one. A
/// season that this folder lacks comes in whole with its overlays. On a Mac
/// with the Metal compiler each overlay taken in gets its Metal libraries
/// before the next one starts.
/// An overlay that needs its install to be made again is left out, and
/// `mcsm game update` makes it.
class GameImportCommand extends Command<int> {
  GameImportCommand(this.out) {
    argParser
      ..addFlag(
        'replace',
        help: 'Take an overlay that this game folder has (else it is kept).',
      )
      ..addFlag(
        'stop-with-stdin',
        help:
            'End at once when the standard input closes, as it does when '
            'the program that started the tool ends.',
      )
      ..addOption('out', help: 'The game folder (default: converted/game).');
  }
  final StringSink out;
  @override
  final name = 'import';
  @override
  final description =
      'Take in overlays of another computer: a game folder or single '
      'overlays.';

  @override
  String get invocation => 'mcsm game import <folder>… [--replace]';

  @override
  Future<int> run() async {
    final from = argResults!.rest;
    if (from.isEmpty) throw UsageException('no folder to import', usage);
    for (final f in from) {
      if (!Directory(f).existsSync()) {
        out.writeln('import: $f is not a folder');
        return 1;
      }
    }
    final game = (argResults!['out'] as String?) ?? gameDir();
    // A player that quits or crashes closes the standard input and the
    // tool ends then. Each overlay goes in place by a rename. A stop leaves
    // every overlay readable.
    final lines = ReceivePort();
    final watch = argResults!['stop-with-stdin'] as bool
        ? await Isolate.spawn(readStdin, (lines.sendPort, true))
        : null;
    var failed = 0;
    final ImportRun run;
    try {
      run = await importOverlays(
        game,
        from,
        replace: argResults!['replace'] as bool,
        commit: McsmRelease.current?.commit,
        out: out,
        progress: (w) => out.writeln('progress: $w'),
        taken: (n) async {
          for (final m in metalToAdd(game, names: {n})) {
            out.writeln('progress: $m compiling Metal libraries');
            if (!await addMetal(game, m, out: out)) failed++;
          }
        },
      );
    } finally {
      watch?.kill(priority: Isolate.immediate);
      lines.close();
    }
    out.writeln(
      'import: ${run.taken.length} taken, ${run.kept.length} kept, '
      '${run.left.length} left out',
    );
    return run.left.isEmpty && failed == 0 ? 0 : 1;
  }
}
