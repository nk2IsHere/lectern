@TestOn('mac-os || linux')
library;

import 'dart:io';

import 'package:mcsm_tool/src/game/run_priority.dart';
import 'package:test/test.dart';

/// The system's priority of a run, against the system's own tools.
void main() {
  Future<int> priorityOf(int pid) async {
    final r = await Process.run('ps', ['-o', 'pri=', '-p', '$pid']);
    return int.parse('${r.stdout}'.trim());
  }

  test('macOS starts a process with the utility class', () async {
    final prefix = RunPriority.system.prefix;
    final p = await Process.start(prefix.first, [
      ...prefix.skip(1),
      'sleep',
      '30',
    ]);
    addTearDown(p.kill);
    final plain = await Process.start('sleep', ['30']);
    addTearDown(plain.kill);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(await priorityOf(p.pid), lessThan(await priorityOf(plain.pid)));
  }, testOn: 'mac-os');

  test('Linux starts a process under nice', () async {
    final prefix = RunPriority.system.prefix;
    expect(prefix.take(3), ['nice', '-n', '10']);
    final r = await Process.run(prefix.first, [
      ...prefix.skip(1),
      'sh',
      '-c',
      'ps -o ni= -p \$\$',
    ]);
    expect(int.parse('${r.stdout}'.trim()), greaterThanOrEqualTo(10));
  }, testOn: 'linux');
}
