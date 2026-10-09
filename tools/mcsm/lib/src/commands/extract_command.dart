import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:telltale/telltale.dart';

import '../util.dart';
import 'info_command.dart';

class ExtractCommand extends Command<int> {
  ExtractCommand(this.out) {
    argParser
      ..addOption(
        'out',
        help: 'Output directory (default: \$MCSM_DATA/extracted/<season>).',
      )
      ..addOption('glob', help: 'Only names matching this glob.')
      ..addFlag(
        'all-copies',
        help: 'Write every copy under <out>/<archive>/<name>.',
      )
      ..addFlag('decrypt-lua', help: 'Decrypt Telltale Lua.');
  }
  final StringSink out;
  @override
  final name = 'extract';
  @override
  final description = 'Extract files to disk (winners by default).';

  @override
  Future<int> run() async {
    final inst = GameInstall.open(installArg(this));
    final base =
        argResults!['out'] as String? ??
        (defaultOutDir() == null
            ? null
            : '${defaultOutDir()}/extracted/${inst.profile.season}');
    if (base == null) {
      throw UsageException(
        '--out is required when \$MCSM_DATA is not set',
        usage,
      );
    }
    final glob = argResults!['glob'] as String?;
    final re = glob == null ? null : globToRegExp(glob);
    final all = argResults!['all-copies'] as bool;
    final decrypt = argResults!['decrypt-lua'] as bool;
    final v = GameVfs.mount(inst, tolerant: true);
    warnFailed(v);
    var written = 0, renamed = 0;
    final failures = <String>[];
    for (final copies in v.allCopies()) {
      if (re != null && !re.hasMatch(copies.first.name)) continue;
      for (final c in all ? copies : [copies.first]) {
        try {
          final safe = safeFileName(c.name);
          final path = all ? '$base/${c.mount.fileName}/$safe' : '$base/$safe';
          var data = c.open().read(0, c.entry.size);
          if (decrypt && sniff(data).startsWith('lua:')) {
            data = decodeLua(data, inst.cipher, source: c.name).bytes;
          }
          File(path)
            ..parent.createSync(recursive: true)
            ..writeAsBytesSync(data);
          if (safe != c.name) renamed++;
          written++;
        } on TelltaleFormatError catch (e) {
          failures.add('${c.mount.fileName}:${c.name}: ${e.message}');
        }
      }
    }
    v.close();
    out.writeln(
      'extracted $written files to $base'
      '${renamed > 0 ? ' ($renamed names sanitised)' : ''}'
      '${failures.isNotEmpty ? ' (${failures.length} failed)' : ''}',
    );
    for (final f in failures) {
      out.writeln('  failed: $f');
    }
    return failures.isEmpty && v.failedArchives.isEmpty ? 0 : 1;
  }
}
