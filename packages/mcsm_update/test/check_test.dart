import 'dart:convert';
import 'dart:io';

import 'package:mcsm_update/mcsm_update.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  late List<String> keys;
  setUpAll(() async => keys = [await publicKeyOf(testSeed)]);

  Future<CheckResult> check(
    HttpServer s, {
    String path = '/release.json',
    Duration? timeout,
  }) => checkForUpdate(
    url: urlOf(s, path),
    current: const PlayerVersion(0, 2, 0),
    keys: keys,
    timeout: timeout ?? const Duration(seconds: 5),
  );

  for (final (version, newer) in [
    ('0.3.0', true),
    ('0.2.0', false),
    ('0.1.5', false),
  ]) {
    test(
      'a release of $version is ${newer ? '' : 'not '}newer than 0.2.0',
      () async {
        final s = await serve({
          '/release.json': utf8.encode(await signedRelease(version)),
        });
        addTearDown(s.close);
        final r = await check(s);
        expect(r.failure, isNull);
        expect(r.release!.version.toString(), version);
        expect(r.newer, newer);
      },
    );
  }

  test('a missing file ends as a server failure', () async {
    final s = await serve({});
    addTearDown(s.close);
    expect((await check(s)).failure, CheckFailure.server);
  });

  test('no server ends as a network failure', () async {
    final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final url = urlOf(s, '/release.json');
    await s.close();
    final r = await checkForUpdate(
      url: url,
      current: const PlayerVersion(0, 2, 0),
      keys: keys,
    );
    expect(r.failure, CheckFailure.network);
  });

  test('a slow server ends as a timeout', () async {
    final s = await serve({
      '/release.json': utf8.encode(await signedRelease('0.3.0')),
    }, delay: const Duration(seconds: 2));
    addTearDown(() => s.close(force: true));
    final clock = Stopwatch()..start();
    final r = await check(s, timeout: const Duration(milliseconds: 300));
    expect(r.failure, CheckFailure.timeout);
    expect(clock.elapsed, lessThan(const Duration(seconds: 2)));
  });

  test('a file signed by another key ends as a signature failure', () async {
    final s = await serve({
      '/release.json': utf8.encode(await signedRelease('0.3.0')),
    });
    addTearDown(s.close);
    final r = await checkForUpdate(
      url: urlOf(s, '/release.json'),
      current: const PlayerVersion(0, 2, 0),
    );
    expect(r.failure, CheckFailure.signature);
  });

  test('MCSM_UPDATE_URL replaces the release address', () {
    expect(
      latestReleaseUrl(environment: {}).path,
      endsWith('/releases/latest/download/release.json'),
    );
    expect(
      latestReleaseUrl(
        environment: {'MCSM_UPDATE_URL': 'http://127.0.0.1:1/r.json'},
      ).toString(),
      'http://127.0.0.1:1/r.json',
    );
  });
}
