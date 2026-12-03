import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:mcsm_update/mcsm_update.dart';

/// The seed of the tests' key, the bytes 1 to 32. No release uses it.
final testSeed = base64.encode([for (var i = 1; i <= 32; i++) i]);

/// A `release.json` of [version] for one asset of [bytes] under [key],
/// signed with [testSeed].
Future<String> signedRelease(
  String version, {
  List<int> bytes = const [1, 2, 3],
  String key = 'linux-x64',
  String file = 'Lectern.AppImage',
  String? url,
}) async {
  final json = await signRelease({
    'version': version,
    'date': '2026-12-03',
    'gameFormat': 1,
    'remakeBelow': 0,
    'migrations': [
      {'from': 0, 'to': 1, 'kind': 'mark', 'why': 'test'},
    ],
    'notes': 'https://example.org/notes',
    'assets': {
      key: {
        'file': file,
        'size': bytes.length,
        'sha256': sha256.convert(bytes).toString(),
        'url': ?url,
      },
    },
  }, testSeed);
  return jsonEncode(json);
}

/// A local HTTP server that answers each path of [routes] with its bytes,
/// after [delay].
Future<HttpServer> serve(
  Map<String, List<int>> routes, {
  Duration delay = Duration.zero,
  int status = 200,
}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((r) async {
    await Future<void>.delayed(delay);
    final body = routes[r.uri.path];
    if (body == null || status != 200) {
      r.response.statusCode = body == null ? 404 : status;
    } else {
      r.response.contentLength = body.length;
      r.response.add(body);
    }
    await r.response.close();
  });
  return server;
}

Uri urlOf(HttpServer s, String path) =>
    Uri.parse('http://${s.address.host}:${s.port}$path');
