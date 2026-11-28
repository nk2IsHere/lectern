// The treehouse D1 reference for "unchanged" checks (docs/areas/testing.md).
//
//   dart apps/mcsm_player/tool/d1_check.dart make <out dir> [<player>] [<source tree>]
//   dart apps/mcsm_player/tool/d1_check.dart compare <reference dir> <new dir>
//
// make captures the treehouse seed scene at 1/60 s frames (seed
// fixedTimeSeed, the footage's pick in d1_pick.json) with the release
// player, by default the one that `prismarine build` made in the repository,
// then writes the route fingerprint from the source tree, the repository by
// default. compare checks the events, the audio and the fingerprint byte for
// byte and every frame, and counts the pixels of a frame that differs; a
// frame that differs on at most [_edgeNoise] pixels passes, reported (S1's
// skinned draws skinned once vary on a few silhouette pixels from run to run,
// which the owner judged unnoticeable, 2026-11-28; one-builder spec, "Open").
// The slice is MCSM_D1_SLICE, else adv_forestTreehouse of the data folder. A
// worktree has no data folder of its own, so export MCSM_DATA there.
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

/// The differing pixels a frame may have and still pass.
const _edgeNoise = 64;

const _times =
    '1,2.5,4,5.5,7,8.5,10,10.53,11.5,13,14.5,16,17.5,19,21,26,29,33,37,40,43,'
    '48,53,60';

Future<void> main(List<String> args) async {
  switch (args) {
    case ['make', final out, ...final rest] when rest.length <= 2:
      exit(await _make(out, rest.elementAtOrNull(0), rest.elementAtOrNull(1)));
    case ['compare', final a, final b]:
      exit(_compare(a, b));
    default:
      stderr.writeln(
        'usage: d1_check.dart make <out> [<player>] [<source tree>] | '
        'compare <reference> <new>',
      );
      exit(2);
  }
}

Future<int> _make(String outArg, String? player, String? source) async {
  final repo = mcsmRepo();
  final tool = File(Platform.script.toFilePath()).parent.path;
  final slice =
      Platform.environment['MCSM_D1_SLICE'] ??
      convertedSlice('adv_forestTreehouse');
  if (!File('$slice/manifest.json').existsSync()) {
    stderr.writeln(
      'd1_check: no slice at $slice (set MCSM_DATA or MCSM_D1_SLICE)',
    );
    return 2;
  }
  final app =
      player ??
      '$repo/apps/mcsm_player/build/macos/Build/Products/Release/'
          'mcsm_player.app/Contents/MacOS/mcsm_player';
  final src = source ?? repo!;
  final out = Directory(outArg)..createSync(recursive: true);
  final log = File('${out.path}/capture.log').openWrite();
  final p = await Process.start(app, [
    '--background=on',
    '--saves=off',
    '--slice=$slice',
    '--scene=adv_forestTreehouse',
    '--input=$tool/d1_pick.json',
    '--capture=${out.absolute.path}',
    '--at=$_times',
  ]);
  final streams = [
    p.stdout.listen(log.add).asFuture<void>(),
    p.stderr.listen(log.add).asFuture<void>(),
  ];
  var timedOut = false;
  final code = await p.exitCode.timeout(
    const Duration(seconds: 900),
    onTimeout: () {
      timedOut = true;
      p.kill();
      return 124;
    },
  );
  await Future.wait(
    streams,
  ).timeout(const Duration(seconds: 10), onTimeout: () => const []);
  await log.close();
  if (timedOut) {
    stdout.writeln('d1_check: capture timed out');
    return 124;
  }
  if (code != 0) {
    stdout.writeln('d1_check: the player exited with $code; see capture.log');
    return code;
  }
  final sum = sha256.convert(File('$slice/manifest.json').readAsBytesSync());
  File(
    '${out.path}/slice.txt',
  ).writeAsStringSync('${sum.toString().substring(0, 16)}\n');
  final bench = await Process.run(Platform.resolvedExecutable, [
    'run',
    'tool/route_bench.dart',
    'seed',
    '--slice=$slice',
    '--until=40',
    '--fingerprint=${out.absolute.path}/fingerprint.txt',
  ], workingDirectory: '$src/packages/mcsm_game');
  File(
    '${out.path}/route_bench.log',
  ).writeAsStringSync('${bench.stdout}${bench.stderr}');
  final head = Process.runSync('git', [
    '-C',
    src,
    'rev-parse',
    '--short',
    'HEAD',
  ]);
  if (head.exitCode == 0) {
    File('${out.path}/commit.txt').writeAsStringSync('${head.stdout}');
  }
  final frames = out
      .listSync()
      .where((e) => e.uri.pathSegments.last.startsWith('frame_'))
      .length;
  stdout.writeln(
    'd1_check: reference in ${out.absolute.path} ($frames frames)',
  );
  return 0;
}

