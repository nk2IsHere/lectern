import 'dart:convert';
import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:telltale/telltale.dart';

import '../catalog.dart';
import '../util.dart';
import 'info_command.dart';

class CatalogCommand extends Command<int> {
  CatalogCommand(this.out) {
    argParser
      ..addOption('out', help: 'Output root (default: \$MCSM_DATA).')
      ..addOption(
        'jobs',
        abbr: 'j',
        defaultsTo: '${Platform.numberOfProcessors}',
      );
  }
  final StringSink out;
  @override
  final name = 'catalog';
  @override
  final description = 'Write files.jsonl + summary.json/.md for an install.';

  @override
  Future<int> run() async {
    final dir = installArg(this);
    final root = argResults!['out'] as String? ?? defaultOutDir();
    if (root == null) {
      throw UsageException(
        '--out is required when \$MCSM_DATA is not set',
        usage,
      );
    }
    final season = GameInstall.open(dir).profile.season;
    final r = await buildCatalog(
      dir,
      jobs: int.parse(argResults!['jobs'] as String),
    );
    final target = Directory('$root/catalog/$season')
      ..createSync(recursive: true);
    final jsonl = StringBuffer();
    for (final rec in r.records) {
      jsonl.writeln(jsonEncode(rec));
    }
    File('${target.path}/files.jsonl').writeAsStringSync(jsonl.toString());
    File(
      '${target.path}/summary.json',
    ).writeAsStringSync(const JsonEncoder.withIndent('  ').convert(r.summary));
    File(
      '${target.path}/summary.md',
    ).writeAsStringSync(summaryMarkdown(r.summary));
    out.writeln('catalog: ${r.records.length} records -> ${target.path}');
    return 0;
  }
}
