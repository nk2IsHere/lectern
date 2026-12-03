import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:mcsm_update/mcsm_update.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  final bytes = List<int>.generate(300000, (i) => i * 7 & 0xff);
  final asset = ReleaseAsset(
    file: 'Lectern-0.3.0-linux-x64.AppImage',
    size: bytes.length,
    sha256: sha256.convert(bytes).toString(),
  );
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('mcsm-update-'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('a download writes the file and reports its progress', () async {
    final s = await serve({'/b': bytes});
    addTearDown(s.close);
    final seen = <int>[];
    final f = await downloadAsset(
      asset,
      url: urlOf(s, '/b'),
      into: dir.path,
      onProgress: (got, total) {
        expect(total, bytes.length);
        seen.add(got);
      },
    );
    expect(f.readAsBytesSync(), bytes);
    expect(seen.last, bytes.length);
    expect(dir.listSync().length, 1);
  });

  test('a bundle whose SHA-256 differs is refused and deleted', () async {
    final changed = [...bytes]..[1000] ^= 1;
    final s = await serve({'/b': changed});
    addTearDown(s.close);
    await expectLater(
      downloadAsset(asset, url: urlOf(s, '/b'), into: dir.path),
      throwsA(
        isA<DownloadError>().having(
          (e) => e.failure,
          'failure',
          DownloadFailure.damaged,
        ),
      ),
    );
    expect(dir.listSync(), isEmpty);
  });

  test('a bundle of another size is refused', () async {
    final s = await serve({
      '/b': [...bytes, 0],
    });
    addTearDown(s.close);
    await expectLater(
      downloadAsset(asset, url: urlOf(s, '/b'), into: dir.path),
      throwsA(
        isA<DownloadError>().having(
          (e) => e.failure,
          'failure',
          DownloadFailure.damaged,
        ),
      ),
    );
    expect(dir.listSync(), isEmpty);
  });

  test('a slow server ends as a timeout', () async {
    final s = await serve({'/b': bytes}, delay: const Duration(seconds: 2));
    addTearDown(() => s.close(force: true));
    await expectLater(
      downloadAsset(
        asset,
        url: urlOf(s, '/b'),
        into: dir.path,
        idle: const Duration(milliseconds: 300),
      ),
      throwsA(
        isA<DownloadError>().having(
          (e) => e.failure,
          'failure',
          DownloadFailure.timeout,
        ),
      ),
    );
  });

  test('a missing file ends as a server failure', () async {
    final s = await serve({});
    addTearDown(s.close);
    await expectLater(
      downloadAsset(asset, url: urlOf(s, '/b'), into: dir.path),
      throwsA(
        isA<DownloadError>().having(
          (e) => e.failure,
          'failure',
          DownloadFailure.server,
        ),
      ),
    );
  });

  test('no server ends as a network failure', () async {
    final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final url = urlOf(s, '/b');
    await s.close();
    await expectLater(
      downloadAsset(asset, url: url, into: dir.path),
      throwsA(
        isA<DownloadError>().having(
          (e) => e.failure,
          'failure',
          DownloadFailure.network,
        ),
      ),
    );
  });

  test('a file on disk is checked as a download', () async {
    final f = File('${dir.path}/b')..writeAsBytesSync(bytes);
    await checkAssetFile(f.path, asset);
    f.writeAsBytesSync([...bytes]..[0] ^= 1);
    await expectLater(
      checkAssetFile(f.path, asset),
      throwsA(isA<DownloadError>()),
    );
  });
}
