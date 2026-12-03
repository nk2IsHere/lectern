// Builds the snapshot shadow (apps/mcsm_shadow, bin/snapshot_shadow.dart)
// with its native assets into the folder that --out names. The player's
// asset step `shadow` in prismarine.yaml runs it, so `prismarine run` builds
// the shadow when its sources change.
import 'dart:io';

import 'workspace.dart';

Future<void> main(List<String> args) async {
  final out = [
    for (final a in args)
      if (a.startsWith('--out=')) a.substring(6),
  ].firstOrNull;
  if (out == null) {
    stderr.writeln('usage: build_shadow.dart --out=<folder>');
    exit(2);
  }
  final apps = File(Platform.script.toFilePath()).parent.parent.parent.path;
  await resolveWorkspace(Directory(apps).parent.path);
  final shadow = Directory('$apps/mcsm_shadow');
  final p = await Process.start(
    Platform.resolvedExecutable,
    [
      'build',
      'cli',
      '-t',
      'bin/snapshot_shadow.dart',
      '-o',
      Directory(out).absolute.path,
    ],
    workingDirectory: shadow.path,
    mode: ProcessStartMode.inheritStdio,
  );
  exit(await p.exitCode);
}
