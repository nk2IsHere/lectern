// Headless route bench (perf): replays a recorded route (`route.jsonl`, a
// run's or a dump's) from its start and times the GameSession.onPhase
// sections per frame inside a game-time window, like tool/bench.dart does
// for the golden route.
//
//   dart run tool/route_bench.dart <route.jsonl> [--from=<s>] [--until=<s>]
//       [--fingerprint=<file>] [--slice=<dir>]
//
// `seed` instead of a route boots the slice's seed scene as a capture does
// (seed 0, focused, 1/60 s frames, no input), e.g. the treehouse opening:
// `seed --slice=$MCSM_DATA/converted/s1/slices/adv_forestTreehouse --until=40`.
//
// --fingerprint writes, per frame, a hash of every agent's chore output
// (pose, absolute pose, properties, movers: exact bits) plus each runtime
// event-log line and, every 5 s of game time, every live agent's world
// transform: two builds' files are equal iff the chore outputs, the event
// log and the agents' placement are bit-identical along the route.
// --mirror=<n> (perf plan C2) feeds each frame's FrameSnapshot into a
// GameView (a replica log, as across isolates) and checks it against the
// game every n frames (mirrorDiff), exiting 1 at the first difference.
// BENCH_FRAMES=<path> writes one {"t": …} line per frame, so
// tools/profiler can attach (dart --observe) and window on game time.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart';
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

class _Hash {
  int h = 0xcbf29ce484222325;
  final _bd = ByteData(8);
  void i(int v) => h = (h ^ v) * 0x100000001b3;
  void d(double v) {
    _bd.setFloat64(0, v);
    i(_bd.getInt64(0));
  }

  void s(String v) {
    for (final c in v.codeUnits) {
      i(c);
    }
    i(-1);
  }

  void j(JointValue? v) {
    if (v == null) return i(7);
    final q = v.rotation, t = v.translation;
    d(q.x);
    d(q.y);
    d(q.z);
    d(q.w);
    d(t.x);
    d(t.y);
    d(t.z);
  }

  void o(Object? v) => s('$v');
}

String _states(Map<String, AgentState> states) {
  final h = _Hash();
  for (final MapEntry(:key, :value) in states.entries) {
    h.s(key);
    for (final MapEntry(:key, :value) in value.pose.entries) {
      h.s(key);
      h.j(value);
    }
    for (final MapEntry(:key, :value) in value.absolutePose.entries) {
      h.s(key);
      h.j(value);
    }
    for (final MapEntry(:key, :value) in value.properties.entries) {
      h.s(key);
      h.o(value);
    }
    for (final MapEntry(:key, :value) in value.transientProperties.entries) {
      h.s(key);
      h.o(value);
    }
    h.j(value.mover);
    h.d(value.moverWeight);
    h.j(value.moverAdditive);
    h.j(value.relative);
    h.d(value.relativeWeight);
    h.j(value.moverTransient);
    h.d(value.moverTransientWeight);
    h.j(value.moverTransientAdditive);
  }
  return h.h.toRadixString(16);
}

