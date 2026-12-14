/// Checks the bytes a frame that the sim, the UI and the build isolate
/// allocate over the windows of `alloc_budget.json` against the budgets
/// there. Builds `alloc_run.dart` as a product AOT bundle, runs it on each
/// window with a new space that holds a frame's part and exits with 1 when a
/// window is over a budget, replays to another scene or fails.
/// ```
/// dart run tool/alloc_check.dart [--budget=<file>] [--only=<id>,…]
///     [--exe=<alloc_run>] [--update]
/// ```
/// `--exe` runs a bundle built before. `--update` writes the measured bytes
/// with a margin into the budget file.
library;

import 'dart:convert';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';

String? _opt(List<String> args, String name) {
  for (final a in args) {
    if (a.startsWith('--$name=')) return a.substring(name.length + 3);
  }
  return null;
}

const _isolates = ['sim', 'build', 'ui'];

/// The longest run of one window, its replay to the window included.
const _limit = Duration(minutes: 20);

/// Runs [exe] with [args] in [dir] and a new space of [mb] MB and returns
/// its output, with a null exit code when it ran over [_limit].
Future<({String out, int? code})> _run(
  String exe,
  List<String> args,
  String dir,
  int mb,
) async {
  final p = await Process.start(
    exe,
    args,
    workingDirectory: dir,
    environment: {
      'DART_VM_OPTIONS':
          '--new_gen_semi_max_size=$mb,--new_gen_semi_initial_size=$mb',
    },
  );
  final out = StringBuffer();
  final done = [
    p.stdout.transform(utf8.decoder).forEach(out.write),
    p.stderr.transform(utf8.decoder).forEach(out.write),
  ];
  final code = await p.exitCode.timeout(
    _limit,
    onTimeout: () {
      p.kill();
      return -1;
    },
  );
  await Future.wait(done);
  return (out: out.toString(), code: code == -1 ? null : code);
}

Future<void> main(List<String> args) async {
  final package = File(Platform.script.toFilePath()).parent.parent.path;
  final budgetPath = _opt(args, 'budget') ?? '$package/tool/alloc_budget.json';
  final file = jsonDecode(File(budgetPath).readAsStringSync()) as Map;
  final only = _opt(args, 'only')?.split(',').toSet();
  final update = args.contains('--update');
  final windows = [
    for (final w in (file['windows'] as List).cast<Map<String, Object?>>())
      if (only == null || only.contains(w['id'])) w,
  ];
  final newSpaceMb = file['newSpaceMB'] as int;

  Directory? temp;
  var exe = _opt(args, 'exe');
  if (exe == null) {
    temp = Directory.systemTemp.createTempSync('alloc_check');
    stdout.writeln('alloc_check: building alloc_run');
    final b = await Process.run(Platform.resolvedExecutable, [
      'build',
      'cli',
      '-t',
      'tool/alloc_run.dart',
      '-o',
      temp.path,
    ], workingDirectory: package);
    if (b.exitCode != 0) {
      stdout.writeln('${b.stdout}${b.stderr}');
      stdout.writeln('alloc_check: the build of alloc_run failed');
      exit(1);
    }
    exe = '${temp.path}/bundle/bin/alloc_run';
  }

  var failed = false;
  for (final w in windows) {
    final id = w['id']! as String;
    final run = await _run(
      exe,
      [
        '--route=${mcsmPath(w['route']! as String)}',
        '--slice=${w['slice']}',
        '--from=${w['from']}',
        '--until=${w['until']}',
        '--warm=${w['warm'] ?? 2}',
        if (w['snapshot'] case final String snap)
          '--snapshot=${mcsmPath(snap)}',
      ],
      package,
      newSpaceMb,
    );
    final last = run.out.trim().split('\n').last;
    final Map<String, Object?> r;
    try {
      r = jsonDecode(last) as Map<String, Object?>;
    } on FormatException {
      stdout.writeln(run.out);
      stdout.writeln(
        run.code == null
            ? '$id: alloc_run took over $_limit and was stopped'
            : '$id: alloc_run failed with exit code ${run.code}',
      );
      failed = true;
      continue;
    }
    if (r['scene'] != w['scene']) {
      stdout.writeln(
        '$id: the window starts in ${r['scene']}, not in ${w['scene']}; '
        'record the route again or change the window',
      );
      failed = true;
      continue;
    }
    final budget = (w['budgetKB'] as Map?)?.cast<String, num>() ?? {};
    final line = StringBuffer('$id: ${r['frames']} frames, KB a frame');
    final measured = <String, num>{};
    for (final name in _isolates) {
      final t = r[name]! as Map<String, Object?>;
      final frames = t['frames']! as int;
      final kb =
          ((t['new']! as int) + (t['old']! as int)) /
          1024 /
          (frames == 0 ? 1 : frames);
      measured[name] = kb;
      final limit = budget[name];
      final over = limit != null && kb > limit;
      if (over) failed = true;
      line.write(
        ' · $name ${kb.toStringAsFixed(1)}'
        '${limit == null ? '' : ' of $limit'}'
        '${over ? ' OVER' : ''}'
        ' (max ${((t['max']! as int) / 1024).round()}'
        '${(t['bursts'] ?? 0) == 0 ? '' : ', ${t['bursts']} burst frames over the new space, not in the mean'})',
      );
    }
    stdout.writeln(line);
    if (update) {
      // A margin over the measured bytes, which are exact to a fraction
      // of a KB a frame.
      w['budgetKB'] = {
        for (final MapEntry(:key, :value) in measured.entries)
          key: (value * 1.05 + 2).ceil(),
      };
    }
  }
  temp?.deleteSync(recursive: true);
  if (update) {
    final all = file['windows'] as List;
    for (final w in windows) {
      all[all.indexWhere((e) => (e as Map)['id'] == w['id'])] = w;
    }
    File(budgetPath).writeAsStringSync(
      '${const JsonEncoder.withIndent('  ').convert(file)}\n',
    );
    stdout.writeln('alloc_check: wrote the budgets to $budgetPath');
    return;
  }
  stdout.writeln(failed ? 'ALLOC CHECK FAILED' : 'ALLOC CHECK OK');
  exit(failed ? 1 : 0);
}