int _compare(String a, String b) {
  String text(String dir, String name) {
    final f = File('$dir/$name');
    return f.existsSync() ? f.readAsStringSync() : '';
  }

  if (text(a, 'slice.txt') != text(b, 'slice.txt')) {
    stdout.writeln(
      'slice differs: ${text(a, 'slice.txt').trim()} vs ${text(b, 'slice.txt').trim()}',
    );
  }
  var same = true;
  for (final name in ['events.jsonl', 'audio.wav', 'fingerprint.txt']) {
    final equal = _sameBytes('$a/$name', '$b/$name');
    stdout.writeln('${equal ? 'same    ' : 'DIFFERS '} $name');
    same &= equal;
  }
  final frames =
      Directory(a)
          .listSync()
          .map((e) => e.uri.pathSegments.last)
          .where((n) => n.startsWith('frame_') && n.endsWith('.png'))
          .toList()
        ..sort();
  var noisy = 0;
  for (final n in frames) {
    if (_sameBytes('$a/$n', '$b/$n')) continue;
    final (line, count) = _pixels('$a/$n', '$b/$n', n);
    if (count != null && count <= _edgeNoise) {
      noisy++;
      stdout.writeln('noise    ${line.substring(9)}');
      continue;
    }
    same = false;
    stdout.writeln(line);
  }
  stdout.writeln(
    !same
        ? 'd1_check: differs'
        : noisy == 0
        ? 'd1_check: identical'
        : 'd1_check: identical but for edge noise in $noisy frames '
              '(at most $_edgeNoise pixels each)',
  );
  return same ? 0 : 1;
}

bool _sameBytes(String a, String b) {
  final fa = File(a), fb = File(b);
  if (!fa.existsSync() || !fb.existsSync()) return false;
  if (fa.lengthSync() != fb.lengthSync()) return false;
  final x = fa.readAsBytesSync(), y = fb.readAsBytesSync();
  for (var i = 0; i < x.length; i++) {
    if (x[i] != y[i]) return false;
  }
  return true;
}

/// The share of differing pixels and the largest difference of the frames
/// [a] and [b], and their count, counted by Python with numpy and PIL
/// (MCSM_PY, else the anaconda Python of the research scripts, else
/// python3). Without them the line only names the frame, with no count.
(String, int?) _pixels(String a, String b, String name) {
  const script = '''
import sys, numpy as np
from PIL import Image
x = np.asarray(Image.open(sys.argv[1]).convert('RGB')).astype(int)
y = np.asarray(Image.open(sys.argv[2]).convert('RGB')).astype(int)
d = np.abs(x - y).max(axis=2)
print('%d DIFFERS  %s: %d pixels (%.3f %%), max %d' % ((d > 0).sum(), sys.argv[3], (d > 0).sum(), 100 * (d > 0).mean(), d.max()))
''';
  final py = [
    ?Platform.environment['MCSM_PY'],
    '/opt/anaconda3/bin/python',
    'python3',
  ].firstWhere((p) => !p.startsWith('/') || File(p).existsSync());
  try {
    final r = Process.runSync(py, ['-I', '-c', script, a, b, name]);
    if (r.exitCode == 0) {
      final out = '${r.stdout}'.trim();
      final at = out.indexOf(' ');
      return (out.substring(at + 1), int.tryParse(out.substring(0, at)));
    }
  } on ProcessException {
    // No Python: the line names the frame only.
  }
  return ('DIFFERS  $name', null);
}
