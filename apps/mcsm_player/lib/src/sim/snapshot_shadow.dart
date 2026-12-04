// The player's side of the snapshot shadow (mcsm_game
// lib/src/persist/snapshot_shadow.dart): a
// separate process that replays this run's recording as it is made and
// writes the run's snapshots, so the playing game never stops for one and
// the shadow's collections stay out of the player's isolate group. Its
// bundle is the player's asset step `shadow` (tool/build_shadow.dart, which
// `prismarine run` runs). It is found at `MCSM_SNAPSHOT_SHADOW`, else in the
// player's build/snapshot-shadow of the repository that holds the running
// program.
import 'dart:async';
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart' show RouteRecorder, ShadowProcess;
import 'package:mcsm_paths/mcsm_paths.dart';

/// The shadow's executable, or null when it isn't built. The repository is
/// the one that holds [executable], by default the running program, else the
/// working directory's. A shadow of another tree can read another format
/// of the game folder than the player.
String? snapshotShadowExecutable({String? executable}) {
  final exe = 'snapshot_shadow${Platform.isWindows ? '.exe' : ''}';
  final own = File(executable ?? Platform.resolvedExecutable).parent.path;
  final repo = mcsmRepo(from: own) ?? mcsmRepo();
  final p =
      Platform.environment['MCSM_SNAPSHOT_SHADOW'] ??
      (repo == null
          ? null
          : '$repo/apps/mcsm_player/build/snapshot-shadow/bundle/bin/$exe');
  return p != null && File(p).existsSync() ? p : null;
}

/// Starts a shadow: [config] as mcsm_game's runSnapshotShadow takes it,
/// then [lines] (the recording so far, header first). Null when no
/// shadow is built.
Future<ShadowProcess?> startSnapshotShadow({
  required Map<String, Object?> config,
  required List<String> lines,
  required void Function(String) log,
}) async {
  final exe = snapshotShadowExecutable();
  if (exe == null) return null;
  return ShadowProcess.start(exe, config: config, lines: lines, log: log);
}

/// The recording of [recorder] sent to a snapshot shadow line by line as it
/// grows. Lines made while the shadow starts wait for it. A shadow that
/// does not start or ends early stops the feed with one log line, and the
/// run goes on without snapshots.
class SnapshotShadowFeed {
  SnapshotShadowFeed(
    this.recorder, {
    required Map<String, Object?> config,
    required this.log,
    Future<ShadowProcess?> Function({
          required Map<String, Object?> config,
          required List<String> lines,
          required void Function(String) log,
        })
        start =
        startSnapshotShadow,
  }) {
    recorder.onLine = _line;
    // The shadow's input takes its writes in the zone of its first one,
    // here. A write to a shadow whose input has closed fails there and not
    // in the call that made it.
    runZonedGuarded(
      () => _start(start, config),
      (e, _) => _stop(
        'snapshot shadow: stopped taking the recording ($e); this run '
        'writes no more snapshots',
      ),
    );
  }

  void _start(
    Future<ShadowProcess?> Function({
      required Map<String, Object?> config,
      required List<String> lines,
      required void Function(String) log,
    })
    start,
    Map<String, Object?> config,
  ) {
    start(config: config, lines: [...recorder.lines], log: log).then((sh) {
      if (_stopped) {
        sh?.close();
        return;
      }
      if (sh == null) {
        _stop(
          'snapshot shadow: not built (prismarine cook --assets in '
          'apps/mcsm_player); this run writes no snapshots',
        );
        return;
      }
      _shadow = sh;
      for (final l in _waiting) {
        if (!_send(l)) return;
      }
      _waiting.clear();
    }, onError: (Object e) => _stop('snapshot shadow: not started ($e)'));
  }

  final RouteRecorder recorder;
  final void Function(String) log;
  ShadowProcess? _shadow;
  final _waiting = <String>[];
  var _stopped = false;

  void _line(String l) {
    if (_shadow == null) {
      _waiting.add(l);
    } else {
      _send(l);
    }
  }

  // A shadow process that has ended fails the write with a broken pipe
  // before its exit code arrives.
  bool _send(String l) {
    try {
      _shadow!.add(l);
      return true;
    } on Object catch (e) {
      _stop(
        'snapshot shadow: stopped taking the recording ($e); this run '
        'writes no more snapshots',
      );
      return false;
    }
  }

  void _stop([String? why]) {
    if (_stopped) return;
    _stopped = true;
    if (recorder.onLine == _line) recorder.onLine = null;
    _waiting.clear();
    _shadow?.close();
    _shadow = null;
    if (why != null) log(why);
  }

  /// Ends the shadow's input. The shadow writes the snapshot it has begun
  /// and exits.
  void close() => _stop();
}
