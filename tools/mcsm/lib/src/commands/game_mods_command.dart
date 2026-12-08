import 'package:args/command_runner.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

import '../game/game_mods.dart';

/// `mods [--check]`: points the game folder to each mod of the repository
/// (`mods/<name>/`) with a file `<name>.yml`, and checks each mod: its
/// dependencies, that it holds only our own files, that each module file
/// has its shipped script, and that the code it calls did not change after
/// it. Then reads the declarations of the base and of the game folder's
/// mods. `--check` writes nothing and exits 0 only when nothing is wrong.
class GameModsCommand extends Command<int> {
  GameModsCommand(this.out) {
    argParser
      ..addFlag('check', help: 'Only say what is wrong (exit 1 when any).')
      ..addOption('repo', help: 'The mcsm checkout (default: found from here).')
      ..addOption('out', help: 'The game folder (default: converted/game).');
  }
  final StringSink out;
  @override
  final name = 'mods';
  @override
  final description =
      "Point the game folder to the repository's mods and check them.";

  @override
  Future<int> run() async {
    final repo =
        (argResults!['repo'] as String?) ??
        mcsmRepo() ??
        (throw UsageException('not in the mcsm repository', usage));
    final game = (argResults!['out'] as String?) ?? gameDir();
    final check = argResults!['check'] as bool;
    var bad = 0;
    final mods = repoMods(repo);
    for (final m in mods) {
      final (problems, done) = await checkMod(repo, game, m, check: check);
      for (final d in done) {
        out.writeln('$m: $d');
      }
      for (final p in problems) {
        out.writeln('$m: $p');
      }
      out.writeln('$m: ${problems.isEmpty ? 'current' : 'to look at'}');
      if (problems.isNotEmpty) bad++;
    }
    if (mods.isEmpty) out.writeln('mods: none in $repo/mods');
    // The base declarations and the game folder's mods' over them.
    try {
      Declarations.read(root: repo, game: game);
      out.writeln('declarations: current');
    } on DeclarationError catch (e) {
      for (final p in e.problems) {
        out.writeln('declarations: $p');
      }
      bad++;
    }
    return bad == 0 ? 0 : 1;
  }
}
