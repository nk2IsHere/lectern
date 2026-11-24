// Builds the profile player and runs it unattended with --profile=<out dir>.
//
//   dart run tools/profiler/bin/profile_player.dart <out dir> [player args…]
//
// For each window of PROFILE_WINDOWS, of the form "name:t0:t1 …" in game
// seconds, prismarine's VM-service profiler writes the CPU samples, GC pauses
// and allocation by class into <out dir>/<name>.json. MCSM_DART_FLAGS gives
// Dart flags to the run through the dart-flags switch of the engine. Release
// and profile builds refuse most flags. The profile engine that
// `prismarine engine build --mode=profile` makes also takes
// --no-inline-alloc and --profile_vm. PROFILE_MODE=debug builds a JIT app
// instead, where PROFILE_TRACE with class names and
// MCSM_DART_FLAGS=--no-inline-alloc give the call sites of each allocation,
// with timings that are not representative.
import 'dart:convert';
import 'dart:io';

import 'package:profiler/player_build.dart';

Future<void> main(List<String> args) async {
  if (args.isEmpty || args.first.startsWith('-')) {
    stderr.writeln('usage: profile_player.dart <out dir> [player args…]');
    exit(2);
  }
  final env = Platform.environment;
  final repo = File.fromUri(Platform.script).parent.parent.parent.parent.path;
  final out = Directory(args.first)..createSync(recursive: true);
  final mode = env['PROFILE_MODE'] ?? 'profile';
  final app = await buildPlayer(repo, mode: mode);
  final flags = env['MCSM_DART_FLAGS'];
  // Detached, the player leads a process group of its own, which the end of
  // this tool stops whole, its snapshot shadow included.
  final p = await Process.start(
    app,
    ['--background=on', '--profile=${out.absolute.path}', ...args.skip(1)],
    environment: {
      if (flags != null && flags.isNotEmpty) ...{
        'FLUTTER_ENGINE_SWITCHES': '1',
        'FLUTTER_ENGINE_SWITCH_1': 'dart-flags=$flags',
      },
    },
    mode: ProcessStartMode.detachedWithStdio,
  );
  void stopGroup() {
    Process.runSync('kill', ['-TERM', '-${p.pid}']);
  }

  ProcessSignal.sigint.watch().listen((_) {
    stopGroup();
    exit(130);
  });
  final log = File('${out.path}/stdout.txt').openWrite();
  final text = StringBuffer();
  void take(List<int> bytes) {
    log.add(bytes);
    text.write(utf8.decode(bytes, allowMalformed: true));
  }

  p.stdout.listen(take);
  p.stderr.listen(take);
  final uriPattern = RegExp(r'http://127\.0\.0\.1:\d+/[^ ]*/');
  String? uri;
  for (var i = 0; i < 120 && uri == null; i++) {
    await Future<void>.delayed(const Duration(seconds: 1));
    uri = uriPattern.firstMatch(text.toString())?[0];
  }
  var code = 0;
  if (uri == null) {
    stdout.writeln('profile_player: no VM service URI');
    code = 1;
  } else {
    final ws = 'ws://${uri.substring('http://'.length)}ws';
    final windows = (env['PROFILE_WINDOWS'] ?? '').split(RegExp(r'\s+'))
      ..removeWhere((w) => w.isEmpty);
    final profiler = await Process.start(
      Platform.resolvedExecutable,
      [
        '$repo/tools/profiler/profiler.dart',
        'profile',
        ws,
        '${out.path}/frames.jsonl',
        out.path,
        ...windows,
      ],
      environment: {
        'PRISMARINE_PROFILE_OURS': env['PRISMARINE_PROFILE_OURS'] ?? 'mcsm',
      },
      workingDirectory: repo,
      mode: ProcessStartMode.inheritStdio,
    );
    await profiler.exitCode;
    final summary = File('${out.path}/summary.txt');
    if (summary.existsSync()) {
      summary
          .readAsLinesSync()
          .where((l) => l.contains('gaps') || l.startsWith('tick.total'))
          .take(4)
          .forEach(stdout.writeln);
    }
  }
  stopGroup();
  await log.close();
  exit(code);
}
