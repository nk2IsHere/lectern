// The regression corpus (tool/corpus.dart) on the Linux workstation, in the
// mcsm-linux-player container (usage: --help).
import 'dart:io';
import 'dart:isolate';

const _usage = '''
corpus_ws.dart: the regression corpus (tool/corpus.dart) on the Linux
workstation (ssh MCSM_WS_HOST, 16 threads), in the mcsm-linux-player
container, under MCSM_WS_ROOT/corpus. The sim is bit-identical on Mac and
Linux, so fingerprints made on either machine compare.
  corpus_ws.dart sync                     Mac to workstation: the live slices
                                          (no media) and MCSM_DATA/corpus
  corpus_ws.dart check <tree> [args…]     ship <tree>'s HEAD, build, run
                                          `corpus.dart check` there (--only,
                                          --expect=<local file>, --full,
                                          --tail…); report back
  corpus_ws.dart baseline <tree> [args…]  `corpus.dart baseline` (or
  corpus_ws.dart rebaseline <tree> […]    rebaseline --only=…) there, then
                                          pull the baseline back
  corpus_ws.dart record <tree> [args…]    `corpus.dart record` there, then
                                          pull the runs back
  corpus_ws.dart snapshots <tree> […]     `corpus.dart snapshots` there, then
                                          pull the baseline back
  corpus_ws.dart pull                     workstation to Mac: runs, baseline
The check's report lands in MCSM_DATA/corpus/checks/<name>/report.txt, and
its exit code is the check's. CORPUS_JOBS (default 16) sets the parallel
runs. Nothing here touches the workstation outside MCSM_WS_ROOT/corpus;
containers are named mcsm-corpus-<pid>. The workstation's ssh alias
(MCSM_WS_HOST, or CORPUS_WS) and project root (MCSM_WS_ROOT) come from the
environment or the private config (private/config/*.env).''';

Future<void> main(List<String> args) async {
  if (args.isEmpty || const {'help', '-h', '--help'}.contains(args.first)) {
    stdout.writeln(_usage);
    exit(args.isEmpty ? 2 : 0);
  }
  final tool = File(Platform.script.toFilePath()).parent.path;
  final repo = Directory('$tool/../../..').resolveSymbolicLinksSync();
  final config = _privateConfig(repo);
  String setting(String k) =>
      Platform.environment[k] ??
      config[k] ??
      (throw StateError('corpus_ws: set $k, or put it in private/config'));
  final ws = Platform.environment['CORPUS_WS'] ?? setting('MCSM_WS_HOST');
  final r = '${setting('MCSM_WS_ROOT')}/corpus';
  final data = Platform.environment['MCSM_DATA'] ?? _dataOf(repo);
  if (data == null) {
    throw StateError('corpus_ws: no data folder; set MCSM_DATA');
  }

  switch (args) {
    case ['setup']:
      await _setup(ws, r, setting('MCSM_WS_ROOT'));
    case ['sync']:
      await _setup(ws, r, setting('MCSM_WS_ROOT'));
      final slices = [
        for (var n = 1; n <= 8; n++)
          if (Directory('$data/converted/s1/slices/ep10$n').existsSync())
            '$data/converted/s1/slices/ep10$n',
      ];
      await _run('rsync', [
        '-a',
        '--delete',
        '--exclude=*.ogg',
        '--exclude=*.mp3',
        '--exclude=*.png', //
        ...slices, '$ws:$r/data/converted/s1/slices/',
      ]);
      await _run('rsync', [
        '-a',
        '$data/corpus/runs',
        '$data/corpus/baseline',
        '$ws:$r/data/corpus/',
      ]);
    case ['pull']:
      await _run('rsync', [
        '-a',
        '$ws:$r/data/corpus/runs',
        '$ws:$r/data/corpus/baseline',
        '$data/corpus/',
      ]);
    case [final cmd, ...final rest]
        when const {
          'check',
          'baseline',
          'rebaseline',
          'record',
          'snapshots',
        }.contains(cmd):
      // prismarine_replay's corpus_remote.dart from the pinned checkout runs
      // the command, with this container and the ship of the tree's pin to
      // the bare repo that the container takes prismarine from.
      final lib = await Isolate.resolvePackageUri(
        Uri.parse('package:prismarine_replay/'),
      );
      if (lib == null) {
        throw StateError('corpus_ws: run dart pub get at $repo first');
      }
      final remote = File.fromUri(
        lib.resolve('../tool/corpus_remote.dart'),
      ).path;
      final dart = Platform.resolvedExecutable;
      final p = await Process.start(
        dart,
        [remote, cmd, ...rest],
        environment: {
          'CORPUS_HOST': ws,
          'CORPUS_ROOT': r,
          'CORPUS_WRAP': './indocker.sh',
          'CORPUS_PACKAGE': 'packages/mcsm_game',
          'CORPUS_LOCAL': '$data/corpus',
          'CORPUS_SHIP':
              "cd tools/mcsm && '$dart' run prismarine_cli:prismarine pin ship '$ws' '$r/prismarine.git'",
        },
        mode: ProcessStartMode.inheritStdio,
      );
      exit(await p.exitCode);
    default:
      stdout.writeln(_usage);
      exit(2);
  }
}

