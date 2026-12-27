// Puts the saves of a recorded run into a store of saves. It replays the route
// headless, as far as its end or a time, and then takes the run's save slot in
// the store to that moment (`UserStore.goOn`). The other slots stay.
//
//   dart run tool/route_save.dart <route.jsonl> --into=<store> --slice=<dir>
//       [--until=<s>]
//
// Use it for a run that ended without its saves, such as one that lost them to
// a jump. The slot's later saves are deleted, thus make a copy of the store
// before.
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';

import 'src/build_mods.dart';

String? _opt(List<String> args, String name) {
  for (final a in args) {
    if (a.startsWith('--$name=')) return a.substring(name.length + 3);
  }
  return null;
}

Future<void> main(List<String> args) async {
  final routes = args.where((a) => !a.startsWith('--'));
  final into = _opt(args, 'into'), slice = _opt(args, 'slice');
  if (routes.length != 1 || into == null || slice == null) {
    stderr.writeln(
      'usage: route_save.dart <route.jsonl> --into=<store> --slice=<dir> '
      '[--until=<s>]',
    );
    exit(64);
  }
  registerBuildMods();
  final replay = InputReplay.file(routes.single);
  final until = double.parse(_opt(args, 'until') ?? '1e9');
  final kept = replay.start?['store'];
  if (kept is! String || !Directory(kept).existsSync()) {
    stderr.writeln('The route has no store of saves on this computer.');
    exit(1);
  }
  final store = UserStore(kept, writable: false, live: into);
  late final GameSession g;
  g = GameSession(
    slice,
    time: () => replay.seed + g.clock.floor(),
    store: store,
    dt: 1 / 60,
    log: (_) {},
  );
  replay.bootWindow(g);
  bootStart(g, replay.start!);
  while (g.runtime.time < until && g.sliceEnded == null) {
    final dt = replay.beforeTick(g);
    if (dt == null) break;
    g.tick(dt);
  }
  store.goOn(g);
  stdout.writeln(
    '${g.saveSlot} of $into is at ${g.runtime.time.toStringAsFixed(1)} s of '
    'the route${g.sliceEnded == null ? '' : ', the end of the episode'}',
  );
  exit(0);
}
