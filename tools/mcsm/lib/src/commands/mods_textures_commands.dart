import 'dart:io';
import 'dart:isolate';

import 'package:args/command_runner.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

import '../game/game_declared.dart';
import '../game/install_lookup.dart';
import '../mods/prepare_textures.dart';
import '../mods/restore_files.dart';
import '../mods/write_textures.dart';
import 'stdin_watch.dart';

const _gameHelp = 'The game folder (default: converted/game).';

/// `mods prepare <folder>`: makes the textures of a mod ready for the GPU and
/// restores its files of the shipped game, as the main menu does.
class ModsPrepareCommand extends Command<int> {
  ModsPrepareCommand(this.out) {
    argParser
      ..addOption('game', help: _gameHelp)
      ..addOption(
        'mods',
        help:
            'The folder of the mods that gets what is made (default: the one '
            'that holds the mod).',
      )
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
      'cannot replace a texture is left out with its reason. The files of its '
      'restore.yml come from the shipped game into .restored/ beside the mod.';
  @override
  String get invocation => 'mcsm mods prepare <folder of the mod>';

  @override
  Future<int> run() async {
    final rest = argResults!.rest;
    if (rest.length != 1) usageException('Give the folder of one mod.');
    final dir = slashed(
      Directory(rest.single).absolute.uri.normalizePath().toFilePath(),
    );
    final mods = argResults!['mods'] as String?;
    if (mods != null) PlayerMods.root = mods;
    // A mod that comes with Lectern is in another folder.
    final own = mods == null || slashed(mods) == folderOf(dir);
    final m = PlayerMods.read(dir, shipped: !own);
    if (m.problem case final p?) {
      out.writeln('refused: $p');
      return 1;
    }
    final game = slashed(argResults!['game'] as String? ?? gameDir());
    final lines = ReceivePort();
    final watch = argResults!['stop-with-stdin'] as bool
        ? await Isolate.spawn(readStdin, (lines.sendPort, true))
        : null;
    try {
      if (ModTextures.of(m).isNotEmpty) await _textures(m, game);
      if (ModRestores.of(m, game) case final files when files.isNotEmpty) {
        await _restore(m, game, files);
      }
      return 0;
    } finally {
      watch?.kill(priority: Isolate.immediate);
      lines.close();
    }
  }

  Future<void> _textures(PlayerMod m, String game) async {
    final run = await prepareTextures(
      m,
      game,
      progress: (done, all, rel) => out.writeln('progress: $done/$all $rel'),
    );
    for (final MapEntry(:key, :value) in run.left.entries) {
      out.writeln('left out: $key: $value');
    }
    out.writeln(
      '${m.id}: ${run.made} textures prepared, ${run.left.length} left out',
    );
  }

  Future<void> _restore(
    PlayerMod m,
    String game,
    Map<String, List<Restore>> files,
  ) async {
    final chosen = playerInstalls();
    final slices = GameSlices(gameDeclarations());
    final installs = <String, String?>{};
    for (final name in files.keys) {
      final season = slices.ofOverlay(name)?.season;
      if (season == null || installs.containsKey(season)) continue;
      try {
        installs[season] = (await findSeasonInstalls(
          [season],
          settings: settingsFile(),
          repo: mcsmRepo(),
        ))[season]?.dir;
      } on InstallError catch (e) {
        installs[season] = null;
        out.writeln('$e');
      }
    }
    final run = restoreFiles(
      m,
      game,
      stamp: ModRestores.stampOf(files, chosen),
      installOf: (season) => installs[season],
    );
    for (final MapEntry(:key, :value) in run.left.entries) {
      out.writeln('not restored: $key: $value');
    }
    out.writeln('${m.id}: ${run.made} files of the shipped game restored');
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
