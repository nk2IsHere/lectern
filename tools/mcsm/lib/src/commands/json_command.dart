import 'dart:io';
import 'dart:isolate';

import 'package:args/command_runner.dart';
import 'package:telltale/telltale.dart';

import '../convert/meta_json_job.dart';
import '../util.dart';
import 'info_command.dart';

class JsonCommand extends Command<int> {
  JsonCommand(this.out) {
    argParser
      ..addOption(
        'glob',
        help: 'Which winning files (e.g. "*.chore").',
        defaultsTo: '*',
      )
      ..addOption('out', help: 'Write <out>/json/<ext>/<name>.json.')
      ..addFlag(
        'check',
        help: 'Verify byte-exact re-serialization; write nothing unless --out.',
      )
      ..addOption(
        'jobs',
        abbr: 'j',
        defaultsTo: '${Platform.numberOfProcessors}',
      );
  }
  final StringSink out;
  @override
  final name = 'json';
  @override
  final description =
      'Export MetaStream files as typed JSON and/or verify lossless round-trip.';

  @override
  Future<int> run() async {
    final dir = installArg(this);
    final inst = openInstall(this);
    final season = inst.profile;
    final re = globToRegExp(argResults!['glob'] as String);
    final outDir = argResults!['out'] as String?;
    final check = argResults!['check'] as bool;
    final jobs = int.parse(argResults!['jobs'] as String);
    final vfs = GameVfs.mount(inst, tolerant: true);
    warnFailed(vfs);
    final byArchive = <String, List<String>>{};
    final allNames = <String>[];
    for (final copies in vfs.allCopies()) {
      final c = copies.first;
      allNames.add(c.name);
      if (re.hasMatch(c.name)) {
        byArchive.putIfAbsent(c.mount.path, () => []).add(c.name);
      }
    }
    vfs.close();
    final symbolNames = [
      ...allNames,
      ...SymbolTable.fromExecutable(inst.readExecutable()).names,
    ];
    final archives = byArchive.keys.toList()..sort();
    final results = await runPool(archives, jobs, (String p) {
      final names = byArchive[p]!;
      return Isolate.run(
        () => runJsonJob(
          installDir: dir,
          season: season,
          archivePath: p,
          names: names,
          symbolNames: symbolNames,
          outDir: outDir,
          check: check,
        ),
      );
    });
    final files = results.fold<int>(0, (n, r) => n + r.files);
    final failures = [for (final r in results) ...r.failures]..sort();
    out.writeln('$files files, ${failures.length} failed');
    for (final f in failures.take(200)) {
      out.writeln('  $f');
    }
    return failures.isEmpty ? 0 : 1;
  }
}
