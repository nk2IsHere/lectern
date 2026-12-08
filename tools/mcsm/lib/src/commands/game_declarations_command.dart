import 'package:args/command_runner.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

/// `declarations [--out=…]` prints the merged declarations of the base game
/// and the game folder's mods: a season, a slice or an option a line. Exits
/// 1 with each problem when they do not read.
class GameDeclarationsCommand extends Command<int> {
  GameDeclarationsCommand(this.out) {
    argParser.addOption(
      'out',
      help: 'The game folder whose mods count (default: converted/game).',
    );
  }
  final StringSink out;
  @override
  final name = 'declarations';
  @override
  final description =
      'List the seasons, slices and options of the base game and the mods.';

  @override
  Future<int> run() async {
    final Declarations d;
    try {
      d = Declarations.read(game: (argResults!['out'] as String?) ?? gameDir());
    } on DeclarationError catch (e) {
      e.problems.forEach(out.writeln);
      return 1;
    }
    for (final s in d.seasons) {
      out.writeln('season ${s.id}: ${s.label}, ${s.exe}, base ${s.base}');
    }
    for (final s in d.slices) {
      out.writeln(
        'slice ${s.name}: ${s.season}, ${s.scopeText}'
        '${s.variants.isEmpty ? '' : ', variants ${s.variants.join(' ')}'}',
      );
    }
    for (final o in d.options) {
      out.writeln(
        'option ${o.variant} ${o.option}: ${o.label}'
        '${o.isDefault ? ', default' : ''}',
      );
    }
    return 0;
  }
}
