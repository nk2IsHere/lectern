// route_times <route.jsonl> --slice=<dir> [<frame>...] [--agents=a,b] | --match=<chore,...> | --track=<agent> --from=<t> --until=<t>:
// replays a route headless (as route_check; MCSM_ROUTE_HOLD_CHOICES=<run events.jsonl> holds it at each recorded choice) and prints,
// at each frame number, the time, camera, the named agents' world transforms and the playing chores of priority >= 0 with their
// times; --match: each frame a matching chore plays, with its time; --track: an agent's world position per frame in [from, until].
// Finds a dump's moment in a newer build, whose replay drifts after choices: the chore time at the reporter's frame (old build),
// then the time that chore reaches it (new build), or an alignment of the two builds' tracks of Jesse.
import 'dart:io';
import 'package:mcsm_game/mcsm_game.dart';

String? _opt(List<String> args, String name) {
  for (final a in args) {
    if (a.startsWith('--$name=')) return a.substring(name.length + 3);
  }
  return null;
}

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

Future<void> main(List<String> args) async {
  final pos = args.where((a) => !a.startsWith('--')).toList();
  final replay = InputReplay.file(pos.first);
  final frames = [for (final f in pos.skip(1)) int.parse(f)]..sort();
  late final GameSession g;
  g = GameSession(
    _opt(args, 'slice')!,
    time: () => replay.seed + g.clock.floor(),
    // A new-game or probe route records no store: the replay keeps it in
    // memory, as route_check's does.
    store: switch (replay.start?['store']) {
      final String store => UserStore(store, writable: false),
      _ => null,
    },
    dt: 1 / 60,
    log: (_) {},
  );
  replay.bootWindow(g);
  _boot(g, replay.start!);
  // --track=<agent> --from=<t> --until=<t>: per frame, game time and the agent's world position.
  if (_opt(args, 'track') case final n?) {
    final from = double.parse(_opt(args, 'from') ?? '0');
    final until = double.parse(_opt(args, 'until') ?? '1e9');
    while (true) {
      final dt = replay.beforeTick(g);
      if (dt == null) break;
      g.tick(dt);
      final t = g.runtime.time;
      if (t > until) break;
      if (t < from) continue;
      final w = g.scenes.findAgent(n)?.world;
      stdout.writeln(
        '${g.frame} ${t.toStringAsFixed(4)} ${w == null ? '-' : '${w.$1.x.toStringAsFixed(4)} ${w.$1.y.toStringAsFixed(4)} ${w.$1.z.toStringAsFixed(4)}'} ${g.runtime.camera.current?.agent}',
      );
    }
    exit(0);
  }
  // --match=<chore substring>: each frame where it plays, game time and its time.
  if (_opt(args, 'match') case final m?) {
    while (true) {
      final dt = replay.beforeTick(g);
      if (dt == null) break;
      g.tick(dt);
      for (final c in g.runtime.engine.playing) {
        if (m.split(',').any(c.data.name.contains)) {
          stdout.writeln(
            '${g.frame} ${g.runtime.time.toStringAsFixed(5)} ${c.data.name} ${c.controller.time.toStringAsFixed(5)}',
          );
        }
      }
    }
    exit(0);
  }
  for (final frame in frames) {
    while (g.frame < frame) {
      final dt = replay.beforeTick(g);
      if (dt == null) break;
      g.tick(dt);
    }
    final rt = g.runtime;
    stdout.writeln(
      'frame ${g.frame} t ${rt.time.toStringAsFixed(4)} camera ${rt.camera.current?.agent} held ${replay.heldSeconds.toStringAsFixed(3)}',
    );
    for (final n in (_opt(args, 'agents') ?? '').split(',')) {
      if (n.isEmpty) continue;
      final a = g.scenes.findAgent(n);
      final w = a?.world;
      stdout.writeln(
        '  agent $n ${w == null ? '-' : '${w.$1.x.toStringAsFixed(4)} ${w.$1.y.toStringAsFixed(4)} ${w.$1.z.toStringAsFixed(4)} q ${w.$2}'}',
      );
    }
    for (final c in rt.engine.playing) {
      if (c.controller.priority >= 0) {
        stdout.writeln(
          '  ${c.data.name} ${c.controller.time.toStringAsFixed(4)} prio ${c.controller.priority} paused ${c.controller.paused}',
        );
      }
    }
  }
  exit(0);
}
