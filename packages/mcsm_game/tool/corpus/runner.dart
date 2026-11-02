import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

import 'diff.dart';
import 'io.dart';

class CorpusRun {
  CorpusRun(this.json)
    : id = json['id']! as String,
      episode = (json['episode'] as num?)?.toInt(),
      newgame = json['newgame'] as String?,
      route = json['route'] as String?;
  final Map<String, Object?> json;
  final String id;
  final int? episode;
  final String? newgame, route;
}

class Corpus {
  Corpus(this.args)
    : dir = opt(args, 'corpus') ?? mcsmPath('corpus'),
      slices = opt(args, 'slices') ?? convertedSlicesDir(),
      jobs = int.parse(
        opt(args, 'jobs') ?? '${math.max(1, Platform.numberOfProcessors ~/ 2)}',
      );
  final List<String> args;
  final String dir, slices;
  final int jobs;
  String? exe;

  /// The run list (--list, default tool/corpus.json).
  late final Map<String, Object?> listJson =
      (jsonDecode(
                File(
                  opt(args, 'list') ?? '$toolDir/corpus.json',
                ).readAsStringSync(),
              )
              as Map)
          .cast<String, Object?>();

  List<CorpusRun> get runs {
    final all = [
      for (final r in listJson['runs']! as List)
        CorpusRun((r as Map).cast<String, Object?>()),
    ];
    // --gate: the land gate's set, without the runs marked nightly (the
    // B choice sets that mostly replay A, the long play-test routes).
    if (args.contains('--gate')) {
      all.removeWhere((r) => r.json['nightly'] == true);
    }
    final only = opt(args, 'only')?.split(',');
    if (only == null) return all;
    return [
      for (final r in all)
        if (only.any((o) => glob(o, r.id))) r,
    ];
  }

  String _git(List<String> a) {
    final r = Process.runSync('git', a, workingDirectory: toolDir);
    return '${r.stdout}'.trim();
  }

  /// This tree's commit (CORPUS_COMMIT where the tree is no git checkout:
  /// corpus_ws.sh ships `git archive` trees).
  String get commit {
    final c = _git(['rev-parse', '--short=8', 'HEAD']);
    if (c.isNotEmpty && !c.contains(' ')) return c;
    return Platform.environment['CORPUS_COMMIT'] ?? 'unknown';
  }

  String sliceOf(CorpusRun r) {
    if (r.episode case final e?) return '$slices/ep$e';
    final h = jsonDecode(readRoute(routeOf(r)).split('\n').first) as Map;
    return '$slices/${'${h['slice']}'.split('/').last}';
  }

  String routeOf(CorpusRun r) => '$dir/runs/${r.id}/route.jsonl.gz';

  /// The slice's identity (its manifest's size and modification time).
  String sliceId(String slice) {
    final m = File('$slice/manifest.json');
    if (!m.existsSync()) return 'missing';
    return '${m.lengthSync()}@${m.lastModifiedSync().toUtc().toIso8601String()}';
  }

  Future<List<String>> worker() async {
    if (exe != null) return [exe!];
    return ['dart', 'run', '$toolDir/corpus.dart'];
  }

  /// Compiles this tree's corpus tool once (workers start at once and run
  /// AOT code).
  Future<void> compile() async {
    if (args.contains('--jit')) return;
    if (opt(args, 'exe') case final String e) {
      exe = e;
      return;
    }
    // `dart build cli`: the AOT executable with its native assets (the
    // Lua compiler the driver's text chunks need) next to it.
    final out = '$dir/bin/corpus-$commit-$pid';
    stderr.writeln('compiling the corpus tool ($out)');
    final r = await Process.run('dart', [
      'build',
      'cli',
      '-t',
      '$toolDir/corpus.dart',
      '-o',
      out,
    ], workingDirectory: toolDir);
    final bin = '$out/bundle/bin/corpus';
    if (r.exitCode != 0 || !File(bin).existsSync()) {
      stderr.writeln('${r.stdout}${r.stderr}');
      exit(2);
    }
    exe = bin;
  }

