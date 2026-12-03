import 'dart:io';

import 'package:mcsm_update/mcsm_update.dart';
import 'package:test/test.dart';

void main() {
  late Directory root;
  late String installed, versions, updates;
  setUp(() {
    root = Directory.systemTemp.createTempSync('mcsm-swap-');
    installed = '${root.path}/apps/Lectern';
    versions = '${root.path}/data/versions';
    updates = '${root.path}/data/updates';
    _bundle(installed, '0.1.0');
    _bundle('$updates/0.2.0/bundle/Lectern', '0.2.0');
  });
  tearDown(() => root.deleteSync(recursive: true));

  test(
    'an update keeps the old bundle and a go back swaps them again',
    () async {
      final log = <String>[];
      expect(
        await swapBundle(
          from: '$updates/0.2.0/bundle/Lectern',
          into: installed,
          keep: '$versions/0.1.0',
          log: log.add,
        ),
        0,
      );
      expect(_version(installed), '0.2.0');
      expect(_version('$versions/0.1.0/Lectern'), '0.1.0');
      expect(log.last, 'self-update: done');

      expect(
        await swapBundle(
          from: '$versions/0.1.0/Lectern',
          into: installed,
          keep: '$versions/0.2.0',
          log: log.add,
        ),
        0,
      );
      expect(_version(installed), '0.1.0');
      expect(_version('$versions/0.2.0/Lectern'), '0.2.0');
      expect(Directory('$versions/0.1.0').existsSync(), isFalse);
    },
  );

  test('the folder of versions keeps one version', () async {
    _bundle('$versions/0.0.9/Lectern', '0.0.9');
    await swapBundle(
      from: '$updates/0.2.0/bundle/Lectern',
      into: installed,
      keep: '$versions/0.1.0',
      log: (_) {},
    );
    expect(Directory(versions).listSync().map((e) => e.path.split('/').last), [
      '0.1.0',
    ]);
  });

  test('a missing new bundle changes nothing', () async {
    final r = await swapBundle(
      from: '$updates/0.3.0/bundle/Lectern',
      into: installed,
      keep: '$versions/0.1.0',
      log: (_) {},
    );
    expect(r, 1);
    expect(_version(installed), '0.1.0');
  });

  test('a single file such as an AppImage swaps', () async {
    final image = '${root.path}/apps/Lectern.AppImage';
    File(image).writeAsStringSync('0.1.0');
    final next = '$updates/0.2.0/bundle/Lectern.AppImage';
    File(next).writeAsStringSync('0.2.0');
    await swapBundle(
      from: next,
      into: image,
      keep: '$versions/0.1.0',
      log: (_) {},
    );
    expect(File(image).readAsStringSync(), '0.2.0');
    expect(
      File('$versions/0.1.0/Lectern.AppImage').readAsStringSync(),
      '0.1.0',
    );
  });

  test('the swap waits for the player to end, at most its limit', () async {
    final p = await _sleep(1);
    final clock = Stopwatch()..start();
    expect(
      await waitForExit(p.pid, limit: const Duration(seconds: 10)),
      isTrue,
    );
    expect(clock.elapsed, greaterThan(const Duration(milliseconds: 500)));
    final q = await _sleep(5);
    addTearDown(q.kill);
    expect(
      await waitForExit(q.pid, limit: const Duration(milliseconds: 300)),
      isFalse,
    );
    final r = await swapBundle(
      from: '$updates/0.2.0/bundle/Lectern',
      into: installed,
      keep: '$versions/0.1.0',
      waitPid: q.pid,
      waitLimit: const Duration(milliseconds: 300),
      log: (_) {},
    );
    expect(r, 1);
    expect(_version(installed), '0.1.0');
  });
}

Future<Process> _sleep(int seconds) => Platform.isWindows
    ? Process.start('powershell', [
        '-NoProfile',
        '-Command',
        'Start-Sleep -Seconds $seconds',
      ])
    : Process.start('sleep', ['$seconds']);

void _bundle(String dir, String version) {
  File('$dir/data/bundle.json')
    ..createSync(recursive: true)
    ..writeAsStringSync('{"version": "$version"}');
}

String _version(String dir) => RegExp(
  r'"version": "([^"]+)"',
).firstMatch(File('$dir/data/bundle.json').readAsStringSync())![1]!;
