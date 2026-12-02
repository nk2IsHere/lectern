import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

import '../game/game_pack.dart';

/// `pack <overlay>… [--check] [--level=<n>]`: each overlay of the game
/// folder packed into `<overlay>/<overlay>.zip` and `<overlay>/cooked.zip`
/// in the order of first need, its loose files folded in.
class GamePackCommand extends Command<int> {
  GamePackCommand(this.out) {
    argParser
      ..addFlag('check', help: 'Read every entry back and compare it.')
      ..addOption('level', defaultsTo: '9', help: 'The zstd level.')
      ..addOption('out', help: 'The game folder (default: converted/game).');
  }
  final StringSink out;
  @override
  final name = 'pack';
  @override
  final description =
      'Pack overlays into their archives, folding loose files in.';

  @override
  Future<int> run() async {
    final game = (argResults!['out'] as String?) ?? gameDir();
    final names = argResults!.rest;
    if (names.isEmpty) throw UsageException('pack <overlay>…', usage);
    final level =
        int.tryParse(argResults!['level'] as String) ??
        (throw UsageException('--level takes a number', usage));
    for (final name in names) {
      final dir = '$game/$name';
      if (!File('$dir/${SliceOverlays.metadataFile}').existsSync()) {
        out.writeln('$dir: no overlay there (no metadata.yml)');
        return 1;
      }
      final sw = Stopwatch()..start();
      final n = packOverlay(
        dir,
        order: needOrder(game, name),
        level: level,
        check: argResults!['check'] as bool,
      );
      final mb =
          [PackedLayer.archivePath(dir), PackedLayer.cookedPath(dir)]
              .map(File.new)
              .where((f) => f.existsSync())
              .fold(0, (n, f) => n + f.lengthSync()) /
          1e6;
      out.writeln(
        '$name: $n entries, ${mb.toStringAsFixed(1)} MB in '
        '${(sw.elapsedMilliseconds / 1000).toStringAsFixed(1)} s',
      );
    }
    return 0;
  }
}

/// `unpack <overlay> [<path>…]`: the archive's entries written as loose
/// files, all of them or those at the paths given.
class GameUnpackCommand extends Command<int> {
  GameUnpackCommand(this.out) {
    argParser.addOption(
      'out',
      help: 'The game folder (default: converted/game).',
    );
  }
  final StringSink out;
  @override
  final name = 'unpack';
  @override
  final description =
      'Write archive entries as loose files; all of them make a folder '
      'overlay again.';

  @override
  Future<int> run() async {
    final game = (argResults!['out'] as String?) ?? gameDir();
    final [name, ...paths] = switch (argResults!.rest) {
      [] => throw UsageException('unpack <overlay> [<path>…]', usage),
      final r => r,
    };
    final n = unpackOverlay('$game/$name', paths: paths);
    out.writeln('$name: $n files written');
    return 0;
  }
}

/// `mark <episode>… --at=<commit> --step=<text>`: a step added to each
/// overlay's `provenance:`, with no file of it changed.
class GameMarkCommand extends Command<int> {
  GameMarkCommand(this.out) {
    argParser
      ..addOption('step', mandatory: true, help: 'What was done to it.')
      ..addOption('at', help: 'The commit of the code that did it.')
      ..addOption('out', help: 'The game folder (default: converted/game).');
  }
  final StringSink out;
  @override
  final name = 'mark';
  @override
  final description = "Add a step to overlays' provenance.";

  @override
  Future<int> run() async {
    final game = (argResults!['out'] as String?) ?? gameDir();
    final names = argResults!.rest;
    if (names.isEmpty) throw UsageException('mark <episode>…', usage);
    final step = (
      at: argResults!['at'] as String?,
      step:
          '${DateTime.now().toUtc().toIso8601String().substring(0, 10)}: '
          '${argResults!['step']}',
    );
    for (final name in names) {
      markOverlay('$game/$name', step);
      out.writeln('$name: marked');
    }
    return 0;
  }
}
