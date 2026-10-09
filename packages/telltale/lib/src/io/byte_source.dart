import 'dart:typed_data';

import '../errors.dart';

/// Random-access, synchronous view of bytes (file, memory, slice, or decoded stream).
abstract interface class ByteSource {
  String get name;
  int get length;

  /// Exactly [length] bytes at [offset]; throws [RangeError] if out of bounds.
  Uint8List read(int offset, int length);
  void close();
}

void checkReadRange(ByteSource s, int offset, int length) {
  if (offset < 0 || length < 0 || offset + length > s.length) {
    throw RangeError(
      'read($offset, $length) outside ${s.name} (length ${s.length})',
    );
  }
}

class MemoryByteSource implements ByteSource {
  MemoryByteSource(this._bytes, {this.name = 'memory'});
  final Uint8List _bytes;
  @override
  final String name;
  @override
  int get length => _bytes.length;
  @override
  Uint8List read(int offset, int length) {
    checkReadRange(this, offset, length);
    return Uint8List.sublistView(_bytes, offset, offset + length);
  }

  @override
  void close() {}
}

class SliceSource implements ByteSource {
  SliceSource(this._parent, this._start, this.length, {String? name})
    : name = name ?? '${_parent.name}[$_start+$length]' {
    if (_start < 0 || length < 0 || _start + length > _parent.length) {
      throw RangeError('slice $_start+$length outside ${_parent.name}');
    }
  }
  final ByteSource _parent;
  final int _start;
  @override
  final int length;
  @override
  final String name;
  @override
  Uint8List read(int offset, int length) {
    checkReadRange(this, offset, length);
    return _parent.read(_start + offset, length);
  }

  /// The parent owns the underlying resource.
  @override
  void close() {}
}

/// Little-endian cursor over a byte buffer.
class ByteReader {
  ByteReader(this._bytes, {this.source = '?', this.baseOffset = 0})
    : _data = ByteData.sublistView(_bytes);
  final Uint8List _bytes;
  final ByteData _data;
  final String source;
  final int baseOffset;
  int position = 0;

  int get remaining => _bytes.length - position;

  void _need(int n) {
    if (n < 0 || position + n > _bytes.length) {
      throw TelltaleFormatError(
        'unexpected end of data (need $n bytes)',
        source: source,
        offset: baseOffset + position,
      );
    }
  }

  int u8() {
    _need(1);
    return _bytes[position++];
  }

  int u16() {
    _need(2);
    final v = _data.getUint16(position, Endian.little);
    position += 2;
    return v;
  }

  int u32() {
    _need(4);
    final v = _data.getUint32(position, Endian.little);
    position += 4;
    return v;
  }

  int u64() {
    _need(8);
    final v = _data.getUint64(position, Endian.little);
    position += 8;
    return v;
  }

  Uint8List bytes(int n) {
    _need(n);
    final v = Uint8List.sublistView(_bytes, position, position + n);
    position += n;
    return v;
  }
}
