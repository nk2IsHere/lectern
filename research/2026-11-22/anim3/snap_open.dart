// Opens a run's latest snapshot before a time the way the player's SimHost does (a session on the route's
// store snapshot, read-only, then readSnapshot with the player's registry) and prints the outcome:
//   cd packages/mcsm_game && dart run ../../research/2026-11-22/anim3/snap_open.dart <route.jsonl> <t> <slice>
import 'package:mcsm_game/mcsm_game.dart';

void main(List<String> args) {
  final replay = InputReplay.file(args[0]);
  final t = double.parse(args[1]);
  listSnapshots(replay);
  final snap = GameSnapshot.latestBeforeTime(replay, time: t)!;
  print('snapshot ${snap.path} t ${snap.time} frames ${snap.frames}');
  final store = replay.start?['store'] as String?;
  print('store $store');
  late final GameSession g;
  g = GameSession(
    args[2],
    store: store == null ? null : UserStore(store, writable: false),
    log: (_) {},
    time: () => replay.seed + g.clock.floor(),
    dt: 1 / 60,
    preload: false,
  );
  print('bundles ${g.resources.bundles.length}');
  try {
    g.readSnapshot(playerSnapRegistry(), snap.body());
    print('read: ok at ${g.runtime.time}');
  } on Object catch (e) {
    print('read: $e');
  }
}

/// Each snapshot of the route's run: its time, frames and whether its route hash matches the route.
void listSnapshots(InputReplay replay) {
  for (final dir in GameSnapshot.dirsFor(replay.path!)) {
    for (final s in GameSnapshot.list(dir)) {
      print(
        '  ${s.path} t ${s.time} frames ${s.frames} of ${replay.length} '
        'hash ${replay.hashAt(s.frames) == s.routeHash}',
      );
    }
  }
}
