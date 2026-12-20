// Headless route bench: times and fingerprints a recorded route (usage: --help).
import 'dart:async';
import 'dart:convert';
import 'dart:developer';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_jobs/prismarine_jobs.dart' show processFootprint;
import 'src/build_mods.dart';

const _usage = r'''
Headless route bench: replays a recorded route (`route.jsonl`, a
run's or a dump's) from its start and times the GameSession.onPhase
sections per frame inside a game-time window, like tool/bench.dart does
for the golden route.

  dart run tool/route_bench.dart <route.jsonl> [--from=<s>] [--until=<s>]
      [--fingerprint=<file>] [--slice=<dir>] [--preload] [--all-props]
      [--realtime] [--snapshot=<file>] [--clock=<file>] [--mem] [--hold=<s>]

--realtime paces the frames to game time on the wall clock and lets the
event loop run between them, as the player does: with --preload, the
worker isolates' prefetches then land as they would in real time (without
it, a replay runs many times faster than real time and never yields, so
nothing prefetched lands and every load is synchronous).

`seed` instead of a route boots the slice's seed scene as a capture does
(time() seed fixedTimeSeed or --seed=<n>, as the capture's own --seed,
focused, 1/60 s frames, no input), e.g. the treehouse opening:
`seed --slice=$MCSM_DATA/converted/s1/slices/adv_forestTreehouse --until=40`.

--fingerprint writes, per frame, a hash of every agent's chore output
(pose, absolute pose, properties, movers: exact bits) plus each runtime
event-log line and, every 5 s of game time, every live agent's world
transform: two builds' files are equal iff the chore outputs, the event
log and the agents' placement are bit-identical along the route.
--mirror=<n> feeds each frame's FrameSnapshot into a
GameView over the sim's frame store (a replica log, as across isolates)
and checks it against the game every n frames (mirrorDiff), exiting 1 at
the first difference; --mirror-from=<s> starts the replica at that game
time with the whole state, and --mirror-sets=<k> compares the property
sets only at every k-th check (each check by default), which is most of a
check's time; mirror.versions times the player's per-frame
version check (every property agent's set and deepVersion on the
replica). --ecs-check with --mirror feeds a replica every record of the
store's anchors, poses, chore states and camera instead and compares each
frame's slot of the store with it (SimStoreCheck), exiting 1 at the first
difference.
--mem prints a `MEM` line each second of the wall clock with the game time,
the process's resident memory and its footprint in MB. --hold=<s> keeps
the event loop running for that long after the last frame, such as for the
preload pool's workers to end after their idle time.
BENCH_FRAMES=<path> writes one {"t": …} line per frame, so
tools/profiler can attach (dart --observe) and window on game time;
MCSM_BENCH_TAGS=1 runs each game phase under a UserTag of its name, so a
profile's samples can be split by phase.
''';

String? _opt(List<String> args, String name) {
  for (final a in args) {
    if (a.startsWith('--$name=')) return a.substring(name.length + 3);
  }
  return null;
}

