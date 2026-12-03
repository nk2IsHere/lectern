import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:mcsm_update/mcsm_update.dart';

/// `self-update --from=<bundle> --into=<installed> --keep=<folder>`, with
/// `--wait=<pid>`, `--relaunch=<path>` and `--log=<file>` if needed, swaps
/// the installed player for another bundle. The player starts it from a copy of the tools
/// outside both bundles and quits.
class SelfUpdateCommand extends Command<int> {
  SelfUpdateCommand(this.out) {
    argParser
      ..addOption(
        'from',
        help: 'The bundle to put in place: a new release or a kept version.',
      )
      ..addOption('into', help: 'The installed bundle to replace.')
      ..addOption(
        'keep',
        help:
            'The folder that keeps the installed bundle, such as '
            '<data>/versions/0.1.0.',
      )
      ..addOption('wait', help: 'The process id of the player to wait for.')
      ..addOption(
        'relaunch',
        help: 'The app, AppImage or executable to start at the end.',
      )
      ..addOption('log', help: 'A file that receives the lines as well.');
  }
  final StringSink out;
  @override
  final name = 'self-update';
  @override
  final description = 'Replace the installed player with another bundle.';

  @override
  Future<int> run() async {
    String need(String o) =>
        argResults![o] as String? ??
        (throw UsageException('missing --$o', usage));
    final wait = argResults!['wait'] as String?;
    final pid = wait == null ? null : int.tryParse(wait);
    if (wait != null && pid == null) {
      throw UsageException('--wait takes a process id, not $wait', usage);
    }
    final logPath = argResults!['log'] as String?;
    final logFile = logPath == null
        ? null
        : (File(logPath)..parent.createSync(recursive: true));
    return swapBundle(
      from: need('from'),
      into: need('into'),
      keep: need('keep'),
      waitPid: pid,
      relaunch: argResults!['relaunch'] as String?,
      log: (line) {
        out.writeln(line);
        logFile?.writeAsStringSync(
          '${DateTime.now().toIso8601String()} $line\n',
          mode: FileMode.append,
        );
      },
    );
  }
}
