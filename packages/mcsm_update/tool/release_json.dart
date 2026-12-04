// Writes and signs release.json for the bundles of one release with the key
// in LECTERN_RELEASE_KEY. Run it at the repository root after dart pub get.
// Usage --help.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:mcsm_update/mcsm_update.dart';

const usage = '''
dart run packages/mcsm_update/tool/release_json.dart --bundles=<folder> [options]

Writes <folder>/release.json for the bundles in <folder>, the files that
tools/release wrote, and signs it with the Ed25519 seed in the environment
variable LECTERN_RELEASE_KEY.

  --fetch           downloads the bundles of the GitHub release of --tag into
                    <folder> first, a draft too, with the GitHub CLI
  --upload          uploads release.json to the GitHub release of --tag
  --tag=<tag>       the release's tag on GitHub, v<version> by default
  --mcsm=<tool>     the mcsm tool whose `game migrations --json` gives the
                    registry, a bundle's own. The default runs the checkout's
  --version=<v>     the player's version, the checkout's by default
  --download=<url>  the address that the bundles are downloaded from in place
                    of the release's, such as a local server for a check
  --out=<file>      the file to write, <folder>/release.json by default
  --repo=<folder>   the mcsm checkout, the current folder by default''';

/// The bundles of a release by their asset key, from the end of their names.
const suffixes = {
  'macos-universal': '-macos.dmg',
  'windows-x64': '-windows-x64.zip',
  'windows-arm64': '-windows-arm64.zip',
  'linux-x64': '-linux-x64.AppImage',
  'linux-arm64': '-linux-arm64.AppImage',
  'linux-x64-tarball': '-linux-x64.tar.gz',
  'linux-arm64-tarball': '-linux-arm64.tar.gz',
};

Future<void> main(List<String> args) async {
  final o = <String, String>{};
  for (final a in args) {
    final m = RegExp(r'^--(\w+)(?:=(.*))?$').firstMatch(a);
    if (m == null || a == '--help') {
      stderr.writeln(usage);
      exit(a == '--help' ? 0 : 64);
    }
    o[m[1]!] = m[2] ?? '';
  }
  final bundles = o['bundles'];
  if (bundles == null || bundles.isEmpty) {
    stderr.writeln(usage);
    exit(64);
  }
  final seed = Platform.environment['LECTERN_RELEASE_KEY'] ?? '';
  if (seed.isEmpty) {
    stderr.writeln('release-json: LECTERN_RELEASE_KEY is not set.');
    exit(1);
  }
  final repo = o['repo'] ?? Directory.current.path;
  final app = '$repo/apps/mcsm_player';
  if (!File('$app/pubspec.yaml').existsSync()) {
    stderr.writeln('release-json: $repo is not an mcsm checkout; give --repo.');
    exit(64);
  }
  final pubspec = File('$app/pubspec.yaml').readAsStringSync();
  final version =
      o['version'] ??
      RegExp(r'^version: *([0-9.]+)', multiLine: true).firstMatch(pubspec)![1]!;
  final engine = RegExp(
    r'^engine: *(\S+)',
    multiLine: true,
  ).firstMatch(File('$app/prismarine.yaml').readAsStringSync())![1]!;
  final tag = o['tag'] ?? 'v$version';
  final base = 'https://github.com/$releaseRepository/releases';

  if (o.containsKey('fetch')) {
    Directory(bundles).createSync(recursive: true);
    await _must('gh', [
      'release', 'download', tag, '-R', releaseRepository, '-D', bundles, //
      '--skip-existing',
      for (final s in suffixes.values) ...['-p', '*$s', '-p', '*$s.sha256'],
    ]);
  }

  final assets = <String, Object?>{};
  for (final f in Directory(bundles).listSync().whereType<File>()) {
    final name = f.uri.pathSegments.last;
    for (final MapEntry(:key, value: suffix) in suffixes.entries) {
      if (!name.endsWith(suffix) || !name.contains('-$version-')) continue;
      final hash = (await sha256.bind(f.openRead()).single).toString();
      final side = File('${f.path}.sha256');
      if (side.existsSync() && !side.readAsStringSync().startsWith(hash)) {
        stderr.writeln('release-json: $name differs from its .sha256 file.');
        exit(1);
      }
      assets[key] = {
        'file': name,
        'size': f.lengthSync(),
        'sha256': hash,
        'url': '${o['download'] ?? '$base/download/$tag'}/$name',
      };
    }
  }
  if (assets.isEmpty) {
    stderr.writeln('release-json: no bundles of $version in $bundles.');
    exit(1);
  }

  final tool = o['mcsm'];
  final m = tool != null
      ? await Process.run(tool, ['game', 'migrations', '--json'])
      : await Process.run(Platform.resolvedExecutable, [
          'run',
          'bin/mcsm.dart',
          'game',
          'migrations',
          '--json',
        ], workingDirectory: '$repo/tools/mcsm');
  if (m.exitCode != 0) {
    stderr.writeln(
      'release-json: mcsm game migrations --json failed: ${m.stderr}',
    );
    exit(1);
  }
  final out = '${m.stdout}';
  final registry =
      jsonDecode(out.substring(out.indexOf('{'))) as Map<String, Object?>;

  final now = DateTime.now().toUtc();
  final signed = await signRelease({
    'version': version,
    'date':
        '${now.year}-${'${now.month}'.padLeft(2, '0')}-'
        '${'${now.day}'.padLeft(2, '0')}',
    'engine': engine,
    'gameFormat': registry['gameFormat'],
    'remakeBelow': registry['remakeBelow'],
    'migrations': registry['migrations'],
    'notes': '$base/tag/$tag',
    'assets': assets,
  }, seed);
  final text = const JsonEncoder.withIndent('  ').convert(signed);
  if (await ReleaseInfo.verified(text, releaseKeys) == null) {
    stderr.writeln(
      'release-json: the key of LECTERN_RELEASE_KEY is not in releaseKeys of '
      'packages/mcsm_update/lib/src/check.dart.',
    );
    exit(1);
  }
  final file = File(o['out'] ?? '$bundles/release.json')
    ..writeAsStringSync('$text\n');
  stdout.writeln(
    'release-json: ${file.path}, $version with ${assets.keys.join(', ')}',
  );
  if (o.containsKey('upload')) {
    await _must('gh', [
      'release', 'upload', tag, file.path, '-R', releaseRepository, //
      '--clobber',
    ]);
    stdout.writeln('release-json: uploaded to the release $tag');
  }
}

Future<void> _must(String exe, List<String> args) async {
  final p = await Process.start(exe, args, mode: ProcessStartMode.inheritStdio);
  final code = await p.exitCode;
  if (code != 0) {
    stderr.writeln('release-json: $exe ${args.take(2).join(' ')} failed.');
    exit(code);
  }
}
