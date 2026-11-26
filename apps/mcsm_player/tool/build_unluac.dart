// Builds unluac, the Lua 5.1 decompiler whose output is a slice's script
// views (`scripts/view/`, `mcsm slice --views`), into <out>/tools/unluac.jar:
// its source at the pinned commit, compiled with the computer's JDK (javac
// and jar). The player's asset step `unluac` in prismarine.yaml runs it
// before the step `game`, which slices with views.
import 'dart:io';

/// unluac's repository and the commit the views were made with.
const _repo = 'https://github.com/HansWessels/unluac.git';
const _commit = '1b2bfed';

Future<void> main(List<String> args) async {
  final out = [
    for (final a in args)
      if (a.startsWith('--out=')) a.substring(6),
  ].firstOrNull;
  if (out == null) {
    stderr.writeln('usage: build_unluac.dart --out=<data folder>');
    exit(2);
  }
  for (final tool in ['javac', 'jar', 'git']) {
    if (!_found(tool)) {
      stderr.writeln(
        'build_unluac: no $tool. The script views need a JDK: on Ubuntu '
        '`sudo apt install default-jdk-headless`, on macOS '
        '`brew install openjdk`, on Windows a JDK from adoptium.net.',
      );
      exit(1);
    }
  }
  final work = Directory.systemTemp.createTempSync('unluac');
  try {
    final src = '${work.path}/unluac';
    await _run('git', ['clone', '--quiet', _repo, src]);
    await _run('git', ['-C', src, 'checkout', '--quiet', _commit]);
    final classes = Directory('${work.path}/build')..createSync();
    await _run('javac', [
      '-nowarn',
      '-d',
      classes.path,
      '-sourcepath',
      '$src/src',
      ...Directory('$src/src/unluac')
          .listSync()
          .whereType<File>()
          .map((f) => f.path)
          .where((p) => p.endsWith('.java')),
    ]);
    final jar = File('$out/tools/unluac.jar')
      ..parent.createSync(recursive: true);
    await _run('jar', [
      '-cfm',
      jar.path,
      '$src/src/unluac/Manifest.mf',
      '-C',
      classes.path,
      '.',
    ]);
    stdout.writeln('unluac $_commit built into ${jar.path}');
  } finally {
    work.deleteSync(recursive: true);
  }
}

bool _found(String tool) {
  try {
    return Process.runSync(Platform.isWindows ? 'where' : 'which', [
          tool,
        ]).exitCode ==
        0;
  } on ProcessException {
    return false;
  }
}

Future<void> _run(String exe, List<String> args) async {
  final p = await Process.start(
    exe,
    args,
    mode: ProcessStartMode.inheritStdio,
    runInShell: Platform.isWindows,
  );
  final code = await p.exitCode;
  if (code != 0) {
    stderr.writeln('build_unluac: $exe exited with $code');
    exit(code);
  }
}