  Future<void> pool<T>(List<T> items, Future<void> Function(T) f) async {
    final queue = [...items];
    Future<void> w() async {
      while (queue.isNotEmpty) {
        await f(queue.removeAt(0));
      }
    }

    await Future.wait([
      for (var i = 0; i < math.min(jobs, items.length); i++) w(),
    ]);
  }

  Future<int> run(String cmd) async {
    switch (cmd) {
      case 'record':
        return record();
      case 'baseline':
        return baseline(runs);
      case 'rebaseline':
        if (opt(args, 'only') == null && !args.contains('--all')) {
          stderr.writeln('rebaseline: --only=<ids> or --all');
          return 2;
        }
        return baseline(runs, merge: true);
      case 'check':
        return check();
    }
    return 2;
  }

  Future<int> record() async {
    final list = runs;
    var failed = 0;
    final empty = File('$dir/empty_route.json');
    Directory(dir).createSync(recursive: true);
    empty.writeAsStringSync('[]');
    final hints =
        jsonDecode(File('$toolDir/episode_check_hints.json').readAsStringSync())
            as Map;
    final sw = Stopwatch()..start();
    await pool(list, (r) async {
      final rd = Directory('$dir/runs/${r.id}')..createSync(recursive: true);
      final meta = <String, Object?>{
        'id': r.id,
        'recordedOn': commit,
        'made': DateTime.now().toIso8601String(),
      };
      if (r.newgame case final c?) {
        final hint = (hints['${r.episode}'] as Map?) ?? const {};
        final prefer = r.json['prefer'] ?? hint['prefer$c'] ?? hint['prefer'];
        final a = [
          'run',
          '$toolDir/episode_probe.dart',
          '$slices/ep${r.episode}',
          switch (r.json['script']) {
            final String p => '$toolDir/../../../$p',
            _ => empty.path,
          },
          '${rd.path}/probe',
          '${r.json['limit'] ?? 7200}',
          '--choices=$c',
          if (r.json['freewalk'] != false) ...['--freewalk', '--combat'],
          '--prefer=${prefer ?? ''}',
          '--seed=${seedOf(r)}',
          '--record=${routeOf(r)}',
        ];
        stderr.writeln('record ${r.id}: dart ${a.join(' ')}');
        final t = Stopwatch()..start();
        final p = await Process.run('dart', a, workingDirectory: toolDir);
        File(
          '${rd.path}/probe.out',
        ).writeAsStringSync('${p.stdout}${p.stderr}');
        meta['wall'] = t.elapsed.inSeconds;
        meta['seed'] = seedOf(r);
        meta['probe'] = a.sublist(2);
        if (p.exitCode != 0 || !File(routeOf(r)).existsSync()) {
          failed++;
          stderr.writeln('record ${r.id}: FAILED (${rd.path}/probe.out)');
        } else {
          final marks = '${p.stdout}'.trim().split('\n');
          meta['end'] = marks.lastWhere(
            (l) => l.startsWith('end '),
            orElse: () => '',
          );
          stderr.writeln(
            'record ${r.id}: ${meta['end']} (${t.elapsed.inSeconds} s)',
          );
        }
      } else if (r.route case final src?) {
        // A play route: the route and its user store, so the run replays
        // wherever the corpus goes.
        final path = src.startsWith('/') ? src : mcsmPath(src);
        final text = readRoute(path);
        File(routeOf(r)).writeAsBytesSync(gzip.encode(utf8.encode(text)));
        final h = jsonDecode(text.split('\n').first) as Map;
        final store = (h['start'] as Map?)?['store'] as String?;
        if (store != null && Directory(store).existsSync()) {
          final to = '${rd.path}/store';
          if (Directory(to).existsSync()) {
            Directory(to).deleteSync(recursive: true);
          }
          Process.runSync('cp', ['-R', store, to]);
        }
        meta['source'] = src;
        stderr.writeln('record ${r.id}: copied $src');
      }
      File(
        '${rd.path}/meta.json',
      ).writeAsStringSync(const JsonEncoder.withIndent(' ').convert(meta));
    });
    stderr.writeln(
      'record: ${list.length} runs, $failed failed, ${sw.elapsed.inSeconds} s',
    );
    return failed == 0 ? 0 : 1;
  }

