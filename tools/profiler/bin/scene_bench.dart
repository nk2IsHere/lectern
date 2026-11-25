// The per-scene frame-time bench of the release player (usage: --help).
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:profiler/player_build.dart';

const _usage = r'''
The per-scene frame-time bench: runs the release player unattended over
every entry of a manifest (by default tools/profiler/scene_bench.json:
each Ep101 and Ep102 debug-menu scene, plus stretches of play-test runs)
and reports, per scene, the wall frame gaps the player measured
(`--profile` frames.jsonl): p50 / p95 / p99 / max and the frames over
the 60 fps budget (16.7 ms). The bar is 60 fps in every scene.

  dart run tools/profiler/bin/scene_bench.dart [--player=<mcsm_player binary>]
      [--out=<dir>] [--only=<regexp>] [--seconds=<s>] [--window=WxH]
      [--manifest=<file>] [--compare=<an earlier out dir>] [--extra=<args>]

Without --player it builds the release player of the repository with the
prismarine command first. Run it on a quiet machine: the load average is in
the table.

Entries:
- `debug`: a shipped debug-menu button (`script`, `command`) started as
  the launcher starts it, then `seconds` of game time at a fixed 1/60 s
  per frame (a synthesized route, so every run plays the same frames;
  there is no input, so free walk idles and choices time out).
- `route`: a recorded run (`route`, relative to MCSM_DATA) from `from` to
  `until` (game seconds; `--start-at` fast-forwards to `from`).
The first `skip` seconds after the start are not counted (the boot and
the first scene's load). Frames that load or warm up a scene host (the
game's black-out at a scene switch) are counted apart, as `switch`.

Writes <out>/<entry>/ (route, profile, stdout) and <out>/results.json,
and prints a table (Markdown). Measure on a quiet machine: the load
average is recorded with each entry.
''';

const budgetMs = 1000 / 60;

/// A frame counts as over the budget past this (timer jitter on a frame
/// paced at the display's 16.7 ms is well under a millisecond).
const overMs = budgetMs + 0.8;

String? _opt(List<String> args, String name) {
  for (final a in args) {
    if (a.startsWith('--$name=')) return a.substring(name.length + 3);
  }
  return null;
}

String _data() {
  final env = Platform.environment['MCSM_DATA'];
  if (env != null && env.isNotEmpty) return env;
  throw StateError('MCSM_DATA is not set (export MCSM_DATA, the data folder)');
}

double _loadAverage() {
  final r = Process.runSync('sysctl', ['-n', 'vm.loadavg']);
  final m = RegExp(r'([\d.]+)').firstMatch('${r.stdout}');
  return m == null ? -1 : double.parse(m.group(1)!);
}

double _pct(List<double> sorted, double p) => sorted.isEmpty
    ? 0
    : sorted[((sorted.length - 1) * p).round().clamp(0, sorted.length - 1)];

/// The player running now: killed when the bench is interrupted.
Process? _current;