/// The player's bootRun (apps/mcsm_player debug/saves.dart).
void _boot(GameSession g, Map<String, Object?> start) {
  final set = g.bootEpisodeSet;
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
  // Every NaN hashes as one value. A NaN's sign differs by CPU and by the
  // Dart VM's tier. The engine reads only NaN-ness.
  void d(double v) {
    if (v.isNaN) return i(0x7ff8000000000000);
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
  registerBuildMods();
  if (args.contains('--help') || args.contains('-h')) {
    stdout.write(_usage);
    exit(0);
  }
  final routePath = args.firstWhere((a) => !a.startsWith('--'));
  final from = double.parse(_opt(args, 'from') ?? '0');
  final until = double.parse(_opt(args, 'until') ?? '1e9');
  final replay = routePath == 'seed' ? null : InputReplay.file(routePath);
  final slice = _opt(args, 'slice') ?? convertedSlice('ep101_male');
  final fp = switch (_opt(args, 'fingerprint')) {
    final String p => File(p).openWrite(),
    _ => null,
  };
  late final GameSession g;
  g = GameSession(
    slice,
    time: replay == null ? null : () => replay.seed + g.clock.floor(),
    timeSeed: replay == null
        ? int.parse(_opt(args, 'seed') ?? '$fixedTimeSeed')
        : null,
    // A debug-menu start (the scene bench's routes) records no store.
    store: switch (replay?.start?['store']) {
      final String store => UserStore(store, writable: false),
      _ => null,
    },
    dt: replay == null ? 1 / 60 : 1 / 30,
    log: (m) => fp?.writeln('LOG ${g.runtime.time.toStringAsFixed(3)} $m'),
    // --preload: the real-time player's worker-isolate preloading (its
    // scene preloads keep the next scenes open, as in real time).
    preload: args.contains('--preload'),
    poseWorkers: GameSession.poseWorkersOfEnvironment(),
  );
  // With `MCSM_VALUE_SWEEP=1` each run of the value mix with a pool ready
  // mixes on the sim's isolate and on the workers, and the end prints both
  // times by the run's agents.
  final sweep = Platform.environment['MCSM_VALUE_SWEEP'] == '1'
      ? ValueSweep()
      : null;
  g.runtime.engine.poses.valueSweep = sweep;
  // With `MCSM_RUN_TIMES=1` the pose store times its runs by kind inside the
  // window, and the end prints them. `MCSM_PAR_<kind>=<n>` sets the least
  // work of a kind's run that goes to the workers.
  final runTimes = Platform.environment['MCSM_RUN_TIMES'] == '1';
  final env = Platform.environment, poses = g.runtime.engine.poses;
  poses
    ..parallelClocks =
        int.tryParse(env['MCSM_PAR_CLOCKS'] ?? '') ?? poses.parallelClocks
    ..parallelRouting =
        int.tryParse(env['MCSM_PAR_ROUTING'] ?? '') ?? poses.parallelRouting
    ..parallelValueRows =
        int.tryParse(env['MCSM_PAR_VALUES'] ?? '') ?? poses.parallelValueRows
    ..parallelOps =
        int.tryParse(env['MCSM_PAR_OPS'] ?? '') ?? poses.parallelOps;
  // With `MCSM_ROUTE_CHECK=1` the poses pass walks every agent in each frame
  // and compares its records with those that the routing would have kept.
  final routeCheck = Platform.environment['MCSM_ROUTE_CHECK'] == '1';
  g.runtime.engine.routeCheck = routeCheck;
  // --snapshot=<file>: the replay starts from that snapshot of the route
  // (its fingerprint from there is the straight replay's from that frame on).
  final snap = switch (_opt(args, 'snapshot')) {
    final String p =>
      GameSnapshot.open(p) ?? (throw ArgumentError('$p: not a snapshot')),
    _ => null,
  };
  if (snap != null) {
    if (replay == null || replay.hashAt(snap.frames) != snap.routeHash) {
      throw ArgumentError('${snap.path} is not a snapshot of this route');
    }
    final sw = Stopwatch()..start();
    g.readSnapshot(gameSnapRegistry(), snap.body());
    replay.skipTo(snap.frames);
    stderr.writeln(
      'snapshot t ${snap.time.toStringAsFixed(3)} read in '
      '${sw.elapsedMilliseconds} ms',
    );
  }
  if (fp != null) {
    g.runtime.log.listen((l) => fp.writeln('EV ${jsonEncode(l)}'));
  }
  if (snap != null) {
    // Restored: no boot.
  } else if (replay == null) {
    g
      ..boot()
      ..controls.focused = true;
  } else {
    replay.bootWindow(g);
    _boot(g, replay.start!);
  }
  final allProps = args.contains('--all-props');
  final mirrorEvery = int.tryParse(_opt(args, 'mirror') ?? '');
  final mirrorFrom = double.tryParse(_opt(args, 'mirror-from') ?? '') ?? 0;
  final mirrorSets = int.tryParse(_opt(args, 'mirror-sets') ?? '') ?? 1;
  FrameExtractor? extractor;
  GameView? view;
  if (mirrorEvery != null) {
    final records = args.contains('--ecs-check');
    // The events go through the ring, as to a player on another isolate.
    final x = extractor = FrameExtractor(
      g,
      records: records ? true : null,
      eventRing: true,
    );
    view = GameView(
      SliceIndex(g.slice.root),
      store: records || x.simStore == null ? null : SimStoreReader(),
    )..onInput = (op) => applyInput(g, [op]);
  }
  var mirrorChecks = 0;
  final events = EventRingReader();
  final ecs = view != null && args.contains('--ecs-check')
      ? SimStoreCheck(SimStoreReader())
      : null;
  // With --ext-hash=<file> and the mirror, the file gets a hash of each
  // extension's part of each frame, the UI mod's screen deltas among them.
  // Two builds' files compare.
  final extHash = switch (_opt(args, 'ext-hash')) {
    final String p => File(p).openWrite(),
    _ => null,
  };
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

  final tags = <String, UserTag>{};
  g.onPhase = (p) {
    close();
    phase = p;
    if (Platform.environment['MCSM_BENCH_TAGS'] == '1') {
      (tags[p] ??= UserTag(p)).makeCurrent();
    }
  };
  g.onFrameTime = qteProbe(g);
  // The slice's lazy loads, as the player's profiler records them (inside
  // the phase that asked).
  g.slice.onLoad = (kind, name, ms) {
    cur['load.$kind'] = (cur['load.$kind'] ?? 0) + ms;
    if (_perFrameLoads && ms >= _loadMin) {
      stdout.writeln(
        'LOAD ${g.runtime.time.toStringAsFixed(4)} $kind $name '
        '${ms.toStringAsFixed(1)}',
      );
    }
  };
  // The preload pool's jobs, as the player's profiler records them.
  g.onJobStats = (st) {
    final w = 'job.wait.${st.priority.name}';
    cur[w] = (cur[w] ?? 0) + st.waitMs;
    cur['job.run'] = (cur['job.run'] ?? 0) + st.runMs;
    if (_perFrameLoads) {
      stdout.writeln(
        'JOB ${g.runtime.time.toStringAsFixed(4)} ${st.priority.name} '
        '${st.label} wait ${st.waitMs.toStringAsFixed(1)} run '
        '${st.runMs.toStringAsFixed(1)}',
      );
    }
  };
  // The placement lines every 5 s, on the straight replay's grid.
  var nextPlace = snap == null ? 0.0 : ((g.runtime.time / 5).floor() + 1) * 5.0;
  final wall = Stopwatch()..start();
  final mem = args.contains('--mem')
      ? Timer.periodic(const Duration(seconds: 1), (_) {
          stdout.writeln(
            'MEM ${(wall.elapsedMilliseconds / 1000).toStringAsFixed(1)} '
            '${g.runtime.time.toStringAsFixed(2)} '
            'rss=${ProcessInfo.currentRss >> 20} '
            'footprint=${(processFootprint() ?? 0) >> 20}',
          );
        })
      : null;
  final realtime = args.contains('--realtime');
  // --clock=<file>: each tick's game time, a line each (a profile's window,
  // tools/profiler/bin/profile.dart).
  final clock = switch (_opt(args, 'clock')) {
    final f? => File(f).openSync(mode: FileMode.append),
    null => null,
  };
  double? paceFrom;
  var n = 0;
  while (g.sliceEnded == null && g.runtime.time < until) {
    if (realtime) {
      // Game time since the first frame against the wall clock.
      final game = g.runtime.time - (paceFrom ??= g.runtime.time);
      final ahead = (game * 1e6).round() - wall.elapsedMicroseconds;
      await Future<void>.delayed(Duration(microseconds: ahead > 0 ? ahead : 0));
    }
    final dt = replay == null ? 1 / 60 : replay.beforeTick(g);
    if (dt == null) break;
    if (_pauseAt case final p? when g.runtime.time >= p) {
      _pauseAt = null;
      await Future<void>.delayed(const Duration(seconds: 8));
      paceFrom = null;
      wall.reset();
    }
    // --all-props: every agent of every scene gets a property view, as the
    // real-time player's extraction gives them (the world then scans them
    // all each frame).
    if (allProps) {
      for (final sc in g.scenes.scenes) {
        for (final a in sc.agents) {
          g.runtime.properties(a.name, entry: a.data);
        }
      }
    }
    // A pool of pose workers that starts, at the boot or after its tables
    // grew, is waited for: a replay that never yields would mix on this
    // isolate alone.
    if (g.runtime.engine.poses.starting case final f?) await f;
    // In real time the tick waits for its scene adds' reads on the workers,
    // at most 3 s, as the player's sim does (SimHost.loadsBeforeTick).
    if (g.loadsBeforeTick case final w? when realtime) {
      final a = sw.elapsedMicroseconds;
      await w.timeout(const Duration(seconds: 3), onTimeout: () {});
      cur['load.adds'] = (sw.elapsedMicroseconds - a) / 1000;
    }
    final t0 = sw.elapsedMicroseconds;
    mark = t0;
    phase = null;
    g.tick(dt);
    close();
    clock
      ?..writeStringSync('{"t":${g.runtime.time}}\n')
      ..flushSync();
    cur['game.total'] = (sw.elapsedMicroseconds - t0) / 1000;
    if (view != null && g.runtime.time >= mirrorFrom) {
      final m0 = sw.elapsedMicroseconds;
      final parts = <(String, double)>[];
      final snap = extractor!.extract(timings: parts);
      final m1 = sw.elapsedMicroseconds;
      // The extraction's parts with MCSM_EXTRACT_PARTS=1.
      for (final (k, v) in parts) {
        cur[k] = v;
      }
      final x = snap.extensions;
      if (extHash != null && x != null) {
        for (final id in x.keys.toList()..sort()) {
          var h = 0x811c9dc5;
          for (final b in x[id]!) {
            h = ((h ^ b) * 0x01000193) & 0xFFFFFFFF;
          }
          extHash.writeln('${g.runtime.time.toStringAsFixed(4)} $id $h');
        }
      }
      events.fill(snap);
      ecs?.store.apply(snap.store);
      view.apply(snap);
      view.applyDraw(extractor.extractDraw(DrawRequest(g.slice.sceneName, {})));
      if (ecs != null) {
        // The slot arrives as a port message.
        final r = ecs.store;
        for (var k = 0; k < 100 && r.reader?.frame != snap.storeFrame; k++) {
          await Future<void>.delayed(Duration.zero);
        }
        if (ecs.check(view, snap.storeFrame) case final d?) {
          stderr.writeln('$d at t=${g.runtime.time}');
          exit(1);
        }
      }
      cur['mirror.extract'] = (m1 - m0) / 1000;
      final m2 = sw.elapsedMicroseconds;
      cur['mirror.apply'] = (m2 - m1) / 1000;
      // The player's per-frame change check: every property agent's
      // version, as the binding's versionOf reads it.
      for (final a in view.propertyAgents) {
        view.runtime.agentSet(a).deepVersion;
      }
      cur['mirror.versions'] = (sw.elapsedMicroseconds - m2) / 1000;
      if (n % mirrorEvery! == 0) {
        final d = mirrorDiff(g, view, stores: mirrorChecks % mirrorSets == 0);
        mirrorChecks++;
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
    if (runTimes && t >= from) poses.runTimes ??= RunTimes();
    if (_perFrame && t >= from) {
      stdout.writeln(
        'PF ${t.toStringAsFixed(4)} '
        '${[for (final MapEntry(:key, :value) in cur.entries)
          if (value >= 0.5) '$key=${value.toStringAsFixed(1)}'].join(' ')}',
      );
    }
    // The jobs that end before the next tick count in its frame.
    cur = {};
    if (_trace.isNotEmpty && t >= from) _traceFrame(g, t);
    if (_traceQte) _traceScales(g, t);
    if (_traceLook && t >= from) _traceLookInputs(g, t);
    if (_traceProps != null && t >= from) _tracePropChanges(g);
    sink?.writeln('{"t": $t}');
    // Inside the window each line goes out at once, so a profile's windows
    // (tools/profiler) start and end on the frame, not 300 frames late.
    if (t >= from) await sink?.flush();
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
  await extHash?.close();
  if (_traceLook) _lookSummary();
  sweep?.summary().forEach(stdout.writeln);
  poses.runTimes?.summary(frames.length).forEach(stdout.writeln);
  if (routeCheck) {
    final e = g.runtime.engine;
    stdout.writeln(
      'route check: ${e.routeMismatches} differences in ${e.routeKept} '
      'kept records, ${e.routeWalked} walked (${e.routeByVersion} by the '
      'version, ${e.routeByDynamic} dynamic, ${e.routeByBinding} by a '
      'binding, ${e.routeByTree} by the chores, ${e.routeByPatch} by a '
      'patch, ${e.routeByEmpty} empty)'
      '${e.firstRouteMismatch == null ? '' : ', the first ${e.firstRouteMismatch}'}',
    );
  }
  if (_traceProps != null) _propSummary();
  stdout.writeln(
    '== route $routePath'
    ' t ${from.toStringAsFixed(1)}–${g.runtime.time.toStringAsFixed(1)}:'
    ' ${frames.length} frames, chores ${g.runtime.engine.playing.length},'
    ' states ${g.runtime.states.length},'
    ' property agents ${g.runtime.propertyAgents.length}'
    '${view == null ? '' : ', mirror checks $mirrorChecks: no difference'}'
    '${ecs == null ? '' : '; ${ecs.census}'}'
    '${switch (extractor?.ring) {
      final r? => '; event ring: ${r.written} records, ${r.full} frames '
          'without room',
      _ => '',
    }}'
    '${switch (extractor?.simStore) {
      final s? => '; ${s.census}',
      _ => '',
    }}'
    '; poses: ${g.runtime.engine.poses.census}'
    '${switch (extractor?.poseStore) {
      final s? => ', pose blocks ${s.blocks} (${s.freeBlocks} free)',
      _ => '',
    }}',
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
      '  p99 ${q(.99).toStringAsFixed(2).padLeft(7)}'
      '  max ${v.last.toStringAsFixed(2).padLeft(8)}',
    );
  }
  if (double.tryParse(_opt(args, 'hold') ?? '') case final h?) {
    await Future<void>.delayed(Duration(milliseconds: (h * 1000).round()));
  }
  mem?.cancel();
  // Done: exit explicitly, so worker isolates, pools or open ports (the
  // preloader's job pool, a VM service) can't keep the process alive.
  await stdout.flush();
  exit(0);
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
/// time, the playing chores whose names contain `MCSM_TRACE_CHORE` (default
/// `cs_`) with their time, priority and contribution, and the listed agents'
/// world transforms. `MCSM_TRACE_JOINTS=<agent>:<joint>,<joint>…` adds a
/// `J` line per listed joint (its symbol as hex, e.g. `06c7ec4a9b429359`) of
/// that agent's evaluated pose (local rotation and translation; the
/// oracle's `private/oracle/chain.sh` logs the same locals in the exe).
final _trace = [
  for (final a in (Platform.environment['MCSM_TRACE'] ?? '').split(','))
    if (a.isNotEmpty) a,
];
final _traceChore = Platform.environment['MCSM_TRACE_CHORE'] ?? 'cs_';
final _traceJoints = switch (Platform.environment['MCSM_TRACE_JOINTS']?.split(
  ':',
)) {
  [final agent, final joints] => (agent, joints.split(',')),
  _ => null,
};

