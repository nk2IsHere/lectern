// Compiles mcsm (tools/mcsm/bin/mcsm.dart) to a kernel file, mcsm.dill, in
// the folder that --out names. The player's asset step `mcsm` in
// prismarine.yaml runs it when the tool's sources change, and the step
// `game` runs the kernel file: dart starts it without compiling the tool.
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
  final p = await Process.start(Platform.resolvedExecutable, [
    'compile',
    'kernel',
    '$repo/tools/mcsm/bin/mcsm.dart',
    '-o',
    '$out/mcsm.dill',
  ], mode: ProcessStartMode.inheritStdio);
  exit(await p.exitCode);
}
