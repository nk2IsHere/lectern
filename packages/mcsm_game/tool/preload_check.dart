// Preload coverage along a recorded route (perf: hitches at cuts). Replays
// the route headless with the session's preloader on, and lets every
// prefetch finish before the next frame (workers infinitely fast, one frame
// late at best). A synchronous load after warm-up is then a load no preload
// signal reached a frame ahead: what real time pays as a hitch however fast
// the workers are.
//
//   dart run tool/preload_check.dart <route.jsonl> [--from=<s>] [--until=<s>]
//       [--slice=<dir>] [--min=<ms>] [--keep] [--budget-mb=<n>]
//
// Prints each miss (game time, kind, name, ms; ≥ --min ms, default 0), the
// misses per kind, and the chores the preloader reached (count) with their
// lead before first use (p10/p50).
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

String? _opt(List<String> args, String name) {
  for (final a in args) {
    if (a.startsWith('--$name=')) return a.substring(name.length + 3);
  }
  return null;
}

/// The player's bootRun (apps/mcsm_player debug/saves.dart).
void _boot(GameSession g, Map<String, Object?> start) {
  final set = g.slice.episodeSet ?? 'Minecraft101';
  switch (start['kind']) {
    case 'continue':
      g.bootContinue(set, save: start['save'] as String?);
    case 'load':
      g.bootLoadGame(set, start['bundle']! as String);
    case 'debug':
      g.bootDebugEntry(
        set,
        start['script']! as String,
        start['command'] as String?,
      );
    case 'episode':
      g.bootEpisode(set, choices: start['choices'] as String? ?? 'random');
    default:
      g.boot();
  }
}

Future<void> main(List<String> args) async {
  final routePath = args.firstWhere((a) => !a.startsWith('--'));
  final from = double.parse(_opt(args, 'from') ?? '0');
  final until = double.parse(_opt(args, 'until') ?? '1e9');
  final min = double.parse(_opt(args, 'min') ?? '0');
  final replay = InputReplay.file(routePath);
  final slice = _opt(args, 'slice') ?? mcsmPath('converted/s1/slices/ep101');
  late final GameSession g;
  g = GameSession(
    slice,
    time: () => replay.seed + g.clock.floor(),
    store: UserStore(replay.start!['store']! as String, writable: false),
    dt: 1 / 30,
    preload: true,
    log: (_) {},
  );
  g.onFrameTime = qteProbe(g);
  replay.bootWindow(g);
  _boot(g, replay.start!);
  if (_opt(args, 'budget-mb') case final String mb) {
    g.preloader!.lookAheadBytes = int.parse(mb) << 20;
  }
  // --keep: nothing freed and no budget (what the lookahead alone holds).
  if (args.contains('--keep')) {
    g.preloader!
      ..freeing = false
      ..lookAheadBytes = 1 << 40;
  }
  final misses = <(double, String, String, double)>[];
  g.slice.onHitch = (kind, name, ms) {
    final t = g.runtime.time;
    if (t >= from) misses.add((t, kind, name, ms));
  };
  // When each chore was first prefetched, and its first play.
  final ready = <String, double>{};
  final leads = <double>[];
  final prefetched = g.slice.onPrefetched;
  g.slice.onPrefetched = (kind, name, chore, priority) {
    if (kind == 'chore') ready.putIfAbsent(name, () => g.runtime.time);
    prefetched?.call(kind, name, chore, priority);
  };
  final played = <String>{};
  g.runtime.chorePlayed.add((file, _) {
    final name = file.toLowerCase();
    if (!played.add(name) || g.runtime.time < from) return;
    if (ready[name] case final r?) leads.add(g.runtime.time - r);
  });
  final pool = g.slice.jobs!;
  var n = 0, peak = 0;
  var peakAt = 0.0;
  while (g.sliceEnded == null && g.runtime.time < until) {
    final dt = replay.beforeTick(g);
    if (dt == null) break;
    g.tick(dt);
    // Every prefetch asked for so far lands before the next frame (and the
    // preloader's queued chain work runs, with what it asks for).
    do {
      await pool.idle();
      await Future<void>.delayed(Duration.zero);
    } while (g.preloader?.pending ?? false);
    if (g.slice.unusedBytes > peak) {
      peak = g.slice.unusedBytes;
      peakAt = g.runtime.time;
    }
    if (++n % 900 == 0) {
      stderr.writeln('t=${g.runtime.time.toStringAsFixed(1)}');
    }
  }
  pool.close();
  final byKind = <String, (int, double)>{};
  for (final (t, kind, name, ms) in misses) {
    final (c, s) = byKind[kind] ?? (0, 0.0);
    byKind[kind] = (c + 1, s + ms);
    if (ms >= min) {
      stdout.writeln(
        '${t.toStringAsFixed(2).padLeft(8)} $kind $name '
        '${ms.toStringAsFixed(1)} ms',
      );
    }
  }
  stdout.writeln(
    '== $routePath ${from.toStringAsFixed(1)}–'
    '${g.runtime.time.toStringAsFixed(1)} s: ${misses.length} misses '
    '(${misses.fold(0.0, (a, m) => a + m.$4).toStringAsFixed(0)} ms), '
    '${misses.where((m) => m.$4 >= 5).length} ≥ 5 ms',
  );
  for (final MapEntry(:key, :value) in byKind.entries) {
    stdout.writeln('  $key: ${value.$1} (${value.$2.toStringAsFixed(0)} ms)');
  }
  stdout.writeln(
    '  prefetched but unused: peak ${(peak / 1e6).toStringAsFixed(1)} MB '
    'of files at ${peakAt.toStringAsFixed(1)} s, '
    '${(g.slice.unusedBytes / 1e6).toStringAsFixed(1)} MB at the end; '
    'freed ${g.preloader!.evicted} entries',
  );
  leads.sort();
  if (leads.isNotEmpty) {
    double q(double p) => leads[((leads.length - 1) * p).round()];
    stdout.writeln(
      '  chores played after a prefetch: ${leads.length}, lead p10 '
      '${q(.1).toStringAsFixed(2)} s, p50 ${q(.5).toStringAsFixed(2)} s',
    );
  }
  // Done: exit explicitly, so worker isolates, pools or open ports (the
  // preloader's job pool, a VM service) can't keep the process alive.
  await stdout.flush();
  exit(0);
}
