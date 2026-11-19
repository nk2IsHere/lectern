/// What a frame's snapshot (FrameSnapshot, the sim's message to the
/// player) holds over a stretch of a route: its property delta's set
/// changes (whole ones, and of those the sets still exactly their manifest
/// entry's keys), their keys, and the time a copy of it to another isolate
/// takes, for the frames whose delta has at least --min sets.
/// ```
/// dart run tool/snap_size.dart <route.jsonl> --slice=<dir> --from=<t>
///     --until=<t> [--min=100]
/// ```
library;

import 'dart:io';
import 'dart:isolate';

import 'package:mcsm_game/mcsm_game.dart';

String? _opt(List<String> args, String name) {
  for (final a in args) {
    if (a.startsWith('--$name=')) return a.substring(name.length + 3);
  }
  return null;
}

Future<void> main(List<String> args) async {
  final pos = args.where((a) => !a.startsWith('-')).toList();
  final slice = _opt(args, 'slice');
  final from = double.tryParse(_opt(args, 'from') ?? '');
  final until = double.tryParse(_opt(args, 'until') ?? '');
  final min = int.tryParse(_opt(args, 'min') ?? '') ?? 100;
  if (pos.isEmpty || slice == null || from == null || until == null) {
    stdout.writeln(
      'usage: snap_size.dart <route> --slice=<dir> --from=<t> '
      '--until=<t>',
    );
    exit(2);
  }
  final replay = InputReplay.file(pos.first);
  late final GameSession g;
  g = GameSession(
    slice,
    time: () => replay.seed + g.clock.floor(),
    store: replay.start!['store'] is String
        ? UserStore(replay.start!['store']! as String, writable: false)
        : null,
    dt: 1 / 60,
    log: (_) {},
  );
  replay.bootWindow(g);
  bootStart(g, replay.start!);
  final extractor = FrameExtractor(g);
  while (g.clock < until) {
    final dt = replay.beforeTick(g);
    if (dt == null) g.controls.focused = true;
    g.tick(dt ?? 1 / 30);
    final snap = extractor.extract();
    extractor.extractDraw(DrawRequest(g.slice.sceneName, {}));
    if (g.clock < from) continue;
    final sets = snap.props.sets;
    if (sets.length < min) continue;
    var full = 0, fullKeys = 0, entry = 0, entryKeys = 0, keys = 0;
    for (final c in sets) {
      keys += c.keys.length;
      if (!c.full) continue;
      full++;
      fullKeys += c.keys.length;
      final key = c.storeKey;
      final s = key == null ? null : g.runtime.props.byStoreKey(key);
      if (s?.snapKeysFrom != null) {
        entry++;
        entryKeys += c.keys.length;
      }
    }
    final sw = Stopwatch()..start();
    final back = await _copy(snap);
    final copyMs = sw.elapsedMicroseconds / 1000;
    sw.reset();
    await _copy(snap);
    stdout.writeln(
      't=${g.clock.toStringAsFixed(3)} sets ${sets.length} ($back) keys '
      '$keys; whole $full ($fullKeys keys), of them the manifest entry\'s '
      '$entry ($entryKeys keys); copy ${copyMs.toStringAsFixed(1)} ms, '
      'again ${(sw.elapsedMicroseconds / 1000).toStringAsFixed(1)} ms',
    );
  }
}

/// [s] copied to a worker isolate (a closure of its own: one in [main]
/// would carry the session with it).
Future<int> _copy(FrameSnapshot s) => Isolate.run(() => s.props.sets.length);
