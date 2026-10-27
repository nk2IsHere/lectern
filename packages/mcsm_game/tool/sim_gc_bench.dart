// Headless model of the player's sim isolate for GC work (perf): replays a
// route with the game on a spawned isolate that sends each frame's
// FrameSnapshot and DrawFrame to the main isolate, which applies them to a
// GameView, as IsolateSim and the player's replica do (without the look and
// the paint). Run under `dart --verbose_gc` (or `--observe` with
// tools/profiler) to see the snapshot's share of allocation and survival.
//
//   dart run tool/sim_gc_bench.dart <route.jsonl> [--from=<s>] [--until=<s>]
//       [--slice=<dir>] [--inline] [--stats]
//
// --inline keeps the game on the main isolate (no copy); --stats prints the
// snapshot's average contents per frame.
import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show SliceIndex;
import 'package:mcsm_paths/mcsm_paths.dart';

String? _opt(List<String> args, String name) {
  for (final a in args) {
    if (a.startsWith('--$name=')) return a.substring(name.length + 3);
  }
  return null;
}

void _boot(GameSession g, Map<String, Object?> start) {
  final set = g.slice.episodeSet ?? 'Minecraft101';
  switch (start['kind']) {
    case 'continue':
      g.bootContinue(set, save: start['save'] as String?);
    case 'debug':
      g.bootDebugEntry(
        set,
        start['script']! as String,
        start['command'] as String?,
      );
    default:
      g.boot();
  }
}

final _stats = <String, double>{};
void _add(String k, num v) => _stats[k] = (_stats[k] ?? 0) + v;

void _measure(FrameSnapshot s) {
  _add('frames', 1);
  _add('states', s.states.length);
  final maps = <Object>{};
  for (final st in s.states.values) {
    if (maps.add(st.pose)) _add('pose joints', st.pose.length);
    if (maps.add(st.absolutePose)) _add('pose joints', st.absolutePose.length);
    _add('state props', st.properties.length + st.transientProperties.length);
  }
  for (final m in [...s.world.poses.values, ...s.world.absolutePoses.values]) {
    if (m != null && maps.add(m)) _add('world-only pose joints', m.length);
  }
  _add('world poses', s.world.poses.length + s.world.absolutePoses.length);
  _add('anchors', s.world.anchors.length);
  _add('locations', s.world.locations.length);
  _add('prop sets', s.props.sets.length);
  for (final c in s.props.sets) {
    _add('prop keys', c.keys.length);
  }
  _add('log lines', s.logTail?.length ?? 0);
  _add('scenes', s.scenes.length);
  if (s.stateOrder != null) _add('state order sent', 1);
}

typedef _Job = (SendPort, String, double, double, bool, String?);

Future<void> _sim(_Job job) async {
  final (out, routePath, from, until, stats, sliceArg) = job;
  final replay = InputReplay.file(routePath);
  final slice = sliceArg ?? mcsmPath('converted/s1/slices/ep101');
  late final GameSession g;
  g = GameSession(
    slice,
    time: () => replay.seed + g.clock.floor(),
    // A debug-menu start (the scene bench's routes) records no store.
    store: switch (replay.start?['store']) {
      final String store => UserStore(store, writable: false),
      _ => null,
    },
    dt: 1 / 30,
  );
  replay.bootWindow(g);
  _boot(g, replay.start!);
  final extractor = FrameExtractor(g);
  final acks = ReceivePort();
  out.send(('root', g.slice.root, acks.sendPort));
  final it = StreamIterator(acks);
  var n = 0, started = false;
  final wall = Stopwatch()..start();
  while (g.sliceEnded == null && g.runtime.time < until) {
    final dt = replay.beforeTick(g);
    if (dt == null) break;
    g.tick(dt);
    final snap = extractor.extract();
    final draw = extractor.extractDraw(DrawRequest(g.slice.sceneName, {}));
    final measuring = g.runtime.time >= from;
    if (measuring && !started) {
      started = true;
      stdout.writeln('MEASURE-START');
    }
    if (stats && measuring) _measure(snap);
    out.send(('frame', snap, draw, measuring));
    // One frame in flight, as the player's pipeline; the view's release of
    // the frame it applied comes back with its acknowledgement.
    if (n++ > 0) {
      await it.moveNext();
      if (it.current case final int frame) g.onPoseRelease?.call(frame);
    }
  }
  stdout.writeln('MEASURE-END');
  if (stats) {
    final f = _stats['frames'] ?? 1;
    for (final MapEntry(:key, :value) in _stats.entries) {
      stdout.writeln('${key.padRight(24)} ${(value / f).toStringAsFixed(1)}');
    }
  }
  stdout.writeln(
    'sim: $n frames to t=${g.runtime.time.toStringAsFixed(1)} in '
    '${wall.elapsedMilliseconds} ms',
  );
  out.send(('done',));
}

Future<void> main(List<String> args) async {
  final route = args.firstWhere((a) => !a.startsWith('--'));
  final from = double.parse(_opt(args, 'from') ?? '0');
  final until = double.parse(_opt(args, 'until') ?? '1e9');
  final stats = args.contains('--stats');
  final port = ReceivePort();
  final job = (port.sendPort, route, from, until, stats, _opt(args, 'slice'));
  if (args.contains('--inline')) {
    unawaited(_sim(job));
  } else {
    // The sim isolate's failure ends the run (instead of waiting forever).
    final errors = RawReceivePort((Object? e) {
      stderr.writeln('sim isolate failed: $e');
      exit(1);
    });
    await Isolate.spawn(
      _sim,
      job,
      debugName: 'mcsm sim',
      onError: errors.sendPort,
    );
  }
  GameView? view;
  SendPort? ack;
  final sw = Stopwatch()..start();
  var applyUs = 0, frames = 0;
  await for (final m in port) {
    switch (m) {
      case ('root', final String root, final SendPort a):
        view = GameView(SliceIndex(root));
        ack = a;
      case ('frame', final FrameSnapshot s, final DrawFrame d, final bool on):
        final t0 = sw.elapsedMicroseconds;
        view!
          ..apply(s)
          ..applyDraw(d);
        if (on) {
          applyUs += sw.elapsedMicroseconds - t0;
          frames++;
        }
        ack!.send(s.frame);
      case ('done',):
        port.close();
    }
  }
  stdout.writeln(
    'view: $frames frames, apply ${(applyUs / frames / 1000).toStringAsFixed(3)} ms/frame, '
    'states ${view?.runtime.states.length}',
  );
  // Done: exit explicitly, so worker isolates, pools or open ports (the
  // preloader's job pool, a VM service) can't keep the process alive.
  await stdout.flush();
  exit(0);
}
