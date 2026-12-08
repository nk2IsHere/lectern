@TestOn('windows')
library;

import 'dart:io';

import 'package:mcsm_setup/mcsm_setup.dart';
import 'package:test/test.dart';

/// Whether a process with the id [pid] runs.
bool _runs(int pid) {
  final r = Process.runSync('tasklist', ['/FI', 'PID eq $pid', '/NH']);
  return (r.stdout as String).contains(' $pid ');
}

/// The ids of the processes that [parent] started.
List<int> _children(int parent) {
  final r = Process.runSync('powershell', [
    '-NoProfile',
    '-Command',
    'Get-CimInstance Win32_Process -Filter "ParentProcessId=$parent" | '
        'ForEach-Object { \$_.ProcessId }',
  ]);
  return [
    for (final l in (r.stdout as String).split('\n')) ?int.tryParse(l.trim()),
  ];
}

void main() {
  test(
    'ending the job ends the process and the processes it started',
    () async {
      // cmd starts ping, which runs for half a minute.
      final p = await Process.start('cmd', [
        '/c',
        'ping -n 30 127.0.0.1 > nul',
      ]);
      final job = ProcessJob.of(p.pid)!;
      addTearDown(job.close);
      var kids = <int>[];
      for (var i = 0; i < 50 && kids.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        kids = _children(p.pid);
      }
      expect(kids, isNotEmpty);
      job.terminate();
      await p.exitCode.timeout(const Duration(seconds: 10));
      await Future<void>.delayed(const Duration(milliseconds: 500));
      for (final k in kids) {
        expect(_runs(k), isFalse, reason: 'process $k still runs');
      }
    },
  );

  test('a process ended alone takes its children along when they are in a '
      'job that only it holds', () async {
    // The child puts itself in a job of its own, as the tool does, then
    // starts ping.
    final script = File(
      '${Directory.systemTemp.createTempSync('job').path}/hold.dart',
    );
    addTearDown(() => script.parent.deleteSync(recursive: true));
    script.writeAsStringSync('''
import 'dart:io';
import 'package:mcsm_setup/mcsm_setup.dart';
Future<void> main() async {
  ProcessJob.holdChildren();
  await Process.start('ping', ['-n', '30', '127.0.0.1']);
  stdout.writeln('started');
  await Future<void>.delayed(const Duration(seconds: 30));
}
''');
    final p = await Process.start(Platform.resolvedExecutable, [
      // The workspace's package config, from the package's folder.
      '--packages=${File('../../.dart_tool/package_config.json').absolute.path}',
      script.path,
    ]);
    await p.stdout.first.timeout(const Duration(seconds: 60));
    final kids = _children(p.pid);
    expect(kids, isNotEmpty);
    p.kill();
    await p.exitCode.timeout(const Duration(seconds: 10));
    await Future<void>.delayed(const Duration(milliseconds: 500));
    for (final k in kids) {
      expect(_runs(k), isFalse, reason: 'process $k still runs');
    }
  });
}
