// Releases signed with the tests' key and a local server for them.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:mcsm_update/mcsm_update.dart';

/// The seed of the tests' key, the bytes 1 to 32. No release uses it.
final testSeed = base64.encode([for (var i = 1; i <= 32; i++) i]);

/// The asset key of this computer for a bundle that is a folder.
String get hereKey => Platform.isMacOS
    ? 'macos-universal'
    : Platform.isWindows
    ? 'windows-x64'
    : 'linux-x64-tarball';

/// A tarball of a bundle folder `Lectern` of [version].
List<int> bundleTarball(String version) {
  final dir = Directory.systemTemp.createTempSync('mcsm-bundle-');
  try {
    File('${dir.path}/Lectern/data/bundle.json')
      ..createSync(recursive: true)
      ..writeAsStringSync('{"version": "$version"}');
    final tar = '${dir.path}/b.tar.gz';
    Process.runSync('tar', ['-czf', tar, '-C', dir.path, 'Lectern']);
    return File(tar).readAsBytesSync();
  } finally {
    dir.deleteSync(recursive: true);
  }
}

/// The text of a `release.json` of [version] whose asset for this computer
/// is [bytes] at [url], signed with [seed].
Future<String> releaseText(
  String version,
  List<int> bytes, {
  String? url,
  String? seed,
  int gameFormat = 1,
}) async => jsonEncode(
  await signRelease({
    'version': version,
    'gameFormat': gameFormat,
    'remakeBelow': 0,
    'migrations': const [],
    'notes': 'https://example.org/releases/$version',
    'assets': {
      hereKey: {
        'file': 'Lectern-$version-here.tar.gz',
        'size': bytes.length,
        'sha256': sha256.convert(bytes).toString(),
        'url': ?url,
      },
    },
  }, seed ?? testSeed),
);

/// A local server of [routes] that counts its requests.
final class TestServer {
  TestServer._(this.server);

  static Future<TestServer> start(Map<String, List<int>> routes) async {
    final s = TestServer._(
      await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
    );
    s.server.listen((r) async {
      s.requests++;
      final body = s.routes[r.uri.path];
      if (body == null) {
        r.response.statusCode = 404;
      } else {
        r.response.add(body);
      }
      await r.response.close();
    });
    s.routes.addAll(routes);
    return s;
  }

  final HttpServer server;
  final routes = <String, List<int>>{};
  int requests = 0;

  Uri url(String path) =>
      Uri.parse('http://${server.address.host}:${server.port}$path');
}
