// The mcsm tool that the setup runs as a child process.
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';

/// The path of the `mcsm` tool, or null when none is found. `$MCSM_TOOL`
/// wins, then the tool of the release that holds [executable]
/// ([McsmRelease.tool]), then the one that a checkout's `mcsm` asset step
/// builds.
String? mcsmToolPath({
  Map<String, String>? environment,
  String? executable,
  String? repo,
}) {
  final env = environment ?? Platform.environment;
  if (env['MCSM_TOOL'] case final t? when t.isNotEmpty) return t;
  final release = executable == null
      ? McsmRelease.current
      : McsmRelease.find(executable: executable);
  if (release?.tool('mcsm') case final t?) return t;
  final name = Platform.isWindows ? 'mcsm.exe' : 'mcsm';
  if (repo ?? mcsmRepo() case final r?) {
    final p = '$r/apps/mcsm_player/build/mcsm-tool/bundle/bin/$name';
    if (File(p).existsSync()) return p;
  }
  return null;
}
