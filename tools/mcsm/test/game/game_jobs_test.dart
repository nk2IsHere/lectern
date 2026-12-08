@TestOn('!windows')
library;

import 'dart:io';
import 'dart:math';

import 'package:mcsm_tool/src/game/game_jobs.dart';
import 'package:prismarine_jobs/prismarine_jobs.dart';
import 'package:test/test.dart';

void main() {
  test(
    'each name runs once, at most jobs at once, and failures are named',
    () async {
      final dir = Directory.systemTemp.createTempSync('jobs');
      addTearDown(() => dir.deleteSync(recursive: true));
      // The stand-in tool marks itself running, holds a moment, counts the
      // others running beside it and fails for the name "bad".
      final script = File('${dir.path}/tool.sh')
        ..writeAsStringSync(r'''
name=$1; d=$2
touch "$d/run.$name"; sleep 0.3
echo "seen $(ls "$d" | grep -c '^run\.') $name"
echo "progress: 0/1 $name slicing"
echo "game: up to date at x"
rm "$d/run.$name"
[ "$name" != bad ]
''');
      final out = StringBuffer(), progress = <String>[];
      final ended = <String, bool>{};
      final lost = await runEach(
        ['a', 'b', 'bad', 'c', 'd'],
        (n) => [n, dir.path],
        jobs: 2,
        out: out,
        progress: progress.add,
        onEnd: (n, ok) => ended[n] = ok,
        command: ['sh', script.path],
      );
      expect(lost, {'bad'});
      expect(ended, {'a': true, 'b': true, 'bad': false, 'c': true, 'd': true});
      final seen = RegExp(r'seen (\d+) (\w+)').allMatches(out.toString());
      expect([for (final m in seen) m.group(2)]..sort(), [
        'a',
        'b',
        'bad',
        'c',
        'd',
      ]);
      expect(seen.every((m) => int.parse(m.group(1)!) <= 2), isTrue);
      expect(progress..sort(), [
        'a slicing',
        'b slicing',
        'bad slicing',
        'c slicing',
        'd slicing',
      ]);
      expect(out.toString(), contains('c: up to date at x'));
    },
  );

  test('a tool that cannot start fails its names', () async {
    final out = StringBuffer();
    final ended = <String, bool>{};
    final lost = await runEach(
      ['a'],
      (n) => [n],
      jobs: 3,
      out: out,
      progress: (_) {},
      onEnd: (n, ok) => ended[n] = ok,
      command: ['/no/such/tool'],
    );
    expect(lost, {'a'});
    expect(ended, {'a': false});
    expect(out.toString(), contains('could not start'));
  });

  test('the default follows the processors and the free memory', () {
    MemoryReadings m({int? available, int? cgroup}) => MemoryReadings(
      physicalMb: 16384,
      processMb: 100,
      availableMb: available,
      cgroupRoomMb: cgroup,
    );
    final cores = Platform.numberOfProcessors - 1;
    // 16 GB with nothing said of what is free: half of it, 3 jobs.
    expect(defaultJobs(memory: m()), min(cores, 3).clamp(1, 16));
    // 40 GB free on Linux: the processors decide.
    expect(defaultJobs(memory: m(available: 40960)), min(cores, 19));
    // A cgroup with 5 GB of room: one job beside the system's share.
    expect(defaultJobs(memory: m(available: 40960, cgroup: 5120)), 1);
    // Short of memory: still one.
    expect(defaultJobs(memory: m(available: 1024)), 1);
  });
}
