import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

/// [dir]'s files, as paths under it with `/`, sorted, and its empty
/// folders as `<path>/`. Links are not followed.
List<String> listFiles(String dir) {
  final base = Directory(dir).absolute.path;
  final out = <String>[];
  for (final f in Directory(
    base,
  ).listSync(recursive: true, followLinks: false)) {
    final rel = f.path.substring(base.length + 1).replaceAll('\\', '/');
    if (f is File) {
      out.add(rel);
    } else if (f is Directory && f.listSync().isEmpty) {
      out.add('$rel/');
    }
  }
  return out..sort();
}

/// The SHA-256 (hex) of each of [paths], hashed on several isolates.
Future<List<String>> hashFiles(List<String> paths) =>
    hashGameFiles([for (final p in paths) GameFile.file(p)]);

/// The SHA-256 (hex) of each of [files], files on disk or entries of
/// archives, hashed on several isolates. Each isolate takes a run of
/// neighbours in the order of [diskOrder] with a like share of the bytes,
/// which a hard disk reads with few seeks.
Future<List<String>> hashGameFiles(List<GameFile> files) async {
  if (files.isEmpty) return const [];
  final workers = (Platform.numberOfProcessors - 2).clamp(1, 8);
  final parts = diskRuns(files, workers);
  final results = await Future.wait([
    for (final part in parts)
      if (part.isNotEmpty)
        Isolate.run(() => [for (final i in part) hashGameFile(files[i])]),
  ]);
  final out = List.filled(files.length, '');
  var r = 0;
  for (final part in parts) {
    if (part.isEmpty) continue;
    final hashes = results[r++];
    for (var k = 0; k < part.length; k++) {
      out[part[k]] = hashes[k];
    }
  }
  return out;
}

/// The indexes of [files] in the order of their place on disk, an archive's
/// entries by their index, which the archive writer lays out in that order.
List<int> diskOrder(List<GameFile> files) =>
    List.generate(files.length, (i) => i)..sort((a, b) {
      final c = files[a].path.compareTo(files[b].path);
      return c != 0 ? c : files[a].entry.compareTo(files[b].entry);
    });

/// [files] in [diskOrder] cut into at most [n] runs of neighbours with a
/// like share of the bytes, as indexes into [files].
List<List<int>> diskRuns(List<GameFile> files, int n) {
  final order = diskOrder(files);
  final sizes = [for (final f in files) f.length + 4096];
  final total = sizes.fold(0, (a, b) => a + b);
  final runs = [<int>[]];
  var load = 0;
  for (final i in order) {
    if (load >= total * runs.length / n && runs.length < n) runs.add([]);
    runs.last.add(i);
    load += sizes[i];
  }
  return runs;
}

/// The SHA-256 (hex) of [f]: a file on disk read in 4 MB pieces, an
/// archive's entry read whole.
String hashGameFile(GameFile f) =>
    f.packed ? sha256.convert(f.bytes()).toString() : hashFile(f.path);

/// Returns true when [a] and [b] hold the same bytes: their lengths first,
/// the CRCs of two archives' entries next, then the bytes.
bool sameGameFile(GameFile a, GameFile b) {
  if (a.length != b.length) return false;
  if (a.packed && b.packed && a.crc != b.crc) {
    return false;
  }
  final x = a.bytes(), y = b.bytes();
  for (var i = 0; i < x.length; i++) {
    if (x[i] != y[i]) return false;
  }
  return true;
}

/// The SHA-256 (hex) of the file at [path], read in 4 MB pieces.
String hashFile(String path) {
  final sink = _DigestSink();
  final input = sha256.startChunkedConversion(sink);
  final f = File(path).openSync();
  try {
    final buf = Uint8List(1 << 22);
    while (true) {
      final n = f.readIntoSync(buf);
      if (n == 0) break;
      input.addSlice(buf, 0, n, false);
    }
  } finally {
    f.closeSync();
  }
  input.close();
  return sink.value.toString();
}

final class _DigestSink implements Sink<Digest> {
  late Digest value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}