void _traceFrame(GameSession g, double t) {
  final b = StringBuffer('T ${t.toStringAsFixed(4)}');
  for (final c in g.runtime.engine.playing) {
    if (c.data.name.contains(_traceChore)) {
      b.write(
        ' [${c.data.name} ${c.controller.time.toStringAsFixed(4)}'
        ' p=${c.controller.priority}'
        ' c=${c.controller.contribution.toStringAsFixed(3)}]',
      );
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
  if (_traceJoints case (final agent, final joints)) {
    final pose = g.runtime.states[agent]?.pose;
    for (final j in joints) {
      final v = pose?[j];
      if (v == null) continue;
      final q = v.rotation, p = v.translation;
      stdout.writeln(
        'J $agent $j q(${f(q.x)} ${f(q.y)} ${f(q.z)} ${f(q.w)}) '
        't(${f(p.x)} ${f(p.y)} ${f(p.z)})',
      );
    }
  }
}

/// `BENCH_PAUSE_AT=<t>`: waits 8 s before the first tick from game time t
/// on, so a profiler polling the frames can begin its window on time.
double? _pauseAt = double.tryParse(
  Platform.environment['BENCH_PAUSE_AT'] ?? '',
);

/// `MCSM_BENCH_PERFRAME=1`: prints each frame's phases (and lazy loads,
/// `load.<kind>`) of 0.5 ms or more.
final _perFrame = Platform.environment['MCSM_BENCH_PERFRAME'] != null;

/// `MCSM_BENCH_PERFRAME=loads`: also each lazy load of 1 ms or more
/// (`MCSM_BENCH_LOAD_MIN=<ms>`), named.
final _perFrameLoads = Platform.environment['MCSM_BENCH_PERFRAME'] == 'loads';
final _loadMin =
    double.tryParse(Platform.environment['MCSM_BENCH_LOAD_MIN'] ?? '') ?? 1;

/// `MCSM_TRACE_LOOK=1`: from --from on, prints each 3D scene's frame-wide
/// look inputs (fog, the camera's exposure, the FX Color plane) whenever one
/// differs from the last frame's, as the look binding compares them.
final _traceLook = Platform.environment['MCSM_TRACE_LOOK'] == '1';
final _lookLast = <String, List<Object?>>{};
final _lookQuiet = Platform.environment['MCSM_TRACE_LOOK_QUIET'] == '1';

/// Per scene: frames each input changed (fog on, near, far, colour, camera,
/// exposure, plane) and the frames seen.
final _lookCounts = <String, List<int>>{};
void _lookSummary() {
  stdout.writeln('LOOKSUM scene frames fogOn near far color camera exp plane');
  for (final MapEntry(:key, :value) in _lookCounts.entries) {
    stdout.writeln('LOOKSUM $key ${value[7]} ${value.take(7).join(' ')}');
  }
}

void _traceLookInputs(GameSession g, double t) {
  for (final s in g.scenes.active) {
    if (s.name.toLowerCase().startsWith('ui_')) continue;
    Object? valueOf(String agent, String key) {
      final e = g.slice.agent(agent, scene: s.name);
      final v = g.runtime.properties(agent, entry: e);
      if (v.has(key)) return v[key];
      final sym = symbolOf(key);
      if (v.has(sym)) return v[sym];
      return e == null
          ? g.slice.agentValue(agent, key)
          : g.slice.agentValueOf(e, key);
    }

    final sc = SceneLook.read(g.slice, valueOf, scene: s.name);
    final cam = s.camera?.name;
    final exp = cam == null ? null : valueOf(cam, 'Exposure');
    final fx = cam == null ? null : CameraFxColor.read(valueOf, cam);
    final plane = colorPlane(sc, camera: fx);
    final now = <Object?>[
      sc.fogEnabled,
      sc.fogNear,
      sc.fogFar,
      sc.fogColor,
      cam,
      exp,
      plane,
    ];
    final was = _lookLast[s.name];
    _lookLast[s.name] = now;
    final c = _lookCounts.putIfAbsent(s.name, () => List.filled(8, 0));
    c[7]++;
    if (was == null) continue;
    for (var i = 0; i < now.length; i++) {
      if (was[i] != now[i]) c[i]++;
    }
    if (_lookQuiet) continue;
    final diff = [
      for (var i = 0; i < now.length; i++)
        if (was[i] != now[i]) '#$i ${was[i]} -> ${now[i]}',
    ];
    if (diff.isNotEmpty) {
      stdout.writeln('LOOK t=${t.toStringAsFixed(4)} ${s.name} $diff');
    }
  }
}

/// `MCSM_TRACE_PROPS=<scene substring>`: counts, per agent and key, the
/// frames a chore-driven property's value changed (the agent's state's
/// properties and transient properties), for the agents of matching scenes.
final _traceProps = Platform.environment['MCSM_TRACE_PROPS'];
final _propLast = <String, Map<Object?, String>>{};
final _propCounts = <String, int>{};
var _propFrames = 0;
void _tracePropChanges(GameSession g) {
  var any = false;
  for (final s in g.scenes.active) {
    if (!s.name.toLowerCase().contains(_traceProps!.toLowerCase())) continue;
    any = true;
    for (final a in s.agents) {
      final st = g.runtime.states[a.name];
      if (st == null) continue;
      final now = <Object?, String>{
        for (final MapEntry(:key, :value) in st.properties.entries)
          key: '$value',
        for (final MapEntry(:key, :value) in st.transientProperties.entries)
          'E:$key': '$value',
      };
      final was = _propLast[a.name];
      _propLast[a.name] = now;
      if (was == null) continue;
      for (final MapEntry(:key, :value) in now.entries) {
        if (was[key] != value) {
          final k = '${a.name} | $key';
          _propCounts[k] = (_propCounts[k] ?? 0) + 1;
        }
      }
    }
  }
  if (any) _propFrames++;
}

void _propSummary() {
  stdout.writeln('PROPSUM frames $_propFrames');
  final e = _propCounts.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  for (final x in e.take(80)) {
    stdout.writeln('PROPSUM ${x.value} ${x.key}');
  }
}
