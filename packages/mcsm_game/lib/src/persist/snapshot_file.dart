// Game-state snapshots on disk (formats/port/snapshot.md) in
// prismarine_replay's snapshot files: `runs/<stamp>/snapshots/<frames>.snap`
// holds one JSON header line, then the zlib-compressed body
// ([GameSessionSnapshots.writeSnapshot]). A snapshot belongs to a route when
// the hash of the route's header and first frames matches its header's; a
// replay loads the latest one at or before its target and plays the route
// from there.
import 'dart:io';

import 'package:prismarine_replay/prismarine_replay.dart';

import '../session/session.dart';
import 'recording.dart';
import 'snapshot.dart';

/// The format of mcsm's snapshot files: `mcsm.snapshot/1` with the body's
/// [gameSnapshotVersion].
const gameSnapshots = SnapshotFormat('mcsm.snapshot/1', gameSnapshotVersion);

/// One snapshot file and its header.
class GameSnapshot extends SnapshotFile {
  GameSnapshot(super.path, super.header);

  /// Event-log lines before the snapshot, and those of them that aren't
  /// real-time-only ([realTimeLogLines]): a replay from it compares a run's
  /// log from there.
  int get logLines => (header['logLines']! as num).toInt();
  int get logKept => (header['logKept']! as num).toInt();

  static GameSnapshot? _of(SnapshotFile? s) =>
      s == null ? null : GameSnapshot(s.path, s.header);

  /// The header of the snapshot at [path] (its first line), or null when it
  /// isn't one.
  static GameSnapshot? open(String path) => _of(gameSnapshots.open(path));

  /// The snapshots in [dir], oldest first.
  static List<GameSnapshot> list(String dir) => [
    for (final s in gameSnapshots.list(dir)) GameSnapshot(s.path, s.header),
  ];

  /// The snapshot directories a route's own location suggests: its run's
  /// (`<run>/route.jsonl`, `<run>/dumps/<n>/route.jsonl`,
  /// `<run>/saves/<n>/route.jsonl`).
  static List<String> dirsFor(String routePath) {
    final dir = File(routePath).absolute.parent;
    return [
      '${dir.path}/snapshots',
      if (dir.parent.uri.pathSegments.reversed.skip(1).firstOrNull
          case 'dumps' || 'saves')
        '${dir.parent.parent.path}/snapshots',
    ];
  }

  /// The latest snapshot of [route] taken at or before frame [frames] (the
  /// route frames to play), from [dirs] (default: [dirsFor] the route's
  /// file); null when there is none.
  static GameSnapshot? latestFor(
    InputReplay route, {
    required int frames,
    List<String>? dirs,
  }) => _of(
    gameSnapshots.latestFor(route, frames: frames, dirs: dirs ?? _dirs(route)),
  );

  /// The latest snapshot of [route] at or before game time [time] (the
  /// header's time).
  static GameSnapshot? latestBeforeTime(
    InputReplay route, {
    required double time,
    List<String>? dirs,
  }) => _of(
    gameSnapshots.latestBeforeTime(
      route,
      time: time,
      dirs: dirs ?? _dirs(route),
    ),
  );

  static List<String> _dirs(InputReplay route) =>
      route.path == null ? const <String>[] : dirsFor(route.path!);
}

/// The header of a snapshot of [g] taken after [frames] route frames whose
/// hash is [routeHash]; [writeMs] and [bytes] are recorded for the record.
Map<String, Object?> snapshotHeader(
  GameSession g, {
  required int frames,
  required int routeHash,
  required int bodyBytes,
  required double writeMs,
  String? reason,
}) => gameSnapshots.header(
  frames: frames,
  time: g.runtime.time,
  frame: g.frame,
  routeHash: routeHash,
  fields: gameSnapshotFields(g),
  bodyBytes: bodyBytes,
  writeMs: writeMs,
  reason: reason,
);

/// The game's fields of a snapshot header: the event-log counts and the
/// bottom scene.
Map<String, Object?> gameSnapshotFields(GameSession g) => {
  'logLines': eventLogCounts(g.runtime.log).$1,
  'logKept': eventLogCounts(g.runtime.log).$2,
  'scene': g.scenes.bottomScene?.name,
};
