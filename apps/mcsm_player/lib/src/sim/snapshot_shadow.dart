// The player's side of the snapshot shadow (mcsm_game
// lib/src/persist/snapshot_shadow.dart): a
// separate process that replays this run's recording as it is made and
// writes the run's snapshots, so the playing game never stops for one and
// the shadow's collections stay out of the player's isolate group. Its
// bundle is the player's asset step `shadow` (tool/build_shadow.dart, which
// `prismarine run` runs); found at `MCSM_SNAPSHOT_SHADOW`, else in the
// player's build/snapshot-shadow of the repository.
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart' show ShadowProcess;
import 'package:mcsm_paths/mcsm_paths.dart';

/// The shadow's executable, or null when it isn't built.
String? get snapshotShadowExecutable {
  final exe = 'snapshot_shadow${Platform.isWindows ? '.exe' : ''}';
  final repo = mcsmRepo();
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
  final exe = snapshotShadowExecutable;
  if (exe == null) return null;
  return ShadowProcess.start(exe, config: config, lines: lines, log: log);
}
