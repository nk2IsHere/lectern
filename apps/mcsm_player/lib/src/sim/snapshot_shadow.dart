// The player's side of the snapshot shadow (mcsm_game
// lib/src/snapshot_shadow.dart, spec 2026-10-29-state-snapshots R5): a
// separate process that replays this run's recording as it is made and
// writes the run's snapshots, so the playing game never stops for one and
// the shadow's collections stay out of the player's isolate group. Its
// bundle is built by tool/build_shadow.sh (play.sh does it); found at
// `MCSM_SNAPSHOT_SHADOW` or `<data>/work/snapshot-shadow/bundle/bin/`.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';

/// A running shadow process.
class SnapshotShadow {
  SnapshotShadow._(this._process);

  final Process _process;
  bool _closed = false;

  /// The shadow's executable, or null when it isn't built.
  static String? get executable {
    final p =
        Platform.environment['MCSM_SNAPSHOT_SHADOW'] ??
        mcsmPath(
          'work/snapshot-shadow/bundle/bin/snapshot_shadow'
          '${Platform.isWindows ? '.exe' : ''}',
        );
    return File(p).existsSync() ? p : null;
  }

  /// Starts a shadow: [config] as mcsm_game's runSnapshotShadow takes it,
  /// then [lines] (the recording so far, header first). Null when no
  /// shadow is built.
  static Future<SnapshotShadow?> start({
    required Map<String, Object?> config,
    required List<String> lines,
    required void Function(String) log,
  }) async {
    final exe = executable;
    if (exe == null) return null;
    final p = await Process.start(exe, const []);
    p.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((l) => log('snapshot shadow: $l'));
    p.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((l) => log('snapshot shadow: $l'));
    final s = SnapshotShadow._(p);
    p.stdin.writeln(jsonEncode(config));
    lines.forEach(s.add);
    unawaited(
      p.exitCode.then((code) {
        s._closed = true;
        if (code != 0) log('snapshot shadow: exited ($code)');
      }),
    );
    return s;
  }

  /// The recording's next line.
  void add(String line) {
    if (!_closed) _process.stdin.writeln(line);
  }

  /// Ends the shadow's input: it writes nothing more and exits (a snapshot
  /// being written is finished first).
  void close() {
    if (_closed) return;
    _closed = true;
    unawaited(_process.stdin.close().catchError((Object _) {}));
  }
}
