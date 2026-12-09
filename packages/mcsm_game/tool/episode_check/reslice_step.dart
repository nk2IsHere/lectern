part of 'check.dart';

extension _Reslice on EpisodeCheck {
  Future<void> _reslice() async {
    // --- slice ---
    slice =
        opt('slice') ??
        convertedSlice(
          gameDeclarations().playableNamed('ep$number'),
          season: season,
        );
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
        // The slicer reads the engine and its shader cache from
        // MCSM_DATA. A worktree without a .env would look in its own data/.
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
      // How it goes into the game folder: its making becomes a step of the
      // episode's `provenance:` (the one-game-folder spec in docs/superpowers).
      if (r.exitCode == 0 && Directory(slice).existsSync()) {
        final head = await Process.run('git', [
          'log',
          '-1',
          '--format=%h',
        ], workingDirectory: repo);
        (report['reslice'] as Map)['take'] =
            'mcsm game take $slice --episode=ep$number '
            '--at=${'${head.stdout}'.trim()} --step="mcsm slice $season '
            '--episode=$set --views (tool/episode_check.dart): '
            '${(report['reslice'] as Map)['summary']}"';
      }
    }
  }
}
