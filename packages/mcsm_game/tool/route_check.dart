// Route check: replays a recorded route headless (as route_bench does) and,
// at the frame of each given F12 dump, compares the game with the dump's
// state.json — time, scenes, playing chores and their times, every live
// agent's placement, the last event-log lines. A replay that reaches the
// user's state reports `same`; the first differences are listed otherwise.
//
//   dart run tool/route_check.dart <route.jsonl> <dump dir>... [--slice=<dir>]
//       [--events=<file>] [--preload] [--track=<agent>:<file>]
//
// The dumps must come from the run that recorded the route (their routes
// are its prefixes): a run's route.jsonl with any of its dumps, or the
// latest dump's route with the earlier ones.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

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

/// Event-log lines only a real-time run writes: the preloader's `hitch`,
/// the player's `held` (RenderDelay), `host` and `warning` lines.
const _uiLines = {'hitch', 'held', 'host', 'warning'};

/// [g] against a dump's [want] (state.json); the differences, at most [max].
List<String> _compare(
  GameSession g,
  Map<String, Object?> want, {
  int max = 12,
}) {
  final out = <String>[];
  final rt = g.runtime;
  void diff(String what) {
    if (out.length < max) out.add(what);
  }

  final t = (want['time'] as num).toDouble();
  if ((rt.time - t).abs() > 1e-6) diff('time ${rt.time} vs $t');
  if (g.scenes.bottomScene?.name != want['bottomScene']) {
    diff(
      'bottom scene ${g.scenes.bottomScene?.name} vs ${want['bottomScene']}',
    );
  }
  if (rt.camera.current?.agent != want['camera']) {
    diff('camera ${rt.camera.current?.agent} vs ${want['camera']}');
  }
  final active = {
    for (final s in (want['scenes'] as List).cast<Map>())
      if (s['active'] == true) s['name'] as String,
  };
  final have = {
    for (final s in g.scenes.scenes)
      if (s.active) s.name,
  };
  if (active.length != have.length || !active.containsAll(have)) {
    diff('active scenes $have vs $active');
  }
  // Chores: name → times (a chore can play more than once).
  final chores = <String, List<double>>{};
  for (final c in rt.engine.playing) {
    (chores[c.data.name] ??= []).add(c.controller.time);
  }
  final wantChores = <String, List<double>>{};
  for (final c in (want['chores'] as List).cast<Map>()) {
    (wantChores[c['name'] as String] ??= []).add((c['time'] as num).toDouble());
  }
  for (final n in {...chores.keys, ...wantChores.keys}) {
    final a = (chores[n] ?? [])..sort();
    final b = (wantChores[n] ?? [])..sort();
    if (a.length != b.length) {
      diff('chore $n: ${a.length} playing vs ${b.length}');
      continue;
    }
    for (var i = 0; i < a.length; i++) {
      if ((a[i] - b[i]).abs() > 1e-4) diff('chore $n at ${a[i]} vs ${b[i]}');
    }
  }
  // Agents: placement (the dump rounds to 4 decimals).
  final agents = <String, Map>{
    for (final a in (want['agents'] as List).cast<Map>())
      '${a['scene']}/${a['name']}': a,
  };
  var seen = 0;
  var worst = 0.0;
  String? worstName;
  for (final s in g.scenes.active) {
    for (final a in s.agents) {
      if (!a.alive) continue;
      final w = agents['${s.name}/${a.name}'];
      if (w == null) {
        diff('agent ${a.name} (${s.name}) not in the dump');
        continue;
      }
      seen++;
      final p = (w['position'] as List).cast<num>();
      final d = math.max(
        (a.world.$1.x - p[0]).abs(),
        math.max((a.world.$1.y - p[1]).abs(), (a.world.$1.z - p[2]).abs()),
      );
      if (d > worst) {
        worst = d;
        worstName = a.name;
      }
      if (w['hidden'] != a.hidden) diff('agent ${a.name} hidden ${a.hidden}');
    }
  }
  if (seen != agents.length) diff('agents $seen live vs ${agents.length}');
  if (worst > 1e-3) {
    diff('agent $worstName placed ${worst.toStringAsFixed(4)} off');
  }
  // The event log's last lines, without the lines only a real-time run
  // writes.
  final log = [
    for (final l in (want['log'] as List).cast<Map>())
      if (!_uiLines.contains(l['type'])) l,
  ];
  final lines = [
    for (final l in rt.log.lines)
      if (!_uiLines.contains(l['type'])) l,
  ];
  final n = math.min(20, log.length);
  for (var i = 1; i <= n; i++) {
    if (i > lines.length) break;
    final a = lines[lines.length - i], b = log[log.length - i];
    if (a['type'] != b['type'] ||
        ((a['t'] as num) - (b['t'] as num)).abs() > 1e-6) {
      diff('log[-$i] ${a['type']} at ${a['t']} vs ${b['type']} at ${b['t']}');
      break;
    }
  }
  return out;
}

