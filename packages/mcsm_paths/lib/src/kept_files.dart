// What is computed once per scene, on the disk in the player's data folder.
import 'dart:io';
import 'dart:typed_data';

import 'disk_space.dart';
import 'replace_file.dart';
import 'slashed.dart';

/// Compressed files in the folder [root], all of one [version]. The files of
/// another version go at the next [write], and the ones unused for the longest
/// time go once all take more than [most] bytes.
final class KeptFiles {
  const KeptFiles(
    this.root, {
    required this.version,
    required this.most,
    this.spare = 5 * 1024 * 1024 * 1024,
    this.freeBytes = freeDiskBytes,
  });
  final String root;
  final int version, most;

  /// The bytes that stay free on the disk. With fewer no file is written.
  final int spare;

  /// Returns the free bytes on the disk of a path, or null when unknown.
  final Future<int?> Function(String path) freeBytes;

  static final _zip = ZLibCodec(level: 1);
  static const _prefix = 'cells-';

  String get _folder => '$root/$_prefix$version';

  // alloc-cold: once per scene, off the frame.
  /// Returns the bytes of the file [name], or null without a readable one.
  Uint8List? read(String name) {
    final file = File('$_folder/$name.z');
    if (!file.existsSync()) return null;
    try {
      final all = Uint8List.fromList(_zip.decode(file.readAsBytesSync()));
      // The date of the last use, by which old files go.
      file.setLastModifiedSync(DateTime.now());
      return all;
    } on Exception {
      return null;
    }
  }

  // alloc-cold: as above.
  /// Keeps [parts] as the file [name]. A folder that cannot be written and a
  /// disk with little space keep nothing.
  Future<void> write(String name, List<TypedData> parts) async {
    if ((await freeBytes(root) ?? 0) < spare) return;
    final all = BytesBuilder(copy: false);
    for (final d in parts) {
      all.add(Uint8List.sublistView(d));
    }
    try {
      Directory(_folder).createSync(recursive: true);
      final to = '$_folder/$name.z', from = '$to.$pid.part';
      File(from).writeAsBytesSync(_zip.encode(all.takeBytes()));
      replaceFile(from, to);
      _tidy();
    } on FileSystemException {
      // The next visit computes it again.
    }
  }

  // alloc-cold: as above.
  void _tidy() {
    for (final d in Directory(root).listSync().whereType<Directory>()) {
      final name = baseNameOf(slashed(d.path));
      if (name.startsWith(_prefix) && name != '$_prefix$version') {
        d.deleteSync(recursive: true);
      }
    }
    final files = [
      for (final f in Directory(_folder).listSync().whereType<File>())
        (file: f, stat: f.statSync()),
    ]..sort((a, b) => b.stat.modified.compareTo(a.stat.modified));
    var bytes = 0;
    for (final f in files) {
      bytes += f.stat.size;
      if (bytes > most) f.file.deleteSync();
    }
  }
}

/// A 64-bit hash (FNV-1a over words) of what a kept file was made from.
final class KeptHash {
  int _h = 0xcbf29ce484222325;

  void add(int v) => _h = (_h ^ v) * 0x100000001b3;
  void addText(String v) => v.codeUnits.forEach(add);
  void addWords(TypedData v) => Uint32List.sublistView(v).forEach(add);

  /// The hash as 16 digits.
  @override
  String toString() {
    String half(int v) => (v & 0xffffffff).toRadixString(16).padLeft(8, '0');
    return '${half(_h >>> 32)}${half(_h)}';
  }
}
