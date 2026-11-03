part of 'check.dart';

extension _Probes on EpisodeCheck {
  Future<void> _probes() async {
    // --- menu and new games: episode_probe runs ---
    final empty = File('${out.path}/empty_route.json')..writeAsStringSync('[]');
    final runs = <Probe>[];
    if (steps.contains('menu')) {
      final s = GameSession(slice, log: (_) {}, timeSeed: fixedTimeSeed);
      final entries = s.debugMenuEntries();
      report['debugMenu'] = [
        for (final e in entries)
          {
            'column': e.column,
            'row': e.row,
            'text': e.text,
            'script': e.script,
            'command': e.command,
          },
      ];
      for (final (i, e) in entries.indexed) {
        if (e.script == null) continue;
        final id =
            '${i.toString().padLeft(2, '0')}_${e.text.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '')}';
        runs.add(
          Probe('menu', id, '${e.text} (${e.script})', [
            slice,
            empty.path,
            '${out.path}/menu/$id',
            opt('entry-limit') ?? '400',
            '--scene=${e.script}',
            '--command=${e.command ?? ''}',
            // Into the scene's free walks, untimed choices and fights too.
            '--freewalk',
            '--combat',
          ]),
        );
      }
    }
    if (steps.contains('newgame')) {
      // tool/episode_check_hints.json: what the free-walk driver can't find
      // by itself (a puzzle's order).
      final hints = File(
        '$repo/packages/mcsm_game/tool/episode_check_hints.json',
      );
      final hint = hints.existsSync()
          ? ((jsonDecode(hints.readAsStringSync()) as Map)['$number'] as Map? ??
                const {})
          : const {};
      report['hints'] = hint;
      for (final c in ['A', 'B']) {
        runs.add(
          Probe('newgame', c, 'new game, choices $c', [
            slice,
            empty.path,
            '${out.path}/newgame/$c',
            opt('newgame-limit') ?? '2400',
            '--choices=$c',
            '--lines',
            '--freewalk',
            '--combat',
            if (opt('prefer-$c') ?? hint['prefer$c'] ?? hint['prefer']
                case final String p)
              '--prefer=$p',
          ]),
        );
      }
    }
    if (runs.isNotEmpty) {
      say('${runs.length} probes, $jobs at a time');
      final queue = [...runs];
      Future<void> worker() async {
        while (queue.isNotEmpty) {
          final r = queue.removeAt(0);
          say('probe ${r.kind} ${r.id}: ${r.label}');
          final sw = Stopwatch()..start();
          final p = await Process.run('dart', [
            'run',
            'tool/episode_probe.dart',
            ...r.args,
          ], workingDirectory: '$repo/packages/mcsm_game');
          r.exitCode = p.exitCode;
          r.wall = sw.elapsed.inSeconds;
          r.stdout = '${p.stdout}${p.stderr}';
          Directory(r.args[2]).createSync(recursive: true);
          File('${r.args[2]}.out').writeAsStringSync(r.stdout);
        }
      }

      await Future.wait([for (var i = 0; i < jobs; i++) worker()]);
      for (final kind in ['menu', 'newgame']) {
        final list = [
          for (final r in runs)
            if (r.kind == kind) r.summary(),
        ];
        if (list.isEmpty) continue;
        report[kind == 'menu' ? 'menuRuns' : 'newGames'] = list;
        for (final r in list) {
          final what = '${kind == 'menu' ? 'entry' : ''} ${r['label']}'.trim();
          if (r['crashed'] == true) broken.add('$what: crashed (${r['tail']})');
          for (final u in r['unbound'] as List) {
            broken.add('$what: unbound $u');
          }
          for (final e in r['scriptErrors'] as List) {
            broken.add('$what: $e');
          }
          // A dialog a script runs that the slice lacks (a slicer gap).
          for (final e in r['missing'] as List) {
            if ('$e'.startsWith('DlgRun: dialog')) broken.add('$what: $e');
          }
          if (kind == 'menu' && (r['opened'] as List).isEmpty) {
            broken.add('$what: opened no scene');
          }
          for (final m in {...(r['missing'] as List)}) {
            if ('$m'.startsWith('DlgRun: dialog')) continue;
            check.add('$what: $m');
          }
          if (kind == 'newgame') {
            final opened = (r['opened'] as List);
            check.add(
              '$what: reached ${opened.isEmpty ? 'no scene' : '$opened'.split(' OPEN ').last.split(' ').first}'
              '${r['loop'] == null ? '' : '; the free walk loops over ${r['loop']}'}',
            );
          }
        }
      }
    }
  }
}
