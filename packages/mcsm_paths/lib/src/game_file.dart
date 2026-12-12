import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:prismarine_archive/prismarine_archive.dart';

import 'packed_layer.dart';
import 'slashed.dart';

/// A file of the game folder, a file on disk or an entry of an overlay's
/// archive (the overlay archives spec in docs/superpowers/specs). It crosses
/// isolates as a string and two numbers. An entry's archive stays open
/// until its overlay is forgotten after the archive was written again
/// ([PackedLayer.forget]).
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
  /// Reads the whole file for one use on this isolate. An archive's entry is
  /// read into native memory, which [OwnedBytes.free] frees once the reader
  /// is done with it.
  OwnedBytes readOwned() => packed
      ? _archive.readOwned(entry)
      : OwnedBytes.heap(File(path).readAsBytesSync());

  // alloc-cold: a file read once by its reader.
  /// Reads the whole file for this isolate. An archive's entry is read into
  /// native memory that is freed with the list or when the isolate ends. The
  /// list does not leave the isolate through `Isolate.exit`, which keeps the
  /// object but not its memory.
  Uint8List view() =>
      packed ? _archive.read(entry) : File(path).readAsBytesSync();

  // alloc-cold: a file read once by its reader.
  String readAsString() => utf8.decode(bytes());

  // alloc-cold: a file read once by its reader.
  /// Reads the whole file off this isolate, a file on disk on dart:io's
  /// threads and an archive's entry on the archive library's.
  Future<Uint8List> bytesAsync() =>
      packed ? _archive.readAsync(entry) : File(path).readAsBytes();

  // alloc-cold: a part of a file read once by its reader.
  /// Reads [length] bytes from byte [start] off this isolate.
  Future<Uint8List> rangeAsync(int start, int length) async {
    if (packed) return _archive.readAsync(entry, start, length);
    final f = await File(path).open();
    try {
      await f.setPosition(start);
      final out = await f.read(length);
      if (out.length != length) {
        throw FileSystemException('read past the end', path);
      }
      return out;
    } finally {
      await f.close();
    }
  }

  // alloc-cold: a batch of files read once by their reader.
  /// Reads [files] off this isolate in their order, as [readMany] reads
  /// them.
  static Future<List<Uint8List>> readManyAsync(List<GameFile> files) async {
    final out = List<Uint8List?>.filled(files.length, null);
    final byArchive = <int, List<int>>{};
    final reads = <Future<void>>[];
    for (var i = 0; i < files.length; i++) {
      final f = files[i];
      if (f.packed) {
        (byArchive[f.handle] ??= []).add(i);
      } else {
        reads.add(f.bytesAsync().then((b) => out[i] = b));
      }
    }
    for (final at in byArchive.values) {
      final first = files[at.first];
      reads.add(
        first._archive.readManyAsync([for (final i in at) files[i].entry]).then(
          (read) {
            for (var k = 0; k < at.length; k++) {
              out[at[k]] = read[k];
            }
          },
        ),
      );
    }
    await Future.wait(reads);
    return [for (final b in out) b!];
  }

  // alloc-cold: a batch of files read once by their reader.
  /// Reads [files] into the Dart heap in their order. The entries of one
  /// archive are read together, neighbours in the file in one read. The
  /// lists may go to another isolate.
  static List<Uint8List> readMany(List<GameFile> files) {
    final out = List<Uint8List?>.filled(files.length, null);
    final byArchive = <int, List<int>>{};
    for (var i = 0; i < files.length; i++) {
      final f = files[i];
      if (f.packed) {
        (byArchive[f.handle] ??= []).add(i);
      } else {
        out[i] = File(f.path).readAsBytesSync();
      }
    }
    for (final at in byArchive.values) {
      final first = files[at.first];
      final read = first._archive.readMany([
        for (final i in at) files[i].entry,
      ]);
      for (var k = 0; k < at.length; k++) {
        out[at[k]] = Uint8List.fromList(read[k]);
      }
    }
    return [for (final b in out) b!];
  }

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
  /// The file at [rel] from this file's folder in the same overlay, or
  /// null. [rel] may hold `..` parts. A packed file's sibling is a loose
  /// file of its overlay's folder or an entry of one of its archives.
  GameFile? sibling(String rel) {
    final base = packed ? name : slashed(path);
    final at = _normalize(
      '${base.substring(0, base.lastIndexOf('/') + 1)}$rel',
    );
    if (!packed) return File(at).existsSync() ? GameFile.file(at) : null;
    if (at.startsWith('../')) return null;
    return _layer?.file(at);
  }

  /// The packed overlay of an entry.
  PackedLayer? get _layer => PackedLayer.at(folderOf(path));

  static String _normalize(String p) {
    if (!p.contains('./')) return p;
    final out = <String>[];
    for (final part in p.split('/')) {
      if (part == '.') continue;
      if (part == '..' && out.isNotEmpty && out.last != '..') {
        out.removeLast();
      } else {
        out.add(part);
      }
    }
    return out.join('/');
  }

  // alloc-cold: once per file that a reader resolves a path from.
  /// The path the file has in its overlay's folder, or would have there
  /// for an entry of the overlay's archive.
  String get diskPath => packed ? '${folderOf(path)}/$name' : path;

  // alloc-cold: a file looked up once beside another.
  /// The file [rel] of this entry's overlay, a loose file or an entry of
  /// one of its archives, or null. A file on disk gives null.
  GameFile? entryAt(String rel) => packed ? _layer?.file(rel) : null;

  // alloc-cold: once per file that a listing keys by name.
  /// The file's own name, the last part of its path.
  String get baseName => baseNameOf(packed ? name : path);

  /// The CRC-32 of an archive's entry, null for a file on disk.
  int? get crc => packed ? _archive.entry(entry).crc : null;

  // alloc-cold: once per file that a reader sizes.
  int get length => packed ? _archive.size(entry) : File(path).lengthSync();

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
