import 'dart:io';
import 'dart:isolate';

import 'package:args/command_runner.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

import '../mods/prepare_textures.dart';
import '../mods/write_textures.dart';
import 'stdin_watch.dart';

const _gameHelp = 'The game folder (default: converted/game).';

/// `mods prepare <folder>`: makes the textures of a mod ready for the GPU,
/// as the Mods page does after it added the mod.
class ModsPrepareCommand extends Command<int> {
  ModsPrepareCommand(this.out) {
    argParser
      ..addOption('game', help: _gameHelp)
      ..addFlag(
        'stop-with-stdin',
        help:
            'End at once when the standard input closes. The textures '
            'prepared before stay in use.',
        negatable: false,
      );
  }
  final StringSink out;
  @override
  final name = 'prepare';
  @override
  final description =
      'Make the textures of a mod ready for the GPU, in .prepared/ beside the '
      'mod. Prints "progress: <done>/<all> <file>" for each. A file that '
      'cannot replace a texture is left out with its reason.';
  @override
  String get invocation => 'mcsm mods prepare <folder of the mod>';

  @override
  Future<int> run() async {
    final rest = argResults!.rest;
    if (rest.length != 1) usageException('Give the folder of one mod.');
    final m = PlayerMods.read(
      slashed(Directory(rest.single).absolute.uri.normalizePath().toFilePath()),
    );
    if (m.problem case final p?) {
      out.writeln('refused: $p');
      return 1;
    }
    final lines = ReceivePort();
    final watch = argResults!['stop-with-stdin'] as bool
        ? await Isolate.spawn(readStdin, (lines.sendPort, true))
        : null;
    try {
      final run = await prepareTextures(
        m,
        slashed(argResults!['game'] as String? ?? gameDir()),
        progress: (done, all, rel) => out.writeln('progress: $done/$all $rel'),
      );
      for (final MapEntry(:key, :value) in run.left.entries) {
        out.writeln('left out: $key: $value');
      }
      out.writeln(
        '${m.id}: ${run.made} textures prepared, ${run.left.length} left out',
      );
      return 0;
    } finally {
      watch?.kill(priority: Isolate.immediate);
      lines.close();
    }
  }
}

/// `mods textures <episode> <folder>`: writes an episode's textures as PNG
/// files.
class ModsTexturesCommand extends Command<int> {
  ModsTexturesCommand(this.out) {
    argParser.addOption('game', help: _gameHelp);
  }
  final StringSink out;
  @override
  final name = 'textures';
  @override
  final description =
      "Write the game's textures of an episode as PNG files for the author "
      'of a texture pack. They belong to the game. Do not share them.';
  @override
  String get invocation => 'mcsm mods textures <episode> <folder>';

  @override
  Future<int> run() async {
    final rest = argResults!.rest;
    if (rest.length != 2) usageException('Give an episode and a folder.');
    final game = slashed(argResults!['game'] as String? ?? gameDir());
    final slice = '$game/${rest.first}';
    if (!File('$slice/${SliceOverlays.metadataFile}').existsSync()) {
      out.writeln('The converted game has no ${rest.first}.');
      return 1;
    }
    final (:written, :left) = await writeTextures(
      slice,
      rest.last,
      progress: (done, all) {
        if (done % 100 == 0 || done == all) {
          out.writeln('progress: $done/$all');
        }
      },
    );
    out.writeln(
      '$written textures written to ${rest.last}, ${left.length} left out '
      'that are no flat pictures',
    );
    return 0;
  }
}
