// A recorded debug-start route replayed headless with the audio bridge, as
// debug_run.dart recorded it: the session's log and event logs, for
// comparison with the exe's (the treasure room's branch data test).
import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_game/mcsm_game.dart';

import 'bridge_log.dart';
import 'event_log_dump.dart';

/// The replay's runtime log lines, its event logs ([eventLogDump]) and
/// where the slice ended (null: it didn't).
typedef BranchReplay = ({
  List<Map<String, Object?>> lines,
  String eventLog,
  String? sliceEnded,
});

BranchReplay replayRoute(String slice, String route) {
  final replay = InputReplay.file(route);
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
