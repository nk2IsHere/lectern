// Runs test/native/s2/probe.lua in mcsm_lua and writes or compares its sections:
//   dart run tool/s2_probe.dart <out dir> [--profile=minecraft2|gameApp|stock]
//       [--oracle=<dir of the exe's <section>.txt>] [--hashes] [section...]
// With --oracle each section is compared line by line with the exe's output
// (written through the S2 harness by the probe driver in the evidence
// folder) and the first differing lines are printed; the exit code is the
// number of sections that differ. --hashes prints each oracle section's
// fingerprint for test/native/s2_profile_test.dart.
import 'dart:io';

import 'package:mcsm_lua/mcsm_lua.dart';

import '../test/native/s2/probe_runner.dart';

void main(List<String> args) {
  final opts = {
    for (final a in args.where((a) => a.startsWith('--')))
      a.substring(2).split('=').first: a.contains('=')
          ? a.substring(a.indexOf('=') + 1)
          : '',
  };
  final pos = args.where((a) => !a.startsWith('--')).toList();
  if (pos.isEmpty) {
    stderr.writeln(
      'usage: s2_probe.dart <out dir> [--profile=..] [--oracle=<dir>] '
      '[--hashes] [section...]',
    );
    exit(64);
  }
  final profile = LuaProfile.values.byName(opts['profile'] ?? 'minecraft2');
  final sections = pos.length > 1 ? pos.sublist(1) : probeSections;
  final out = Directory(pos[0])..createSync(recursive: true);
  final probe = Platform.script
      .resolve('../test/native/s2/probe.lua')
      .toFilePath();
  final ours = runProbe(profile, sections, probe);
  final oracle = opts['oracle'];
  var differ = 0;
  for (final s in sections) {
    File('${out.path}/$s.txt').writeAsStringSync('${ours[s]}\n');
    if (oracle == null) continue;
    final f = File('$oracle/$s.txt');
    if (!f.existsSync()) {
      stdout.writeln('$s: no oracle output');
      continue;
    }
    final exe = f.readAsStringSync().trimRight();
    if (opts.containsKey('hashes')) stdout.writeln("'$s': '${fnv64(exe)}',");
    final a = exe.split('\n');
    final b = ours[s]!.trimRight().split('\n');
    var shown = 0, count = 0;
    for (var i = 0; i < a.length || i < b.length; i++) {
      final x = i < a.length ? a[i] : '<none>';
      final y = i < b.length ? b[i] : '<none>';
      if (x == y) continue;
      count++;
      if (shown++ < 12) stdout.writeln('$s:${i + 1}\n  exe  $x\n  ours $y');
    }
    stdout.writeln(
      '$s: ${count == 0 ? 'same' : '$count lines differ'} (${a.length} lines)',
    );
    if (count > 0) differ++;
  }
  exit(differ);
}
