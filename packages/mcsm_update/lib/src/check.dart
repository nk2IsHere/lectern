// The check for a new release with one request for the latest release's
// signed `release.json`.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'release_info.dart';
import 'version.dart';

/// The repository whose GitHub releases carry the player.
const releaseRepository = 'nk2IsHere/lectern';

/// The Ed25519 public keys in base64 whose signature of `release.json` the
/// player takes. The private key is in the private repository's
/// `secrets/release.env`.
const releaseKeys = ['n+u7310/NDz4O9k3tpRms2U4OSGwjppxQI4FPpVGs+U='];

/// The address of the latest release's `release.json`. `MCSM_UPDATE_URL`
/// replaces it, such as for a check against a local server.
Uri latestReleaseUrl({Map<String, String>? environment}) => Uri.parse(
  (environment ?? Platform.environment)['MCSM_UPDATE_URL'] ??
      'https://github.com/$releaseRepository/releases/latest/download/'
          'release.json',
);

/// The ways a check ends without a release to compare.
enum CheckFailure {
  /// No connection to the server.
  network,

  /// The server answered with an error, such as 404 while the repository
  /// is private.
  server,

  /// The server did not answer in time.
  timeout,

  /// The file is not a `release.json` or its signature does not match.
  signature,
}

/// The end of a check. It holds the [release], with [newer] set when it is
/// newer than the player, or a [failure].
final class CheckResult {
  const CheckResult.release(ReleaseInfo this.release, {required this.newer})
    : failure = null;
  const CheckResult.failed(CheckFailure this.failure)
    : release = null,
      newer = false;

  final ReleaseInfo? release;
  final bool newer;
  final CheckFailure? failure;
}

/// The longest `release.json` that a check reads.
const _maxReleaseBytes = 1 << 20;

/// Fetches the `release.json` at [url], checks its signature against
/// [keys] and compares its version with [current]. A request takes at most
/// [timeout]. [userAgent] is the request's `User-Agent`.
Future<CheckResult> checkForUpdate({
  required Uri url,
  required PlayerVersion current,
  List<String> keys = releaseKeys,
  Duration timeout = const Duration(seconds: 20),
  String userAgent = 'Lectern',
}) async {
  final client = HttpClient()
    ..connectionTimeout = timeout
    ..userAgent = userAgent;
  try {
    final text = await _fetch(client, url).timeout(timeout);
    if (text == null) return const CheckResult.failed(CheckFailure.server);
    final info = await ReleaseInfo.verified(text, keys);
    if (info == null) return const CheckResult.failed(CheckFailure.signature);
    return CheckResult.release(info, newer: info.version > current);
  } on TimeoutException {
    return const CheckResult.failed(CheckFailure.timeout);
  } on SocketException {
    return const CheckResult.failed(CheckFailure.network);
  } on HttpException {
    return const CheckResult.failed(CheckFailure.network);
  } on HandshakeException {
    return const CheckResult.failed(CheckFailure.network);
  } finally {
    client.close(force: true);
  }
}

Future<String?> _fetch(HttpClient client, Uri url) async {
  final request = await client.getUrl(url);
  final response = await request.close();
  if (response.statusCode != HttpStatus.ok) {
    await response.drain<void>();
    return null;
  }
  final bytes = <int>[];
  await for (final chunk in response) {
    bytes.addAll(chunk);
    if (bytes.length > _maxReleaseBytes) return null;
  }
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return null;
  }
}