Future<void> main(List<String> args) async {
  if (args.contains('--help') || args.contains('-h')) {
    stdout.write(_usage);
    exit(0);
  }
  // INT or TERM (a timeout, a killed wrapper): the running player goes
  // with the bench.
  for (final s in [ProcessSignal.sigint, ProcessSignal.sigterm]) {
    s.watch().listen((_) {
      _current?.kill(ProcessSignal.sigkill);
      exit(130);
    });
  }
  final repo = File.fromUri(Platform.script).parent.parent.parent.parent.path;
  final manifestPath =
      _opt(args, 'manifest') ?? '$repo/tools/profiler/scene_bench.json';
  final manifest =
      jsonDecode(File(manifestPath).readAsStringSync()) as Map<String, Object?>;
  final player = _opt(args, 'player') ?? await buildPlayer(repo);
  final data = _data();
  final stamp = DateTime.now()
      .toIso8601String()
      .replaceAll(RegExp(r'[-:]'), '')
      .substring(0, 15);
  final out = _opt(args, 'out') ?? '$data/bench/scenes-$stamp';
  final only = _opt(args, 'only');
  final window = _opt(args, 'window') ?? manifest['window'] as String;
  final defSeconds =
      double.tryParse(_opt(args, 'seconds') ?? '') ??
      (manifest['seconds'] as num).toDouble();
  final defSkip = (manifest['skip'] as num? ?? 4).toDouble();
  final extra = (_opt(args, 'extra') ?? '')
      .split(' ')
      .where((s) => s.isNotEmpty)
      .toList();
  Directory(out).createSync(recursive: true);
  final results = <Map<String, Object?>>[];
  for (final e in (manifest['entries'] as List).cast<Map<String, Object?>>()) {
    final name = e['name'] as String;
    if (only != null && !RegExp(only).hasMatch(name)) continue;
    final dir = '$out/${name.replaceAll('/', '_')}';
    Directory(dir).createSync(recursive: true);
    // An entry's `season` (default s1) names where an old slice sits; the
    // game folder holds the episode by its name alone.
    final season = e['season'] ?? 's1';
    final episode = '$data/converted/game/${e['slice']}';
    final slice = File('$episode/metadata.yml').existsSync()
        ? episode
        : '$data/converted/$season/slices/${e['slice']}';
    final skip = (e['skip'] as num? ?? defSkip).toDouble();
    final seconds = (e['seconds'] as num? ?? defSeconds).toDouble();
    late final double from, until;
    final runArgs = <String>[];
    if (e['debug'] case final Map<String, Object?> d) {
      from = skip;
      until = skip + seconds;
      final frames = ((until + 1) * 60).ceil();
      final route = StringBuffer()
        ..writeln(
          jsonEncode({
            'mcsmRoute': 1,
            'slice': slice,
            'seed': 1,
            'start': {
              'kind': 'debug',
              'script': d['script'],
              if (d['command'] != null) 'command': d['command'],
            },
            't0': 0.0,
            'frame0': 0,
          }),
        );
      for (var i = 0; i < frames; i++) {
        route.writeln('{"dt":0.016667,"focus":true}');
      }
      File('$dir/route.jsonl').writeAsStringSync(route.toString());
      runArgs.add('--route=$dir/route.jsonl');
    } else {
      from = (e['from'] as num? ?? 0).toDouble();
      until = (e['until'] as num).toDouble();
      runArgs.add('--route=$data/${e['route']}');
      if (from > 0) runArgs.add('--start-at=t:$from');
    }
    final load0 = _loadAverage();
    final argv = [
      '--background=on',
      '--saves=off',
      '--audio=mute',
      '--slice=$slice',
      '--routes=$repo/apps/mcsm_player/tool/routes',
      '--window=$window',
      '--profile=$dir/profile',
      '--until=$until',
      ...runArgs,
      ...extra,
    ];
    stdout.writeln('== $name (load $load0)');
    final sw = Stopwatch()..start();
    final p = await Process.start(player, argv);
    _current = p;
    final log = File('$dir/stdout.txt').openWrite();
    final done = Future.wait([p.stdout.pipe(log), p.stderr.drain<void>()]);
    // Generous: the boot, the UI preload, a fast-forward at ~8x.
    final limit = Duration(seconds: (60 + until - from + from / 4).ceil() + 60);
    final code = await p.exitCode.timeout(
      limit,
      onTimeout: () async {
        p.kill();
        // A player that ignores TERM goes too.
        return p.exitCode.timeout(
          const Duration(seconds: 5),
          onTimeout: () {
            p.kill(ProcessSignal.sigkill);
            return -1;
          },
        );
      },
    );
    _current = null;
    await done;
    final load1 = _loadAverage();
    final r = summarize(
      '$dir/profile/frames.jsonl',
      from: from + (e['debug'] != null ? 0 : skip.clamp(0, 2)),
      until: until,
    );
    r
      ..['name'] = name
      ..['exit'] = code
      ..['load'] = [load0, load1]
      ..['wallSeconds'] = sw.elapsed.inMilliseconds / 1000;
    results.add(r);
    stdout.writeln(_row(r));
    File('$out/results.json').writeAsStringSync(
      const JsonEncoder.withIndent(' ').convert({
        'window': window,
        'player': player,
        'extra': extra,
        'entries': results,
      }),
    );
  }
  final compare = _opt(args, 'compare');
  final before = compare == null
      ? null
      : {
          for (final r
              in ((jsonDecode(File('$compare/results.json').readAsStringSync())
                          as Map)['entries']
                      as List)
                  .cast<Map<String, Object?>>())
            r['name']: r,
        };
  final table = StringBuffer()
    ..writeln('')
    ..writeln(
      '| Scene | frames | p50 | p95 | p99 | max | > 16.7 ms | GPU-paced | switch max | mem peak / end (MB) | load |',
    )
    ..writeln('|---|---|---|---|---|---|---|---|---|---|---|');
  for (final r in results) {
    final b = before?[r['name']];
    table.writeln(_row(r, before: b));
  }
  stdout.write(table);
  File('$out/table.md').writeAsStringSync(table.toString());
  await stdout.flush();
  exit(0);
}

String _f(Object? v) => v is num ? v.toStringAsFixed(1) : '-';

String _row(Map<String, Object?> r, {Map<String, Object?>? before}) {
  String c(String k) =>
      before == null ? _f(r[k]) : '${_f(before[k])} → ${_f(r[k])}';
  final over = before == null
      ? '${r['over']} (${_f(r['overPct'])} %)'
      : '${before['over']} → ${r['over']} (${_f(r['overPct'])} %)';
  final load = (r['load'] as List).map(_f).join('–');
  return '| ${r['name']} | ${r['frames']} | ${c('p50')} | ${c('p95')} | '
      '${c('p99')} | ${c('max')} | $over | ${before == null ? '' : '${before['paced']} → '}${r['paced']} | '
      '${c('switchMax')} | ${c('memPeak')} / ${c('memEnd')} | $load |';
}