  /// A new game's time() seed: the run's `seed`, else the list's
  /// (corpus.json `seed`), else the probe's default. Never 0: that leaves
  /// the engine RNG stuck at 0 (episode_probe --seed).
  int seedOf(CorpusRun r) =>
      ((r.json['seed'] ?? listJson['seed'] ?? fixedTimeSeed) as num).toInt();

  List<String> replayArgs(CorpusRun r) {
    final store = Directory('$dir/runs/${r.id}/store');
    return [
      'replay',
      routeOf(r),
      '--slice=${sliceOf(r)}',
      if (store.existsSync()) '--store=${store.path}',
      // --gate: a long run only to its gateUntil (the land gate's wall time).
      if (args.contains('--gate') && r.json['gateUntil'] != null)
        '--until=${r.json['gateUntil']}'
      else if (r.json['until'] case final u?)
        '--until=$u',
      for (final a in args)
        if (a.startsWith('--cam-') ||
            a.startsWith('--agent-') ||
            a.startsWith('--tail=') ||
            a == '--full' ||
            a == '--no-audio')
          a,
    ];
  }

  Future<int> baseline(List<CorpusRun> list, {bool merge = false}) async {
    await compile();
    final bd = Directory('$dir/baseline')..createSync(recursive: true);
    final metaFile = File('${bd.path}/BASELINE.json');
    // A partial baseline (--only) keeps the other runs' entries.
    if (opt(args, 'only') != null) merge = true;
    final meta = merge && metaFile.existsSync()
        ? (jsonDecode(metaFile.readAsStringSync()) as Map)
              .cast<String, Object?>()
        : <String, Object?>{'runs': <String, Object?>{}};
    final runMeta = (meta['runs'] as Map).cast<String, Object?>();
    final w = await worker();
    var failed = 0;
    final sw = Stopwatch()..start();
    await pool(list, (r) async {
      if (!File(routeOf(r)).existsSync()) {
        stderr.writeln('baseline ${r.id}: no route (run record first)');
        failed++;
        return;
      }
      final out = '${bd.path}/${r.id}.fp.gz';
      final res = '${bd.path}/${r.id}.json';
      final p = await Process.run(w.first, [
        ...w.skip(1),
        ...replayArgs(r),
        '--out=$out',
        '--result=$res',
      ]);
      if (p.exitCode != 0) {
        failed++;
        stderr.writeln('baseline ${r.id}: FAILED\n${p.stdout}${p.stderr}');
        return;
      }
      runMeta[r.id] = {
        'commit': commit,
        'slice': sliceId(sliceOf(r)),
        'result': jsonDecode(File(res).readAsStringSync()),
      };
      stderr.writeln('baseline ${r.id}: ${'${p.stdout}'.trim()}');
    });
    meta['commit'] = commit;
    meta['made'] = DateTime.now().toIso8601String();
    metaFile.writeAsStringSync(const JsonEncoder.withIndent(' ').convert(meta));
    stderr.writeln(
      'baseline: ${list.length} runs, $failed failed, ${sw.elapsed.inSeconds} s wall',
    );
    return failed == 0 ? 0 : 1;
  }

