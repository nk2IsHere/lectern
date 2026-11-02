// A route replay that starts from a snapshot when one fits (spec 2026-10-29-
// state-snapshots, R3), and a headless replay's own snapshot writing.
import 'package:mcsm_snap/mcsm_snap.dart';

import '../session/session.dart';
import 'recording.dart';
import 'snapshot.dart';
import 'snapshot_file.dart';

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
/// schedule and writes into [dir] (synchronously), pruning as a run does.
class ReplaySnapshots {
  ReplaySnapshots(
    this.dir,
    this.route, {
    SnapshotSchedule? schedule,
    SnapRegistry? registry,
    this.prune = true,
    this.log,
  }) : schedule = schedule ?? SnapshotSchedule.fromEnvironment(),
       _registry = registry ?? gameSnapRegistry();

  final String dir;
  final InputReplay route;
  final SnapshotSchedule schedule;

  /// Whether old snapshots are pruned as a run prunes them (a check that
  /// replays from each keeps them all).
  final bool prune;
  final void Function(String)? log;
  final SnapRegistry _registry;

  /// Each snapshot written: its path, write time (ms) and body size.
  final written = <(String, double, int)>[];

  /// Writes a snapshot of [g] when one is due (after this frame).
  void afterFrame(GameSession g, {Object? tail}) {
    final why = schedule.due(g);
    if (why == null) return;
    take(g, why: why, tail: tail);
  }

  /// Writes a snapshot of [g] now.
  void take(GameSession g, {String why = 'asked', Object? tail}) {
    schedule.taken(g);
    final sw = Stopwatch()..start();
    final body = g.writeSnapshot(_registry, tail: tail);
    final ms = sw.elapsedMicroseconds / 1000;
    final frames = route.played;
    final header = snapshotHeader(
      g,
      frames: frames,
      routeHash: route.hashAt(frames),
      bodyBytes: body.length,
      writeMs: ms,
      reason: why,
    );
    final path = '$dir/${snapshotFileName(frames)}';
    writeSnapshotFileSync(path, header, body);
    written.add((path, ms, body.length));
    if (prune) pruneSnapshots(dir, now: g.runtime.time);
    log?.call(
      'snapshot ($why): t ${g.runtime.time.toStringAsFixed(3)}, '
      '${snapshotSize(body.length)} in ${ms.toStringAsFixed(1)} ms',
    );
  }
}