Future<void> main(List<String> args) async {
  final pos = args.where((a) => !a.startsWith('--')).toList();
  if (pos.length < 2) {
    stderr.writeln('usage: route_check <route.jsonl> <dump dir>...');
    exit(2);
  }
  final replay = InputReplay.file(pos.first);
  final slice = _opt(args, 'slice') ?? mcsmPath('converted/s1/slices/ep101');
  final dumps = [
    for (final d in pos.skip(1))
      (
        d,
        jsonDecode(File('$d/state.json').readAsStringSync())
            as Map<String, Object?>,
      ),
  ]..sort((a, b) => (a.$2['frame'] as int).compareTo(b.$2['frame'] as int));
  late final GameSession g;
  // As the player's real-time sim opens it (SimHost.open).
  g = GameSession(
    slice,
    time: () => replay.seed + g.clock.floor(),
    store: UserStore(replay.start!['store']! as String, writable: false),
    dt: 1 / 60,
    log: (_) {},
    // --preload: the real-time player's worker-isolate preloading.
    preload: args.contains('--preload'),
  );
  replay.bootWindow(g);
  _boot(g, replay.start!);
  // --track=<agent>:<file>: the agent's world position each frame.
  final track = switch (_opt(args, 'track')?.split(':')) {
    [final a, final f] => (a, File(f).openWrite()),
    _ => null,
  };
  final wall = Stopwatch()..start();
  var bad = 0;
  for (final (dir, want) in dumps) {
    final frame = want['frame'] as int;
    while (g.frame < frame) {
      final dt = replay.beforeTick(g);
      if (dt == null) break;
      g.tick(dt);
      if (track != null) {
        final a = g.scenes.findAgent(track.$1);
        final p = a?.world.$1;
        track.$2.writeln(
          '${g.runtime.time.toStringAsFixed(4)} '
          '${p == null ? '-' : '${p.x.toStringAsFixed(4)} ${p.y.toStringAsFixed(4)} ${p.z.toStringAsFixed(4)}'}',
        );
      }
      if (g.frame % 6000 == 0) {
        stderr.writeln(
          't=${g.runtime.time.toStringAsFixed(1)} '
          '(${(wall.elapsedMilliseconds / 1000).toStringAsFixed(0)} s)',
        );
      }
    }
    final d = g.frame == frame
        ? _compare(g, want)
        : ['the route ended at frame ${g.frame}, before $frame'];
    if (d.isNotEmpty) bad++;
    stdout.writeln(
      '${dir.split('/').last} frame $frame t ${g.runtime.time.toStringAsFixed(3)}: '
      '${d.isEmpty ? 'same' : 'DIFFERS\n  ${d.join('\n  ')}'}',
    );
  }
  await track?.$2.close();
  // --events=<file>: the replay's event log (to diff with the run's).
  if (_opt(args, 'events') case final p?) {
    File(p).writeAsStringSync(g.runtime.log.toJsonLines());
  }
  exit(bad == 0 ? 0 : 1);
}
