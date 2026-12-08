import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

import '../game/game_foreign.dart';
import '../game/game_import.dart';

/// `import <folder>… [--replace]`: overlays from another computer taken
/// into the game folder, from a whole game folder or single overlay
/// folders. Each is rebased over this folder's season from its own files and
/// the files that it read there, found in its game folder or in this one; a
/// season that this folder lacks comes in whole with its overlays. On a Mac
/// with the Metal compiler the overlays taken in get their Metal libraries.
/// An overlay that needs its install to be made again is left out, and
/// `mcsm game update` makes it.
class GameImportCommand extends Command<int> {
  GameImportCommand(this.out) {
    argParser
      ..addFlag(
        'replace',
        help: 'Take an overlay that this game folder has (else it is kept).',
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
    final run = await importOverlays(
      game,
      from,
      replace: argResults!['replace'] as bool,
      commit: McsmRelease.current?.commit,
      out: out,
      progress: (w) => out.writeln('progress: $w'),
    );
    var failed = 0;
    for (final n in metalToAdd(game, names: {...run.taken})) {
      out.writeln('progress: $n compiling Metal libraries');
      if (!await addMetal(game, n, out: out)) failed++;
    }
    out.writeln(
      'import: ${run.taken.length} taken, ${run.kept.length} kept, '
      '${run.left.length} left out',
    );
    return run.left.isEmpty && failed == 0 ? 0 : 1;
  }
}
