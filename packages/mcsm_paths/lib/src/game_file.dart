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

  Archive get _archive => Archive.ofHandle(path, handle);

  // alloc-cold: a file read once by its reader.
  /// Reads the whole file.
  Uint8List bytes() =>
      packed ? _archive.read(entry) : File(path).readAsBytesSync();

  // alloc-cold: a file read once by its reader.
  String readAsString() => utf8.decode(bytes());

  // alloc-cold: a part of a file read once by its reader.
  /// Reads [length] bytes from byte [start].
  Uint8List range(int start, int length) {
    if (packed) return _archive.read(entry, start, length);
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
