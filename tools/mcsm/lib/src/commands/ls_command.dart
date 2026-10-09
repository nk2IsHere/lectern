import 'package:args/command_runner.dart';
import 'package:telltale/telltale.dart';

import '../util.dart';
import 'info_command.dart';

class LsCommand extends Command<int> {
  LsCommand(this.out) {
    argParser
      ..addOption('glob', help: 'Filter names (case-insensitive, * and ?).')
      ..addFlag('long', abbr: 'l', help: 'Show size, archive and set.')
      ..addFlag('all-copies', help: 'List every copy, not just the winner.');
  }
  final StringSink out;
  @override
  final name = 'ls';
  @override
  final description = 'List files (winning copies by default).';

  @override
  Future<int> run() async {
    final v = GameVfs.mount(GameInstall.open(installArg(this)), tolerant: true);
    warnFailed(v);
    final glob = argResults!['glob'] as String?;
    final re = glob == null ? null : globToRegExp(glob);
    final all = argResults!['all-copies'] as bool;
    final long = argResults!['long'] as bool;
    final rows =
        <FileCopy>[
          for (final copies in v.allCopies())
            if (re == null || re.hasMatch(copies.first.name))
              ...(all ? copies : [copies.first]),
        ]..sort((a, b) {
          final n = a.name.toLowerCase().compareTo(b.name.toLowerCase());
          return n != 0 ? n : a.mount.rank.compareTo(b.mount.rank);
        });
    for (final c in rows) {
      out.writeln(
        long
            ? '${c.name}\t${c.entry.size}\t${c.mount.fileName}\t${c.mount.set?.name ?? '-'}'
            : c.name,
      );
    }
    v.close();
    return 0;
  }
}
