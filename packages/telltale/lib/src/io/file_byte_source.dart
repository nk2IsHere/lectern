import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

import '../errors.dart';
import 'byte_source.dart';

/// File-backed [ByteSource]. OS handles are opened lazily and pooled per isolate
/// (LRU, [maxOpenHandles]) so a whole season's archives can be mounted at once.
class FileByteSource implements ByteSource {
  FileByteSource._(this.name, this.length);

  factory FileByteSource.open(String path) {
    try {
      return FileByteSource._(path, File(path).lengthSync());
    } on FileSystemException catch (e) {
      throw TelltaleIoError(
        'cannot open: ${e.osError?.message ?? e.message}',
        source: path,
      );
    }
  }

  static int maxOpenHandles = 128;
  static final _pool =
      LinkedHashMap<FileByteSource, RandomAccessFile>.identity();
  static int get openHandleCount => _pool.length;

  @override
  final String name;
  @override
  final int length;
  bool _closed = false;

  RandomAccessFile _handle() {
    if (_closed) throw StateError('$name is closed');
    final hit = _pool.remove(this);
    if (hit != null) return _pool[this] = hit;
    while (_pool.isNotEmpty && _pool.length >= maxOpenHandles) {
      _pool.remove(_pool.keys.first)!.closeSync();
    }
    try {
      return _pool[this] = File(name).openSync();
    } on FileSystemException catch (e) {
      throw TelltaleIoError(
        'cannot open: ${e.osError?.message ?? e.message}',
        source: name,
      );
    }
  }

  @override
  Uint8List read(int offset, int length) {
    checkReadRange(this, offset, length);
    final out = Uint8List(length);
    try {
      final f = _handle()..setPositionSync(offset);
      var got = 0;
      while (got < length) {
        final n = f.readIntoSync(out, got, length);
        if (n == 0) throw RangeError('short read in $name at ${offset + got}');
        got += n;
      }
    } on FileSystemException catch (e) {
      throw TelltaleIoError(
        'read failed: ${e.osError?.message ?? e.message}',
        source: name,
        offset: offset,
      );
    }
    return out;
  }

  @override
  void close() {
    _closed = true;
    _pool.remove(this)?.closeSync();
  }
}
