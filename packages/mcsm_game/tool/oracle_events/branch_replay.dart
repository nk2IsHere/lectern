// A recorded debug-start route replayed headless with the audio bridge, as
// debug_run.dart recorded it: the session's log and event logs, for
// comparison with the exe's (the treasure room's branch data test).
import 'dart:async';
import 'dart:isolate';

import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_game/mcsm_game.dart';

import 'bridge_log.dart';
import 'compare.dart' show readText;
import 'event_log_dump.dart';

/// The replay's runtime log lines, its event logs ([eventLogDump]) and
/// where the slice ended (null: it didn't).
typedef BranchReplay = ({
  List<Map<String, Object?>> lines,
  String eventLog,
  String? sliceEnded,
});

BranchReplay replayRoute(String slice, String route) {
  final replay = InputReplay.parse(readText(route), path: route);
  late final GameSession g;
  g = GameSession(slice, time: () => replay.seed + g.clock.floor());
  replay.bootWindow(g);
  bootStart(g, replay.start!);
  final audio = SliceAudio.load(slice);
  final bridge = AudioBridge(
    g.runtime,
    audio.banks,
    BridgeLog(g.runtime.log),
    symbols: audio.symbols,
    agentLive: (a) => g.scenes.findAgent(a)?.alive ?? false,
    entryLive: g.scenes.isLive,
    entrySerial: g.scenes.serialOf,
    scenes: GameAudioScenes(g),
  );
  while (g.sliceEnded == null) {
    final dt = replay.beforeTick(g);
    if (dt == null) break;
    g.tick(dt);
    bridge.update();
  }
  return (
    lines: g.runtime.log.lines.toList(),
    eventLog: eventLogDump(g.events),
    sliceEnded: g.sliceEnded,
  );
}

/// [routes] replayed side by side, each in an isolate of its own, at most
/// [jobs] at a time (a replay is one thread's work for most of a minute and
/// holds a whole session; the data tests' branches ran one after another
/// for seven minutes of every landing gate). A route's future completes
/// with its replay or its error.
Map<String, Future<BranchReplay>> replayRoutes(
  String slice,
  List<String> routes, {
  int jobs = 3,
}) {
  final done = {for (final r in routes) r: Completer<BranchReplay>()};
  var next = 0;
  Future<void> worker() async {
    while (next < routes.length) {
      final route = routes[next++];
      try {
        done[route]!.complete(await _replayApart(slice, route));
      } catch (e, st) {
        done[route]!.completeError(e, st);
      }
    }
  }

  for (var i = 0; i < jobs; i++) {
    unawaited(worker());
  }
  return {
    // A failed replay is its test's to report, whenever that test runs.
    for (final MapEntry(:key, :value) in done.entries)
      key: value.future..ignore(),
  };
}

// The closure sent to the isolate holds the two strings only.
Future<BranchReplay> _replayApart(String slice, String route) =>
    Isolate.run(() => replayRoute(slice, route));
