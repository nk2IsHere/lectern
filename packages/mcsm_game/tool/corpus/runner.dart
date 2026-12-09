import 'dart:convert';
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_replay/corpus.dart';

import 'io.dart';

/// The new games' fields of a run of corpus.json.
extension CorpusRunFields on CorpusRun {
  int? get episode => (this.json['episode'] as num?)?.toInt();
  String? get newgame => this.json['newgame'] as String?;
  String? get route => this.json['route'] as String?;
}

/// mcsm's corpus on prismarine_replay's runner: S1's slices, new games
/// recorded by the episode probe and play routes copied with their stores.
class McsmCorpus extends Corpus {
  McsmCorpus(super.args)
    : slices = opt(args, 'slices'),
      super(
        dir: opt(args, 'corpus') ?? mcsmPath('corpus'),
        entry: '$toolDir/corpus.dart',
      );

  /// The folder of the slices when given (`--slices`), else each episode
  /// in the game folder ([convertedSlice]).
  final String? slices;

  String _episode(String name) =>
      slices == null ? convertedSlice(name) : '$slices/$name';
  late File _empty;
  late Map _hints;

  @override
  String sliceOf(CorpusRun r) {
    if (r.episode case final e?) return _layer('ep$e');
    final h = jsonDecode(readRoute(routeOf(r)).split('\n').first) as Map;
    return _layer('${h['slice']}'.split('/').last);
  }

  /// The slice [name] of the corpus's runs and routes, an episode's base as
  /// its default layer, which the runs play.
  String _layer(String name) =>
      _episode(gameDeclarations().playableNamed(name));

  /// The slice's identity (its manifest's size and modification time).
  @override
  String sliceId(String slice) {
    final m = overlayGameFile(slice, 'manifest.json');
    if (m == null) return 'missing';
    return '${m.length}@${m.modified.toUtc().toIso8601String()}';
  }

  @override
  List<String> runArgs(CorpusRun r) {
    final store = Directory('$dir/runs/${r.id}/store');
    return [
      '--slice=${sliceOf(r)}',
      if (store.existsSync()) '--store=${store.path}',
    ];
  }

  /// The compare's tolerances and --no-audio go to every replay.
  @override
  bool passes(String arg) =>
      arg.startsWith('--cam-') ||
      arg.startsWith('--agent-') ||
      arg == '--no-audio';

  @override
  Future<void> beforeRecord() async {
    _empty = File('$dir/empty_route.json')..writeAsStringSync('[]');
    _hints =
        jsonDecode(File('$toolDir/episode_check_hints.json').readAsStringSync())
            as Map;
  }

  @override
  Future<bool> recordRun(
    CorpusRun r,
    Directory rd,
    Map<String, Object?> meta,
  ) async {
    if (r.newgame case final c?) {
      final hint = (_hints['${r.episode}'] as Map?) ?? const {};
      final prefer = r.json['prefer'] ?? hint['prefer$c'] ?? hint['prefer'];
      final a = [
        'run',
        '$toolDir/episode_probe.dart',
        _episode('ep${r.episode}'),
        switch (r.json['script']) {
          final String p => '$toolDir/../../../$p',
          _ => _empty.path,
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
      File('${rd.path}/probe.out').writeAsStringSync('${p.stdout}${p.stderr}');
      meta['wall'] = t.elapsed.inSeconds;
      meta['seed'] = seedOf(r);
      meta['probe'] = a.sublist(2);
      if (p.exitCode != 0 || !File(routeOf(r)).existsSync()) {
        stderr.writeln('record ${r.id}: FAILED (${rd.path}/probe.out)');
        return false;
      }
      final marks = '${p.stdout}'.trim().split('\n');
      meta['end'] = marks.lastWhere(
        (l) => l.startsWith('end '),
        orElse: () => '',
      );
      stderr.writeln(
        'record ${r.id}: ${meta['end']} (${t.elapsed.inSeconds} s)',
      );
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
    return true;
  }

  /// A new game's time() seed: the run's `seed`, else the list's
  /// (corpus.json `seed`), else the probe's default. Never 0: that leaves
  /// the engine RNG stuck at 0 (episode_probe --seed).
  int seedOf(CorpusRun r) =>
      ((r.json['seed'] ?? listJson['seed'] ?? fixedTimeSeed) as num).toInt();
}
