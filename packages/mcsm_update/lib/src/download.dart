// The download of a release's bundle and the check of its size and SHA-256
// against the signed `release.json`.
import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'release_info.dart';

/// The ways a download or the check of a bundle ends without a bundle.
enum DownloadFailure {
  /// No connection, or the connection ended before the end of the file.
  network,

  /// The server answered with an error.
  server,

  /// No bytes came for the idle limit.
  timeout,

  /// The file's size or SHA-256 differs from the release's.
  damaged,

  /// The file could not be written.
  disk,
}

/// A download or a check that ended without a bundle.
final class DownloadError implements Exception {
  const DownloadError(this.failure, this.detail);

  final DownloadFailure failure;
  final String detail;

  @override
  String toString() => 'download: ${failure.name}: $detail';
}

/// Downloads [asset] from [url] into the folder [into] and checks its size
/// and SHA-256. [onProgress] receives the bytes received and the asset's
/// size. A download that receives nothing for [idle] stops. Returns the
/// file and throws a [DownloadError] otherwise. A partial file is deleted.
Future<File> downloadAsset(
  ReleaseAsset asset, {
  required Uri url,
  required String into,
  void Function(int received, int total)? onProgress,
  Duration idle = const Duration(seconds: 30),
  String userAgent = 'Lectern',
}) async {
  final dir = Directory(into);
  final part = File('${dir.path}/${asset.file}.part');
  final client = HttpClient()
    ..connectionTimeout = idle
    ..userAgent = userAgent;
  IOSink? sink;
  try {
    dir.createSync(recursive: true);
    final response = await (await client.getUrl(url).timeout(idle))
        .close()
        .timeout(idle);
    if (response.statusCode != HttpStatus.ok) {
      await response.drain<void>();
      throw DownloadError(
        DownloadFailure.server,
        'the server answered ${response.statusCode} for $url',
      );
    }
    sink = part.openWrite();
    final hash = _DigestSink();
    final hasher = sha256.startChunkedConversion(hash);
    var received = 0;
    await for (final chunk in response.timeout(idle)) {
      received += chunk.length;
      if (received > asset.size) {
        throw DownloadError(
          DownloadFailure.damaged,
          'the file is larger than ${asset.size} bytes',
        );
      }
      hasher.add(chunk);
      sink.add(chunk);
      onProgress?.call(received, asset.size);
    }
    await sink.close();
    sink = null;
    hasher.close();
    _checkSum(received, hash.digest.toString(), asset);
    final done = File('${dir.path}/${asset.file}');
    if (done.existsSync()) done.deleteSync();
    return part.renameSync(done.path);
  } on TimeoutException {
    throw DownloadError(DownloadFailure.timeout, 'no data came for $idle');
  } on SocketException catch (e) {
    throw DownloadError(DownloadFailure.network, '$e');
  } on HttpException catch (e) {
    throw DownloadError(DownloadFailure.network, '$e');
  } on HandshakeException catch (e) {
    throw DownloadError(DownloadFailure.network, '$e');
  } on FileSystemException catch (e) {
    throw DownloadError(DownloadFailure.disk, '$e');
  } finally {
    await sink?.close().catchError((_) {});
    client.close(force: true);
    if (part.existsSync()) part.deleteSync();
  }
}

/// Checks the size and SHA-256 of the file at [path] against [asset].
/// Throws a [DownloadError] for a file that differs.
Future<void> checkAssetFile(String path, ReleaseAsset asset) async {
  final f = File(path);
  final int size;
  final Digest digest;
  try {
    size = f.lengthSync();
    if (size != asset.size) {
      throw DownloadError(
        DownloadFailure.damaged,
        '$path has $size bytes, the release has ${asset.size}',
      );
    }
    digest = await sha256.bind(f.openRead()).single;
  } on FileSystemException catch (e) {
    throw DownloadError(DownloadFailure.disk, '$e');
  }
  _checkSum(size, digest.toString(), asset);
}

void _checkSum(int size, String hash, ReleaseAsset asset) {
  if (size != asset.size) {
    throw DownloadError(
      DownloadFailure.damaged,
      'received $size bytes, the release has ${asset.size}',
    );
  }
  if (hash != asset.sha256) {
    throw DownloadError(
      DownloadFailure.damaged,
      'the SHA-256 is $hash, the release has ${asset.sha256}',
    );
  }
}

final class _DigestSink implements Sink<Digest> {
  late Digest digest;

  @override
  void add(Digest data) => digest = data;

  @override
  void close() {}
}
