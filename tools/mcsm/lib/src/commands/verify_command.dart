import 'dart:io';
import 'dart:isolate';

import 'package:args/command_runner.dart';

import '../util.dart';
import '../verify.dart';
import 'info_command.dart';

class VerifyCommand extends Command<int> {
  VerifyCommand(this.out) {
    argParser.addOption(
      'jobs',
      abbr: 'j',
      help: 'Parallel isolates.',
      defaultsTo: '${Platform.numberOfProcessors}',
    );
  }
  final StringSink out;
  @override
  final name = 'verify';
  @override
  final description =
      'Self-check every archive and Lua file of an install; exit 1 on any problem.';

  @override
  Future<int> run() async {
    final dir = installArg(this);
    final inst = openInstall(this);
    final season = inst.profile;
    final jobs = int.parse(argResults!['jobs'] as String);
    final archives = inst.archivePaths();
    var done = 0;
    final reports = await runPool(archives, jobs, (String p) async {
      final r = await Isolate.run(
        () => verifyArchiveAt(dir, p, season: season),
      );
      stderr.write('\r${++done}/${archives.length} ${r.archive}'.padRight(80));
      return r;
    });
    stderr.writeln();
    final loose = await Isolate.run(() => verifyLooseLua(dir, season: season));
    var failed = 0;
    for (final r in reports) {
      out.writeln(
        '${r.ok ? 'PASS' : 'FAIL'}  ${r.archive}  ${r.kind}  '
        'chunks=${r.chunks}  entries=${r.entries}',
      );
      for (final p in r.problems.take(20)) {
        out.writeln('      $p');
      }
      if (r.problems.length > 20) {
        out.writeln('      … ${r.problems.length - 20} more');
      }
      if (!r.ok) failed++;
    }
    out.writeln(
      '${loose.isEmpty ? 'PASS' : 'FAIL'}  loose lua '
      '(${inst.luaPaths().length} files)',
    );
    for (final p in loose) {
      out.writeln('      $p');
    }
    final entries = reports.fold<int>(0, (n, r) => n + r.entries);
    out.writeln(
      '${inst.profile.season}: ${archives.length} archives, '
      '$entries entries, ${failed + (loose.isEmpty ? 0 : 1)} failures',
    );
    return failed == 0 && loose.isEmpty ? 0 : 1;
  }
}
