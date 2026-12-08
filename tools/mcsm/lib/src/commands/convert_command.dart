import 'dart:io';
import 'dart:isolate';

import 'package:args/command_runner.dart';
import 'package:telltale/telltale.dart';

import '../convert/convert_job.dart';
import '../util.dart';
import 'info_command.dart';

class ConvertCommand extends Command<int> {
  ConvertCommand(this.out) {
    argParser
      ..addOption(
        'glob',
        help: 'Which winning files (e.g. "*.d3dtx").',
        defaultsTo: '*',
      )
      ..addOption(
        'skeleton',
        help:
            'Skeleton (.skl) to bind .anm files to; without it .anm files are skipped.',
      )
      ..addOption(
        'out',
        help: 'Output root (default: \$MCSM_DATA/converted/<season>).',
      )
      ..addOption(
        'jobs',
        abbr: 'j',
        defaultsTo: '${Platform.numberOfProcessors}',
      );
  }
  final StringSink out;
  @override
  final name = 'convert';
  @override
  final description =
      'Convert textures (KTX2), meshes (glTF), skeletons (JSON) and, with --skeleton, animations (glTF clips) to engine formats.';

  @override
  Future<int> run() async {
    final dir = installArg(this);
    final inst = openInstall(this);
    final season = inst.profile;
    final root =
        argResults!['out'] as String? ??
        (defaultOutDir() == null
            ? null
            : '${defaultOutDir()}/converted/${inst.profile.season}');
    if (root == null) {
      throw UsageException(
        '--out is required when \$MCSM_DATA is not set',
        usage,
      );
    }
    final re = globToRegExp(argResults!['glob'] as String);
    final jobs = int.parse(argResults!['jobs'] as String);
    final vfs = GameVfs.mount(inst, tolerant: true);
    warnFailed(vfs);
    final byArchive = <String, List<String>>{};
    final textureArchives = <String, String>{};
    final allNames = <String>[];
    for (final copies in vfs.allCopies()) {
      final c = copies.first;
      allNames.add(c.name);
      if (c.name.toLowerCase().endsWith('.d3dtx')) {
        textureArchives[c.name.toLowerCase()] = c.mount.path;
      }
      if (re.hasMatch(c.name)) {
        byArchive.putIfAbsent(c.mount.path, () => []).add(c.name);
      }
    }
    final skeletonName = argResults!['skeleton'] as String?;
    final skeletonArchive = skeletonName == null
        ? null
        : (vfs.resolve(skeletonName)?.mount.path ??
              (throw UsageException(
                'skeleton $skeletonName is not in the game data',
                usage,
              )));
    vfs.close();
    final archives = byArchive.keys.toList()..sort();
    final results = await runPool(archives, jobs, (String p) {
      final names = byArchive[p]!;
      return Isolate.run(
        () => runConvertJob(
          installDir: dir,
          season: season,
          archivePath: p,
          names: names,
          textureArchives: textureArchives,
          symbolNames: allNames,
          outDir: root,
          skeletonName: skeletonName,
          skeletonArchive: skeletonArchive,
        ),
      );
    });
    final converted = results.fold<int>(0, (n, r) => n + r.converted);
    final skipped = results.fold<int>(0, (n, r) => n + r.skipped);
    final failures = [for (final r in results) ...r.failures]..sort();
    out.writeln(
      '$converted converted, ${failures.length} failed, $skipped skipped -> $root',
    );
    for (final f in failures.take(200)) {
      out.writeln('  $f');
    }
    return failures.isEmpty ? 0 : 1;
  }
}