/// The gaps in [path] (frames.jsonl) with `from <= t < until`, split into
/// play frames and scene-switch frames (a host load or warm-up), with the
/// play frames' p50 of each timed section.
Map<String, Object?> summarize(
  String path, {
  required double from,
  required double until,
}) {
  final f = File(path);
  if (!f.existsSync()) return {'frames': 0, 'error': 'no frames.jsonl'};
  final play = <double>[], switches = <double>[];
  // Play frames that waited on the OS, not on us: a gap past 40 ms whose
  // longest UI-isolate block and sim wait together are under a third of it.
  // Unattended windows get bursts of these (~58–67 ms each, the game idle);
  // they count in p50…max, and `p99x`/`maxx` leave them out.
  final ours = <double>[];
  var throttled = 0;
  // Frames whose 3D view re-presented its previous image (flutter_scene's
  // GPU pacing: the GPU was frames behind): a repeated picture on screen.
  var paced = 0, pacedOrOver = 0;
  final sections = <String, List<double>>{};
  final worst = <(double, double)>[];
  // Memory over the whole run (MB): the footprint samples, and the last
  // sample's GPU memory by kind.
  final footprint = <double>[];
  final windowFootprint = <double>[];
  var gpu = <String, double>{};
  for (final line in f.readAsLinesSync()) {
    if (line.isEmpty) continue;
    final m = jsonDecode(line) as Map<String, Object?>;
    final t = (m['t'] as num).toDouble();
    if (m['mem.footprint'] case final num fp) {
      footprint.add(fp.toDouble());
      if (t >= from && t < until) windowFootprint.add(fp.toDouble());
      gpu = {
        for (final MapEntry(:key, :value) in m.entries)
          if (key.startsWith('mem.gpu.') && value is num)
            key.substring(8): value.toDouble(),
      };
    }
    final gap = (m['gap'] as num?)?.toDouble();
    if (gap == null || t < from || t >= until) continue;
    final isSwitch =
        ((m['load.host'] as num?) ?? 0) > 2 || m.containsKey('load.prewarm');
    (isSwitch ? switches : play).add(gap);
    if (isSwitch) continue;
    final held =
        ((m['loop.lag'] as num?) ?? 0).toDouble() +
        ((m['sim.wait'] as num?) ?? 0).toDouble();
    if (gap > 40 && held < gap / 3) {
      throttled++;
    } else {
      ours.add(gap);
    }
    worst.add((gap, t));
    final isPaced = m.containsKey('paced.3d');
    if (isPaced) paced++;
    if (isPaced || gap > overMs) pacedOrOver++;
    for (final MapEntry(:key, :value) in m.entries) {
      if (value is num &&
          !key.startsWith('mem.') &&
          key != 't' &&
          key != 'dt' &&
          key != 'wall' &&
          key != 'rss' &&
          key != 'gap') {
        (sections[key] ??= []).add(value.toDouble());
      }
    }
  }
  play.sort();
  ours.sort();
  switches.sort();
  worst.sort((a, b) => b.$1.compareTo(a.$1));
  final n = play.length;
  final over = play.where((g) => g > overMs).length;
  return {
    'frames': n,
    'p50': _pct(play, .5),
    'p95': _pct(play, .95),
    'p99': _pct(play, .99),
    'max': play.isEmpty ? 0 : play.last,
    'throttled': throttled,
    'p99x': _pct(ours, .99),
    'maxx': ours.isEmpty ? 0 : ours.last,
    'over': over,
    'overPct': n == 0 ? 0 : 100 * over / n,
    'paced': paced,
    'missed': pacedOrOver,
    'over25': play.where((g) => g > 25).length,
    'over50': play.where((g) => g > 50).length,
    'fps': n == 0 ? 0 : 1000 * n / play.fold<double>(0, (a, b) => a + b),
    'memPeak': footprint.isEmpty ? null : footprint.reduce(math.max),
    'memEnd': footprint.isEmpty ? null : footprint.last,
    'memWindowStart': windowFootprint.isEmpty ? null : windowFootprint.first,
    'memWindowEnd': windowFootprint.isEmpty ? null : windowFootprint.last,
    'gpuMB': gpu,
    'switches': switches.length,
    'switchMax': switches.isEmpty ? null : switches.last,
    'worst': [
      for (final (g, t) in worst.take(8)) {'t': t, 'gap': g},
    ],
    'sections': {
      for (final MapEntry(:key, :value) in sections.entries)
        key: () {
          // Sections absent in a frame count as 0 there.
          final v = [
            ...value,
            ...List.filled(math.max(0, n - value.length), 0.0),
          ]..sort();
          return {'p50': _pct(v, .5), 'p95': _pct(v, .95), 'max': v.last};
        }(),
    },
  };
}
