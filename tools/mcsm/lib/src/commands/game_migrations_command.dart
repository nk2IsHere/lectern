import 'dart:convert';

import 'package:args/command_runner.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

import '../game/game_migrations.dart';

/// `migrations [--json]` prints the registry of the game folder's format, a
/// migration a line, or as the JSON that a release's `release.json` carries.
class GameMigrationsCommand extends Command<int> {
  GameMigrationsCommand(this.out) {
    argParser.addFlag('json', help: 'Print the registry as JSON.');
  }
  final StringSink out;
  @override
  final name = 'migrations';
  @override
  final description = "List the migrations of the game folder's format.";

  @override
  Future<int> run() async {
    if (argResults!['json'] as bool) {
      out.writeln(
        const JsonEncoder.withIndent('  ').convert({
          'gameFormat': gameFormat,
          'remakeBelow': remakeBelow,
          'migrations': [for (final m in migrations) m.toJson()],
        }),
      );
      return 0;
    }
    out.writeln('game format $gameFormat, remade below $remakeBelow');
    for (final m in migrations) {
      final names = [...m.parts, ...m.rewriters, ...m.cook];
      out.writeln(
        '${m.from} to ${m.to}: ${m.kind.name}'
        '${names.isEmpty ? '' : ' (${names.join(', ')})'}, '
        '${(m.seasonIds.toList()..sort()).join(' ')}: ${m.why}',
      );
    }
    return 0;
  }
}