/// Makes the folders, the home and the container wrapper of the corpus on
/// the workstation. The git config in that home maps the prismarine URL to
/// the bare repo that the ship fills.
Future<void> _setup(String ws, String r, String wsRoot) async {
  final url = Process.runSync('git', [
    'config',
    '--get-regexp',
    r'^url\..*\.insteadof$',
  ]);
  final prismarineUrl =
      '${url.stdout}'
          .split('\n')
          .map((l) => l.split(' '))
          .where((p) => p.length == 2 && p[1].endsWith('/prismarine.git'))
          .map((p) => p[1])
          .firstOrNull ??
      'https://prismarine.invalid/prismarine.git';
  final script =
      '''
mkdir -p $r/data/converted/s1/slices $r/data/corpus $r/trees $r/home $r/pub-cache
[ -L $r/home/.rustup ] || ln -s /opt/rustup $r/home/.rustup
[ -L $r/home/.cargo ] || ln -s /opt/cargo $r/home/.cargo
cat > $r/indocker.sh <<'EOF'
#!/bin/bash
R=$wsRoot/corpus
exec docker run --rm -i -v $wsRoot:$wsRoot \\
  -e HOME=\$R/home -e PUB_CACHE=\$R/pub-cache -e MCSM_DATA=\$R/data \\
  -e RUSTUP_HOME=/opt/rustup -e CARGO_HOME=/opt/cargo \\
  -e PATH=$wsRoot/engine/sdk/bin:$wsRoot/engine/sdk/bin/cache/dart-sdk/bin:/opt/cargo/bin:/usr/local/bin:/usr/bin:/bin \\
  -w \$R --name "mcsm-corpus-\$\$" mcsm-linux-player bash -c "\$*"
EOF
chmod +x $r/indocker.sh
git config --file $r/home/.gitconfig url.$r/prismarine.git.insteadOf $prismarineUrl
git config --file $r/home/.gitconfig safe.directory '*'
''';
  final code = await _run('ssh', ['-o', 'BatchMode=yes', ws, script]);
  if (code != 0) throw StateError('corpus_ws: the setup on $ws failed');
}

/// The KEY=VALUE lines of the private config (MCSM_PRIVATE, else the first
/// private/config above [repo]), the first definition of a key winning.
Map<String, String> _privateConfig(String repo) {
  var dir = Platform.environment['MCSM_PRIVATE'];
  if (dir == null) {
    for (var d = Directory(repo); d.parent.path != d.path; d = d.parent) {
      if (Directory('${d.path}/private/config').existsSync()) {
        dir = '${d.path}/private';
        break;
      }
    }
  }
  final out = <String, String>{};
  final config = Directory('$dir/config');
  if (dir == null || !config.existsSync()) return out;
  final files =
      config
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.env'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  for (final f in files) {
    for (final line in f.readAsLinesSync()) {
      final m = RegExp(
        r'''^(?:export\s+)?([A-Za-z0-9_]+)=["']?([^"']*)["']?\s*$''',
      ).firstMatch(line.trim());
      if (m != null) out.putIfAbsent(m[1]!, () => m[2]!);
    }
  }
  return out;
}

/// The data folder of [repo]: the nearest data/ with converted slices at or
/// above it, so a worktree under data/work finds the repository's data/.
String? _dataOf(String repo) {
  for (var d = Directory(repo); d.parent.path != d.path; d = d.parent) {
    if (Directory('${d.path}/data/converted').existsSync()) {
      return '${d.path}/data';
    }
    if (d.uri.pathSegments.where((s) => s.isNotEmpty).last == 'data' &&
        Directory('${d.path}/converted').existsSync()) {
      return d.path;
    }
  }
  return null;
}

Future<int> _run(String exe, List<String> args) async {
  final p = await Process.start(exe, args, mode: ProcessStartMode.inheritStdio);
  return p.exitCode;
}
