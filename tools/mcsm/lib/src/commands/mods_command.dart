import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_setup/mcsm_setup.dart';

import 'mods_build_command.dart';
import 'mods_chore_command.dart';
import 'mods_textures_commands.dart';

/// `mods`: the tools for the authors of mods that players add.
class ModsCommand extends Command<int> {
  ModsCommand(StringSink out) {
    addSubcommand(_Check(out));
    addSubcommand(ModsBuildCommand(out));
    addSubcommand(ModsShippedCommand(out));
    addSubcommand(ModsPrepareCommand(out));
    addSubcommand(ModsTexturesCommand(out));
    addSubcommand(ModsChoreCommand(out));
  }
  @override
  final name = 'mods';
  @override
  final description = 'Tools for the authors of mods.';
}

/// `mods check <folder or zip>`: runs the checks of the Mods page and
/// installs nothing.
class _Check extends Command<int> {
  _Check(this.out) {
    argParser.addOption(
      'game',
      help: 'The game folder to check against (default: converted/game).',
    );
  }
  final StringSink out;
  @override
  final name = 'check';
  @override
  final description =
      'Check a mod as Lectern does before it installs one. Exits with 1 when '
      'Lectern would refuse the mod.';
  @override
  String get invocation => 'mcsm mods check <folder or zip>';

  @override
  Future<int> run() async {
    final rest = argResults!.rest;
    if (rest.length != 1) usageException('Give one folder or zip of a mod.');
    final scratch = Directory.systemTemp.createTempSync('mcsm_mods_check');
    final installer = ModInstaller.standard(
      root: slashed(scratch.path),
      game: argResults!['game'] as String?,
    );
    try {
      // The id is the folder's name, also for the path `.`.
      final source = File(rest.single).absolute.uri.normalizePath();
      final staged = installer.stage(source.toFilePath());
      final m = staged.mod;
      for (final w in staged.warnings) {
        out.writeln('warning: $w');
      }
      out.writeln(
        '${m.id}: ${m.title}${m.version.isEmpty ? '' : ' ${m.version}'} '
        'passes every check',
      );
      return 0;
    } on ModRefused catch (e) {
      out.writeln('refused: ${e.reason}');
      return 1;
    } finally {
      scratch.deleteSync(recursive: true);
    }
  }
}