Future<void> main(List<String> args) async {
  final routePath = args.firstWhere((a) => !a.startsWith('--'));
  final from = double.parse(_opt(args, 'from') ?? '0');
  final until = double.parse(_opt(args, 'until') ?? '1e9');
  final replay = routePath == 'seed' ? null : InputReplay.file(routePath);
  final slice = _opt(args, 'slice') ?? mcsmPath('converted/s1/slices/ep101');
  final fp = switch (_opt(args, 'fingerprint')) {
    final String p => File(p).openWrite(),
    _ => null,
  };
  late final GameSession g;
  g = GameSession(
    slice,
    time: replay == null ? () => 0 : () => replay.seed + g.clock.floor(),
    store: replay == null
        ? null
        : UserStore(replay.start!['store']! as String, writable: false),
    dt: replay == null ? 1 / 60 : 1 / 30,
    log: (m) => fp?.writeln('LOG ${g.runtime.time.toStringAsFixed(3)} $m'),
  );
  if (fp != null) {
    g.runtime.log.listen((l) => fp.writeln('EV ${jsonEncode(l)}'));
  }
  if (replay == null) {
    g
      ..boot()
      ..focused = true;
  } else {
    _boot(g, replay.start!);
  }
  final mirrorEvery = int.tryParse(_opt(args, 'mirror') ?? '');
  FrameExtractor? extractor;
  GameView? view;
  if (mirrorEvery != null) {
    extractor = FrameExtractor(g);
    view = GameView(SliceIndex(g.slice.root))
      ..onInput = (op) => applyInput(g, [op]);
  }
  var mirrorChecks = 0;
  final frames = <(double, Map<String, double>)>[];
  final sink = switch (Platform.environment['BENCH_FRAMES']) {
    final String p => File(p).openWrite(),
    _ => null,
  };
  final sw = Stopwatch()..start();
  var cur = <String, double>{};
  String? phase;
  var mark = 0;
  void close() {
    final now = sw.elapsedMicroseconds;
    if (phase case final p?) {
      cur['g.$p'] = (cur['g.$p'] ?? 0) + (now - mark) / 1000;
    }
    mark = now;
  }

  g.onPhase = (p) {
    close();
    phase = p;
  };
  g.onFrameTime = qteProbe(g);
  var nextPlace = 0.0;
  final wall = Stopwatch()..start();
  var n = 0;
  while (g.sliceEnded == null && g.runtime.time < until) {
    final dt = replay == null ? 1 / 60 : replay.beforeTick(g);
    if (dt == null) break;
    cur = {};
    final t0 = sw.elapsedMicroseconds;
    mark = t0;
    phase = null;
    g.tick(dt);
    close();
    cur['game.total'] = (sw.elapsedMicroseconds - t0) / 1000;
    if (view != null) {
      final m0 = sw.elapsedMicroseconds;
      final snap = extractor!.extract();
      final m1 = sw.elapsedMicroseconds;
      view.apply(snap);
      view.applyDraw(extractor.extractDraw(DrawRequest(g.slice.sceneName, {})));
      cur['mirror.extract'] = (m1 - m0) / 1000;
      cur['mirror.apply'] = (sw.elapsedMicroseconds - m1) / 1000;
      if (n % mirrorEvery! == 0) {
        mirrorChecks++;
        final d = mirrorDiff(g, view);
        if (view.runtime.log.lines.length != g.runtime.log.lines.length) {
          d.add(
            'log ${view.runtime.log.lines.length} vs '
            '${g.runtime.log.lines.length}',
          );
        }
        if (d.isNotEmpty) {
          stderr.writeln('mirror differs at t=${g.runtime.time}: $d');
          exit(1);
        }
      }
    }
    final t = g.runtime.time;
    if (t >= from) frames.add((t, cur));
    if (_trace.isNotEmpty && t >= from) _traceFrame(g, t);
    if (_traceQte) _traceScales(g, t);
    sink?.writeln('{"t": $t}');
    if (fp != null) {
      fp.writeln(
        'F ${g.frame} ${t.toStringAsFixed(4)} '
        '${_states(g.runtime.states)}',
      );
      if (t >= nextPlace) {
        nextPlace += 5;
        final h = _Hash();
        for (final s in g.scenes.active) {
          for (final a in s.agents) {
            if (!a.alive) continue;
            h.s(a.name);
            h.i(a.hidden ? 1 : 0);
            final (p, q) = a.world;
            h.d(p.x);
            h.d(p.y);
            h.d(p.z);
            h.d(q.x);
            h.d(q.y);
            h.d(q.z);
            h.d(q.w);
            if (_agentLines) {
              fp.writeln(
                'A ${t.toStringAsFixed(4)} ${s.name} ${a.name} '
                '${a.hidden ? 1 : 0} ${[p.x, p.y, p.z].map((v) => v.toStringAsFixed(3)).join(' ')}',
              );
            }
          }
        }
        fp.writeln(
          'W ${t.toStringAsFixed(4)} ${h.h.toRadixString(16)} '
          'chores ${g.runtime.engine.playing.length}',
        );
      }
    }
    if (++n % 300 == 0) {
      await sink?.flush();
      stderr.writeln(
        't=${t.toStringAsFixed(1)} '
        '(${(wall.elapsedMilliseconds / 1000).toStringAsFixed(0)} s)',
      );
    }
  }
  await sink?.close();
  await fp?.close();
  stdout.writeln(
    '== route $routePath'
    ' t ${from.toStringAsFixed(1)}–${g.runtime.time.toStringAsFixed(1)}:'
    ' ${frames.length} frames, chores ${g.runtime.engine.playing.length},'
    ' states ${g.runtime.states.length}'
    '${view == null ? '' : ', mirror checks $mirrorChecks: no difference'}',
  );
  final keys = {for (final (_, f) in frames) ...f.keys}.toList()..sort();
  final chores = [
    for (final (_, f) in frames)
      (f['g.controllers'] ?? 0) + (f['g.chores'] ?? 0) + (f['g.apply'] ?? 0),
  ];
  for (final (k, v) in [
    for (final k in keys) (k, [for (final (_, f) in frames) f[k] ?? 0.0]),
    ('group.chores', chores),
  ]) {
    v.sort();
    if (v.isEmpty) continue;
    double q(double p) => v[((v.length - 1) * p).round()];
    stdout.writeln(
      '${k.padRight(18)} p50 ${q(.5).toStringAsFixed(2).padLeft(7)}'
      '  p90 ${q(.9).toStringAsFixed(2).padLeft(7)}'
      '  p95 ${q(.95).toStringAsFixed(2).padLeft(7)}'
      '  max ${v.last.toStringAsFixed(2).padLeft(8)}',
    );
  }
}

