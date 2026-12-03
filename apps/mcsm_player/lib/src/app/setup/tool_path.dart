// The mcsm tool that the setup runs as a child process.
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';

/// The path of the `mcsm` tool, or null when none is found. `$MCSM_TOOL`
/// wins. A release has the tool beside the player's executable, in
/// `Contents/Helpers/` of the macOS app and in `tools/` elsewhere. A
/// checkout has the one that the player's `mcsm` asset step builds.
String? mcsmToolPath({
  Map<String, String>? environment,
  String? executable,
  String? repo,
}) {
  final env = environment ?? Platform.environment;
  if (env['MCSM_TOOL'] case final t? when t.isNotEmpty) return t;
  final exe = slashed(executable ?? Platform.resolvedExecutable);
  final dir = exe.substring(0, exe.lastIndexOf('/'));
  final name = Platform.isWindows ? 'mcsm.exe' : 'mcsm';
  for (final p in [
    if (dir.endsWith('/Contents/MacOS'))
      '${dir.substring(0, dir.length - '/MacOS'.length)}/Helpers/$name',
    '$dir/tools/$name',
    if (repo ?? mcsmRepo() case final r?)
      '$r/apps/mcsm_player/build/mcsm-tool/bundle/bin/$name',
  ]) {
    if (File(p).existsSync()) return p;
  }
  return null;
}
