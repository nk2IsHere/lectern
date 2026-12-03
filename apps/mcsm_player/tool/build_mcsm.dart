// Builds mcsm (tools/mcsm/bin/mcsm.dart) with its native assets into the
// folder that --out names, as `bundle/bin/mcsm`. The player's asset step
// `mcsm` in prismarine.yaml runs it when the tool's sources change, and the
// step `game` runs the built tool. The archive library of a packed game
// folder is a native asset, which a kernel file run by dart does not load.
import 'dart:io';

import 'workspace.dart';

Future<void> main(List<String> args) async {
  final out = [
    for (final a in args)
      if (a.startsWith('--out=')) a.substring(6),
  ].firstOrNull;
  if (out == null) {
    stderr.writeln('usage: build_mcsm.dart --out=<folder>');
    exit(2);
  }
  Directory(out).createSync(recursive: true);
  final repo = File(
    Platform.script.toFilePath(),
  ).parent.parent.parent.parent.path;
  await resolveWorkspace(repo);
  final p = await Process.start(
    Platform.resolvedExecutable,
    ['build', 'cli', '-t', 'bin/mcsm.dart', '-o', Directory(out).absolute.path],
    workingDirectory: '$repo/tools/mcsm',
    mode: ProcessStartMode.inheritStdio,
  );
  exit(await p.exitCode);
}