/// `MCSM_TRACE_QTE=1`: prints each `GetFrameTime` call QuickTimeEvent.lua's
/// PlayerSucks makes (a QTE prompt's start or a timed-button check: the
/// frame's dt against its 0.034 s test, the caller's line, the scene) and
/// every change of a scene's time scale.
final _traceQte = Platform.environment['MCSM_TRACE_QTE'] == '1';

final _scales = <String, double>{};
void _traceScales(GameSession g, double t) {
  final seen = <String>{};
  for (final s in g.scenes.active) {
    seen.add(s.name);
    final was = _scales[s.name] ?? 1;
    if (s.timeScale != was) {
      stdout.writeln(
        'SCALE t=${t.toStringAsFixed(3)} ${s.name} '
        '${s.timeScale.toStringAsFixed(4)}',
      );
    }
    _scales[s.name] = s.timeScale;
  }
  for (final n in [..._scales.keys]) {
    if (seen.contains(n)) continue;
    if (_scales[n] != 1) {
      stdout.writeln(
        'SCALE t=${t.toStringAsFixed(3)} $n closed at '
        '${_scales[n]!.toStringAsFixed(4)}',
      );
    }
    _scales.remove(n);
  }
}

/// `MCSM_FP_AGENTS=1`: the fingerprint's 5 s placement lines also list every
/// live agent's world position (which agents a difference is in).
final _agentLines = Platform.environment['MCSM_FP_AGENTS'] == '1';

/// `MCSM_TRACE=<agent>,<agent>…`: from --from on, prints each frame's game
/// time, the times of the playing chores whose names contain
/// `MCSM_TRACE_CHORE` (default `cs_`) and the listed agents' world transforms.
final _trace = [
  for (final a in (Platform.environment['MCSM_TRACE'] ?? '').split(','))
    if (a.isNotEmpty) a,
];
final _traceChore = Platform.environment['MCSM_TRACE_CHORE'] ?? 'cs_';

void _traceFrame(GameSession g, double t) {
  final b = StringBuffer('T ${t.toStringAsFixed(4)}');
  for (final c in g.runtime.engine.playing) {
    if (c.data.name.contains(_traceChore)) {
      b.write(' [${c.data.name} ${c.controller.time.toStringAsFixed(4)}]');
    }
  }
  String f(double v) => v.toStringAsFixed(4);
  for (final s in g.scenes.active) {
    for (final a in s.agents) {
      if (!a.alive || !_trace.contains(a.name)) continue;
      final (p, q) = a.world;
      b.write(
        ' ${a.name} t(${f(p.x)} ${f(p.y)} ${f(p.z)}) '
        'q(${f(q.x)} ${f(q.y)} ${f(q.z)} ${f(q.w)})',
      );
    }
  }
  stdout.writeln(b);
}