  Future<int> check() async {
    await compile();
    final list = runs;
    final metaFile = File('$dir/baseline/BASELINE.json');
    if (!metaFile.existsSync()) {
      stderr.writeln('check: no baseline in $dir (run baseline first)');
      return 2;
    }
    final meta = jsonDecode(metaFile.readAsStringSync()) as Map;
    final stamp = DateTime.now()
        .toIso8601String()
        .replaceAll(RegExp(r'[-:]'), '')
        .substring(0, 15)
        .replaceAll('T', '-');
    final out = Directory(opt(args, 'out') ?? '$dir/checks/$stamp-$commit')
      ..createSync(recursive: true);
    final expect = _Expect.load(opt(args, 'expect'));
    final w = await worker();
    final results = <String, Map<String, Object?>>{};
    final sw = Stopwatch()..start();
    await pool(list, (r) async {
      final bm = (meta['runs'] as Map)[r.id] as Map?;
      final res = '${out.path}/${r.id}.json';
      final note = <String>[];
      if (bm == null) note.add('no baseline for this run');
      if (bm != null && bm['slice'] != sliceId(sliceOf(r))) {
        note.add(
          'its slice changed since the baseline (${bm['slice']} -> '
          '${sliceId(sliceOf(r))}): rebaseline after a reslice',
        );
      }
      final p = await Process.run(w.first, [
        ...w.skip(1),
        ...replayArgs(r),
        '--baseline=$dir/baseline/${r.id}.fp.gz',
        '--out=${out.path}/${r.id}.fp.gz',
        '--result=$res',
      ]);
      final j = File(res).existsSync()
          ? (jsonDecode(File(res).readAsStringSync()) as Map)
                .cast<String, Object?>()
          : <String, Object?>{'error': '${p.stdout}${p.stderr}'};
      if (p.exitCode > 1) j['error'] = '${p.stdout}${p.stderr}'.trim();
      j['notes'] = note;
      results[r.id] = j;
      // A run that matches keeps no fingerprint (they are tens of MB);
      // --keep-fp keeps every one (to re-baseline from a --full check).
      final fp = File('${out.path}/${r.id}.fp.gz');
      if (!args.contains('--keep-fp') &&
          ((j['first'] as List?) ?? const []).isEmpty &&
          fp.existsSync()) {
        fp.deleteSync();
      }
      stderr.writeln('check ${r.id}: ${'${p.stdout}'.trim().split('\n').last}');
    });
    // The report: first divergence per run, then a summary.
    final rep = StringBuffer();
    final sink = _BufSink(rep);
    var unexpected = 0, expected = 0, same = 0, errors = 0;
    for (final r in list) {
      final j = results[r.id]!;
      final first = (j['first'] as List?) ?? const [];
      if (j['error'] != null) {
        errors++;
        rep.writeln('${r.id}: ERROR ${j['error']}');
        continue;
      }
      printFirst(sink, r.id, first);
      for (final n in j['notes'] as List) {
        rep.writeln('  note: $n');
      }
      if (first.isEmpty) {
        same++;
        if (j['baselineLeft'] == true) {
          rep.writeln('  note: the baseline run is longer');
        }
        continue;
      }
      final chans = {for (final d in first) '${(d as Map)['channel']}'};
      final why = expect.explains(r.id, chans);
      if (why != null) {
        expected++;
        rep.writeln('  expected: $why');
      } else {
        unexpected++;
      }
    }
    rep.writeln(
      '\nsummary: ${list.length} runs at $commit against baseline '
      '${meta['commit']}: $same same, $expected expected divergences, '
      '$unexpected unexpected, $errors errors; ${sw.elapsed.inSeconds} s wall, '
      '$jobs jobs ($out)',
    );
    File('${out.path}/report.txt').writeAsStringSync('$rep');
    stdout.write(rep);
    return unexpected + errors == 0 ? 0 : 1;
  }
}

class _BufSink implements IOSink {
  _BufSink(this.b);
  final StringBuffer b;
  @override
  void writeln([Object? o = '']) => b.writeln(o);
  @override
  dynamic noSuchMethod(Invocation i) => throw UnimplementedError();
}

/// The expected-divergences note a landing writes.
class _Expect {
  _Expect(this.entries);
  final List<(String, Set<String>, String)> entries;

  static _Expect load(String? path) {
    if (path == null || !File(path).existsSync()) return _Expect(const []);
    final e = <(String, Set<String>, String)>[];
    for (var l in File(path).readAsLinesSync()) {
      final hash = l.indexOf('#');
      final why = hash < 0 ? '' : l.substring(hash + 1).trim();
      if (hash >= 0) l = l.substring(0, hash);
      final parts = l.trim().split(RegExp(r'\s+'));
      if (parts.first.isEmpty) continue;
      e.add((
        parts.first,
        parts.length > 1 ? parts[1].split(',').toSet() : <String>{},
        why,
      ));
    }
    return _Expect(e);
  }

  /// Why [id]'s divergence in [channels] is expected, or null.
  String? explains(String id, Set<String> channels) {
    for (final (pattern, chans, why) in entries) {
      if (!glob(pattern, id)) continue;
      if (chans.isEmpty || channels.every(chans.contains)) {
        return why.isEmpty ? '(listed)' : why;
      }
    }
    return null;
  }
}
