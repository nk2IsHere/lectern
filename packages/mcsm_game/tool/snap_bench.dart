// Snapshot write/read timing (spec 2026-10-29-state-snapshots, R5), AOT-able
// (no mirrors): restores a snapshot of the route (or replays to --at), then
// times --n writes and one read.
//
//   dart run tool/snap_bench.dart <route.jsonl> --slice=<dir>
//       (--snapshot=<file> | --at=<t>) [--n=<writes>]
import 'dart:io';

import 'package:mcsm_audio/mcsm_audio.dart' show registerBridgeSnap;
import 'package:mcsm_game/mcsm_game.dart';

String? _opt(List<String> args, String name) {
  for (final a in args) {
    if (a.startsWith('--$name=')) return a.substring(name.length + 3);
  }
  return null;
}

void main(List<String> args) {
  final routePath = args.firstWhere((a) => !a.startsWith('--'));
  final slice = _opt(args, 'slice')!;
  final n = int.tryParse(_opt(args, 'n') ?? '') ?? 10;
  final replay = InputReplay.file(routePath);
  final reg = gameSnapRegistry(extra: registerBridgeSnap);
  GameSession open() {
    late final GameSession g;
    return g = GameSession(
      slice,
      time: () => replay.seed + g.clock.floor(),
      store: switch (replay.start?['store']) {
        final String s => UserStore(s, writable: false),
        _ => null,
      },
      dt: 1 / 60,
      log: (_) {},
    );
  }

  final g = open();
  if (_opt(args, 'snapshot') case final path?) {
    final snap = GameSnapshot.open(path)!;
    final sw = Stopwatch()..start();
    g.readSnapshot(reg, snap.body());
    stdout.writeln('read ${sw.elapsedMilliseconds} ms (t ${snap.time})');
    replay.skipTo(snap.frames);
  } else {
    final at = double.parse(_opt(args, 'at')!);
    replay.bootWindow(g);
    g.bootEpisode(
      g.slice.episodeSet ?? 'Minecraft101',
      choices: replay.start?['choices'] as String? ?? 'random',
    );
    while (g.runtime.time < at) {
      final dt = replay.beforeTick(g);
      if (dt == null) break;
      g.tick(dt);
    }
  }
  final ms = <double>[];
  var bytes = 0;
  for (var i = 0; i < n; i++) {
    final sw = Stopwatch()..start();
    bytes = g.writeSnapshot(reg).length;
    ms.add(sw.elapsedMicroseconds / 1000);
  }
  final sorted = [...ms]..sort();
  stdout.writeln(
    'write ${snapshotSize(bytes)}: first ${ms.first.toStringAsFixed(1)} ms, '
    'min ${sorted.first.toStringAsFixed(1)}, median '
    '${sorted[sorted.length ~/ 2].toStringAsFixed(1)} ms',
  );
  final body = g.writeSnapshot(reg);
  final b = open();
  final sw = Stopwatch()..start();
  b.readSnapshot(reg, body);
  stdout.writeln('read ${sw.elapsedMilliseconds} ms');
  exit(0);
}
