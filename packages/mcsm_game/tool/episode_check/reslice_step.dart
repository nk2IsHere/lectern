part of 'check.dart';

extension _Reslice on EpisodeCheck {
  Future<void> _reslice() async {
    // --- slice ---
    slice = opt('slice') ?? convertedSlice('ep$number', season: season);
    if (opt('reslice') case final String root) {
      say('slicing $set into $root …');
      final sw = Stopwatch()..start();
      final r = await Process.run(
        'dart',
        [
          'run',
          'tools/mcsm/bin/mcsm.dart',
          'slice',
          install,
          '--episode=$set',
          '--out=$root',
          '--views',
        ],
        workingDirectory: repo,
        // The slicer finds unluac.jar under MCSM_DATA: a worktree without a
        // .env would look in its own data/ and write no script views.
        environment: {'MCSM_DATA': mcsmData()},
      );
      File('${out.path}/slice.log').writeAsStringSync('${r.stdout}${r.stderr}');
      report['reslice'] = {
        'exitCode': r.exitCode,
        'seconds': sw.elapsed.inSeconds,
        'summary': '${r.stdout}'.trim().split('\n').lastOrNull,
      };
      if (r.exitCode != 0) {
        broken.add('slicing exited ${r.exitCode} (slice.log)');
      }
      slice = '$root/slices/ep$number';
      // How to make it again (every live slice carries one).
      if (r.exitCode == 0 && Directory(slice).existsSync()) {
        final head = await Process.run('git', [
          'log',
          '-1',
          '--format=%h',
        ], workingDirectory: repo);
        File('$slice/RESLICE_COMMAND.txt').writeAsStringSync(
          'dart run tools/mcsm/bin/mcsm.dart slice $season --episode=$set '
          '--out=\$MCSM_DATA/converted/$season --views\n'
          '# ${DateTime.now().toIso8601String().substring(0, 10)} '
          '(${'${head.stdout}'.trim()}, by tool/episode_check.dart): '
          '${(report['reslice'] as Map)['summary']}\n',
        );
      }
    }
  }
}
