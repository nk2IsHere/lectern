// A route replay that starts from a snapshot when one fits, and a headless
// replay's own snapshot writing.
import 'package:mcsm_audio/mcsm_audio.dart' show AudioBridge;
import 'package:prismarine_replay/prismarine_replay.dart'
    as replay
    show ReplaySnapshots;
import 'package:prismarine_replay/prismarine_replay.dart'
    show SnapshotSchedule, SnapshotTail;
import 'package:prismarine_snap/prismarine_snap.dart';

import '../session/session.dart';
import 'recording.dart';
import 'snapshot.dart';
import 'snapshot_file.dart';
import 'snapshot_shadow.dart';

/// How a replay started: its game, the snapshot it was restored from (null:
/// booted from the route's start) and the snapshot's tail (the audio
/// bridge's state, read once the host makes its bridge).
class ReplayStart {
  ReplayStart(this.game, this.snapshot, this.tail);
  final GameSession game;
  final GameSnapshot? snapshot;
  final SnapshotTail? tail;
}

/// Opens [route]'s game at the latest snapshot at or before the target
/// ([frames] route frames, or game time [time]) when [snapshots] allows and
/// one fits, else from its start ([boot]). [open] makes the session as the
/// recorded run's host made it (constructor only). A snapshot this build
/// can't read is logged and the replay starts from the beginning.
ReplayStart openReplay(
  InputReplay route, {
  required GameSession Function() open,
  required void Function(GameSession g) boot,
  int? frames,
  double? time,
  bool snapshots = true,
  List<String>? dirs,
  SnapRegistry? registry,
  void Function(String)? log,
}) {
  if (snapshots && (frames != null || time != null)) {
    final snap = frames != null
        ? GameSnapshot.latestFor(route, frames: frames, dirs: dirs)
        : GameSnapshot.latestBeforeTime(route, time: time!, dirs: dirs);
    if (snap != null) {
      try {
        final g = open();
        final sw = Stopwatch()..start();
        final tail = g.readSnapshot(
          registry ?? gameSnapRegistry(),
          snap.body(),
        );
        route.skipTo(snap.frames);
        log?.call(
          'snapshot: ${snap.path} (t ${snap.time.toStringAsFixed(3)}, '
          'frame ${snap.frames} of the route) read in '
          '${sw.elapsedMilliseconds} ms',
        );
        return ReplayStart(g, snap, tail);
      } on Object catch (e) {
        log?.call('snapshot: ${snap.path} not read ($e); the full replay');
      }
    }
  }
  final g = open();
  route.bootWindow(g);
  boot(g);
  return ReplayStart(g, null, null);
}

/// A headless replay's snapshot writer: after each frame, asks the
/// schedule and writes into [dir] (synchronously), pruning as a run does
/// (prismarine_replay's [replay.ReplaySnapshots] on a [GameReplaySim]).
class ReplaySnapshots {
  ReplaySnapshots(
    String dir,
    InputReplay route, {
    SnapshotSchedule? schedule,
    SnapRegistry? registry,
    bool prune = true,
    void Function(String)? log,
  }) : _w = replay.ReplaySnapshots(
         GameReplay(registry: registry ?? gameSnapRegistry()),
         dir,
         route,
         schedule: schedule,
         prune: prune,
         log: log,
       );

  final replay.ReplaySnapshots<GameReplaySim, InputReplay> _w;
  GameReplaySim? _sim;

  String get dir => _w.dir;
  InputReplay get route => _w.route;
  SnapshotSchedule get schedule => _w.schedule;

  /// Whether old snapshots are pruned as a run prunes them (a check that
  /// replays from each keeps them all).
  bool get prune => _w.prune;

  /// Each snapshot written: its path, write time (ms) and body size.
  List<(String, double, int)> get written => _w.written;

  GameReplaySim _simOf(GameSession g, Object? tail) {
    final s = _sim != null && identical(_sim!.game, g)
        ? _sim!
        : _sim = GameReplaySim(g);
    return s..bridge = tail as AudioBridge?;
  }

  /// Writes a snapshot of [g] when one is due (after this frame).
  void afterFrame(GameSession g, {Object? tail}) =>
      _w.afterFrame(_simOf(g, tail));

  /// Writes a snapshot of [g] now.
  void take(GameSession g, {String why = 'asked', Object? tail}) =>
      _w.take(_simOf(g, tail), why: why);
}
