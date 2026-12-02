import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:prismarine_archive/prismarine_archive.dart';

/// A file of the game folder, a file on disk or an entry of an overlay's
/// archive (the overlay archives spec in docs/superpowers/specs). It crosses
/// isolates as a string and two numbers. An entry's archive stays open for
/// the process.
final class GameFile {
  /// The file at [path] on disk.
  const GameFile.file(this.path) : handle = 0, entry = -1, name = '';

  /// Entry [entry] of the archive at [path], open in this process as
  /// [handle], at the game path [name].
  const GameFile.packed(this.path, this.handle, this.entry, this.name);

  /// The file's path, or the archive's for an entry.
  final String path;

  /// The open archive of an entry, 0 for a file on disk.
  final int handle;
  final int entry;

  /// The entry's path in the archive, empty for a file on disk.
  final String name;

  bool get packed => handle != 0;

  // alloc-cold: a view of the open archive for one read or one look.
  Archive get _archive => Archive.ofHandle(path, handle);

  // alloc-cold: a file read once by its reader.
  /// Reads the whole file into the Dart heap. The list may go to another
  /// isolate.
  Uint8List bytes() => packed
      ? Uint8List.fromList(_archive.read(entry))
      : File(path).readAsBytesSync();

  // alloc-cold: a file read once by its reader.
  String readAsString() => utf8.decode(bytes());

  // alloc-cold: a part of a file read once by its reader.
  /// Reads [length] bytes from byte [start] into the Dart heap.
  Uint8List range(int start, int length) {
    if (packed) return Uint8List.fromList(_archive.read(entry, start, length));
    final f = File(path).openSync();
    try {
      f.setPositionSync(start);
      final out = f.readSync(length);
      if (out.length != length) {
        throw FileSystemException('read past the end', path);
      }
      return out;
    } finally {
      f.closeSync();
    }
  }

  // alloc-cold: a file looked up once beside another.
  /// The file [name] in the same folder of the same overlay, or null. A
  /// packed file's sibling is the archive's entry.
  GameFile? sibling(String name) {
    if (!packed) {
      final f = File('${path.substring(0, path.lastIndexOf('/') + 1)}$name');
      return f.existsSync() ? GameFile.file(f.path) : null;
    }
    final rel =
        '${this.name.substring(0, this.name.lastIndexOf('/') + 1)}$name';
    final i = _archive.find(rel);
    return i == null ? null : GameFile.packed(path, handle, i, rel);
  }

  // alloc-cold: once per file that a listing keys by name.
  /// The file's own name, the last part of its path.
  String get baseName {
    final p = packed ? name : path;
    return p.substring(p.lastIndexOf('/') + 1);
  }

  // alloc-cold: once per file that a reader sizes.
  int get length =>
      packed ? _archive.entry(entry).size : File(path).lengthSync();

  /// The time of the last change, in steps of two seconds for an entry.
  DateTime get modified => packed
      ? DateTime.fromMillisecondsSinceEpoch(
          _archive.entry(entry).time * 1000,
          isUtc: true,
        )
      : File(path).lastModifiedSync();

  /// The file on disk and the place of the bytes in it, for a reader of the
  /// bytes in place. A file on disk gives the whole file, a stored entry its
  /// data in its archive and a compressed entry null.
  ({String path, int offset, int length})? get storedRange {
    if (!packed) return (path: path, offset: 0, length: length);
    final e = _archive.entry(entry);
    if (!e.stored) return null;
    return (path: path, offset: _archive.dataOffset(entry), length: e.size);
  }

  @override
  bool operator ==(Object other) =>
      other is GameFile &&
      other.path == path &&
      other.handle == handle &&
      other.entry == entry;

  @override
  int get hashCode => Object.hash(path, handle, entry);

  @override
  String toString() => packed ? '$path:$name' : path;
}
