// The regression corpus (tool/corpus.dart) on the Linux workstation, in the
// mcsm-linux-player container (usage: --help).
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';

const _usage = '''
corpus_ws.dart: the regression corpus (tool/corpus.dart) on the Linux
workstation (ssh MCSM_WS_HOST, 16 threads), in the mcsm-linux-player
container, under MCSM_WS_ROOT/corpus. The sim is bit-identical on Mac and
Linux, so fingerprints made on either machine compare.
  corpus_ws.dart sync                     Mac to workstation: S1's game folder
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
  // Bulk copies go over the home LAN when the workstation answers there
  // (MCSM_WS_LAN): the ssh alias's jump host is several times slower.
  final bulk = switch (Platform.environment['MCSM_WS_LAN'] ??
      config['MCSM_WS_LAN']) {
    final String lan
        when (await Process.run('ssh', [
              '-o',
              'ConnectTimeout=3',
              '-o',
              'BatchMode=yes',
              lan,
              'true',
            ])).exitCode ==
            0 =>
      lan,
    _ => ws,
  };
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
      // S1's overlays of the game folder: the season and the episodes on
      // it, side by side as they sit here, without what the sim never reads
      // (media; the cooked scenes' pools and arrays and the programs, which
      // a cook rewrites by the gigabyte: a sync of them over the slow route
      // ran out of three hours).
      await _run('rsync', [
        '-a',
        '--delete',
        '--exclude=*.ogg',
        '--exclude=*.mp3',
        '--exclude=*.png',
        '--exclude=cooked/*/',
        '--exclude=shaders/',
        for (final d in _seasonOverlays('$data/converted/game', 's1')) d,
        '$bulk:$r/data/converted/game/',
      ]);
      await _run('rsync', [
        '-a',
        '$data/corpus/runs',
        '$data/corpus/baseline',
        '$bulk:$r/data/corpus/',
      ]);
    case ['pull']:
      await _run('rsync', [
        '-a',
        '$bulk:$r/data/corpus/runs',
        '$bulk:$r/data/corpus/baseline',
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
      // The container takes prismarine from a bare repo on the workstation,
      // which gets the tree's pin before the tree itself.
      if (rest.isEmpty) {
        stdout.writeln(_usage);
        exit(2);
      }
      final [tree, ...more] = rest;
      await _shipPin(tree, ws, '$r/prismarine.git');
      final name = await _shipTree(tree, ws, r);
      exit(await _remote(cmd, name, more, ws, r, '$data/corpus'));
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
mkdir -p $r/data/converted/game $r/data/corpus $r/trees $r/home $r/pub-cache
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

/// Makes the bare repo [dir] on [ws] hold the prismarine commit that the
/// committed head of [tree] pins, pushed from the repository that the
/// prismarine URL maps to on this computer. Each pin gets a branch, and HEAD
/// points to the last one shipped, as Cargo fetches the branches and HEAD.
Future<void> _shipPin(String tree, String ws, String dir) async {
  final pubspec = Process.runSync('git', [
    '-C',
    tree,
    'show',
    'HEAD:tools/mcsm/pubspec.yaml',
  ]);
  final m = RegExp(
    r'url: (\S*prismarine\S*)\n\s+path: [^\n]+\n\s+ref: ([0-9a-f]{40})',
  ).firstMatch('${pubspec.stdout}');
  if (m == null) throw StateError('corpus_ws: no prismarine pin in $tree');
  final (url, pin) = (m[1]!, m[2]!);
  final head = "git -C '$dir' symbolic-ref HEAD refs/heads/pins/$pin";
  if (await _run('ssh', [
        '-o', 'BatchMode=yes', ws, //
        "git -C '$dir' rev-parse -q --verify 'refs/heads/pins/$pin' >/dev/null 2>&1 && $head",
      ]) ==
      0) {
    return;
  }
  final config = Process.runSync('git', [
    'config',
    '--get-regexp',
    r'^url\..*\.insteadof$',
  ]);
  final source = '${config.stdout}'
      .split('\n')
      .map((l) => l.split(' '))
      .where((p) => p.length == 2 && p[1] == url)
      .map((p) => p[0].substring(4, p[0].length - '.insteadof'.length))
      .firstOrNull;
  if (source == null || !Directory(source).existsSync()) {
    throw StateError(
      'corpus_ws: $url maps to no local repository here (dart tools/pin.dart map <checkout>)',
    );
  }
  if (await _run('ssh', [
            '-o',
            'BatchMode=yes',
            ws,
            "[ -d '$dir' ] || git init -q --bare '$dir'",
          ]) !=
          0 ||
      await _run('git', [
            '-C',
            source,
            'push',
            '-q',
            '$ws:$dir',
            '$pin:refs/pins/$pin',
            '$pin:refs/heads/pins/$pin',
          ]) !=
          0 ||
      await _run('ssh', ['-o', 'BatchMode=yes', ws, head]) != 0) {
    throw StateError('corpus_ws: the ship of the pin $pin to $ws:$dir failed');
  }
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

/// The container wrapper that [_setup] writes, and the folder of the tree
/// that holds tool/corpus.dart.
const _wrap = './indocker.sh', _package = 'packages/mcsm_game';

/// Runs `corpus.dart <cmd>` in the shipped tree [name] and copies the results
/// back to [local]: a check's report, else the runs and the baseline.
/// Returns the command's exit code.
Future<int> _remote(
  String cmd,
  String name,
  List<String> args,
  String ws,
  String r,
  String local,
) async {
  final dir = '$r/data/corpus';
  final jobs = Platform.environment['CORPUS_JOBS'] ?? '16';
  Future<int> corpus(List<String> a) => _ssh(ws, [
    "cd $r && $_wrap 'cd trees/$name/$_package && "
        "CORPUS_COMMIT=${name.split('-').last} dart run tool/corpus.dart "
        "${a.join(' ')} --jobs=$jobs "
        "--exe=$r/trees/$name/bin/bundle/bin/corpus'",
  ]);
  if (cmd != 'check') {
    final code = await corpus([cmd, ...args]);
    if (code != 0) return code;
    return _run('rsync', [
      '-a',
      '$ws:$dir/runs',
      '$ws:$dir/baseline',
      '$local/',
    ]);
  }
  final remoteArgs = <String>[];
  for (final a in args) {
    if (a.startsWith('--expect=')) {
      // The expectations are a local file; the check reads a copy there.
      final remote = '$dir/expect-$name.txt';
      await _run('scp', ['-q', a.substring(9), '$ws:$remote']);
      remoteArgs.add('--expect=$remote');
    } else {
      remoteArgs.add(a);
    }
  }
  final stamp = DateTime.now()
      .toIso8601String()
      .replaceAll(RegExp(r'[-:]'), '')
      .replaceFirst('T', '-')
      .substring(0, 15);
  final out = 'checks/$name-$stamp';
  final code = await corpus(['check', ...remoteArgs, '--out=$dir/$out']);
  Directory('$local/$out').createSync(recursive: true);
  await _run('rsync', [
    '-a',
    '--exclude=*.fp.gz',
    '$ws:$dir/$out/',
    '$local/$out/',
  ]);
  stdout.writeln(
    'report: $local/$out/report.txt (fingerprints stay on the workstation: '
    '$dir/$out)',
  );
  return code;
}

/// Ships the committed head of [tree] to `<r>/trees/<name>` and builds the
/// corpus program there, unless it is built already. Returns `<name>`: the
/// tree's folder and its commit.
Future<String> _shipTree(String tree, String ws, String r) async {
  final head = Process.runSync('git', [
    '-C',
    tree,
    'rev-parse',
    '--short=8',
    'HEAD',
  ]);
  if (head.exitCode != 0) {
    throw StateError('corpus_ws: $tree is not a git tree');
  }
  final folder = Directory(
    tree,
  ).absolute.uri.pathSegments.where((s) => s.isNotEmpty).last;
  final name = '$folder-${'${head.stdout}'.trim()}';
  if (await _ssh(ws, [
        'test -x $r/trees/$name/bin/bundle/bin/corpus',
      ], quiet: true) ==
      0) {
    return name;
  }
  final archive = await Process.start('git', [
    '-C', tree, 'archive', '--format=tar', '--prefix=$name/', 'HEAD', //
  ]);
  final untar = await Process.start('ssh', [
    '-o', 'BatchMode=yes', ws, //
    'mkdir -p $r/trees && cd $r/trees && rm -rf $name && tar -xf - 2>/dev/null',
  ]);
  await archive.stdout.pipe(untar.stdin);
  await untar.exitCode;
  final built = await _ssh(ws, [
    "cd $r && $_wrap 'cd trees/$name && dart pub get >/dev/null && "
        'cd $_package && dart build cli -t tool/corpus.dart '
        "-o $r/trees/$name/bin >/dev/null'",
  ], toStderr: true);
  if (built != 0) throw StateError('corpus_ws: the build on $ws failed');
  return name;
}

Future<int> _ssh(
  String host,
  List<String> command, {
  bool quiet = false,
  bool toStderr = false,
}) => _run(
  'ssh',
  ['-o', 'BatchMode=yes', host, ...command],
  quiet: quiet,
  toStderr: toStderr,
);

/// Runs [exe] with [args] and returns its exit code. Its output goes to
/// stdout, or to stderr with [toStderr], or nowhere with [quiet].
Future<int> _run(
  String exe,
  List<String> args, {
  bool quiet = false,
  bool toStderr = false,
}) async {
  final p = await Process.start(exe, args);
  await Future.wait([
    p.stdout.forEach((b) {
      if (!quiet) (toStderr ? stderr : stdout).add(b);
    }),
    p.stderr.forEach((b) {
      if (!quiet) stderr.add(b);
    }),
  ]);
  return p.exitCode;
}

/// The overlays of [season] in the game folder [game]: the season's own and
/// each one that sits on it (the lookup's own reading of `metadata.yml`).
List<String> _seasonOverlays(String game, String season) => [
  '$game/$season',
  for (final d in Directory(game).listSync().whereType<Directory>())
    if (File('${d.path}/${SliceOverlays.metadataFile}').existsSync() &&
        SliceOverlays.of(d.path).beneath.contains('$game/$season'))
      d.path,
];
