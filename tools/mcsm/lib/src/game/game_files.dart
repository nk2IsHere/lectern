import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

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

/// The SHA-256 (hex) of each of [paths], hashed on several isolates:
/// the files dealt out largest first, so each isolate gets a like share
/// of the bytes (a slice's big files sit together by path).
Future<List<String>> hashFiles(List<String> paths) async {
  if (paths.isEmpty) return const [];
  final workers = (Platform.numberOfProcessors - 2).clamp(1, 8);
  final sizes = [for (final p in paths) File(p).lengthSync()];
  final order = List.generate(paths.length, (i) => i)
    ..sort((a, b) => sizes[b].compareTo(sizes[a]));
  final parts = List.generate(workers, (_) => <int>[]);
  final load = List.filled(workers, 0);
  for (final i in order) {
    var w = 0;
    for (var k = 1; k < workers; k++) {
      if (load[k] < load[w]) w = k;
    }
    parts[w].add(i);
    load[w] += sizes[i] + 4096;
  }
  final results = await Future.wait([
    for (final part in parts)
      if (part.isNotEmpty)
        Isolate.run(() => [for (final i in part) hashFile(paths[i])]),
  ]);
  final out = List.filled(paths.length, '');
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
