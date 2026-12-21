import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// An entry of a zip's central directory.
typedef ZipEntry = ({String name, int size, bool encrypted, bool link});

/// The zip has no central directory that this reader understands.
final class ZipFormatError implements Exception {
  const ZipFormatError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Lists the central directory of the zip at [path], with the links and the
/// encrypted files that the archive library does not tell apart. Reads no
/// file's data. Throws a [ZipFormatError] for a file that is no zip.
List<ZipEntry> listZip(String path) {
  final f = File(path).openSync();
  try {
    return _list(f);
  } finally {
    f.closeSync();
  }
}

const _bad = ZipFormatError('the file is not a zip archive or is cut off');

ByteData _read(RandomAccessFile f, int at, int length) {
  if (at < 0 || length < 0 || at + length > f.lengthSync()) throw _bad;
  f.setPositionSync(at);
  final b = f.readSync(length);
  if (b.length != length) throw _bad;
  return ByteData.sublistView(b);
}

const _endLength = 22, _maxComment = 0xffff, _maxDirectory = 64 << 20;

// The records of PKWARE's APPNOTE.TXT 4.3.
List<ZipEntry> _list(RandomAccessFile f) {
  final length = f.lengthSync();
  final tail = length < _endLength + _maxComment
      ? length
      : _endLength + _maxComment;
  final end = _read(f, length - tail, tail);
  var at = tail - _endLength;
  while (at >= 0 && end.getUint32(at, Endian.little) != 0x06054b50) {
    at--;
  }
  if (at < 0) throw _bad;
  int u16(ByteData d, int at) => d.getUint16(at, Endian.little);
  int u32(ByteData d, int at) => d.getUint32(at, Endian.little);
  int u64(ByteData d, int at) => d.getUint64(at, Endian.little);
  var count = u16(end, at + 10);
  var size = u32(end, at + 12);
  var start = u32(end, at + 16);
  // An archive over 4 GB has its numbers in the zip64 record.
  final locator = length - tail + at - 20;
  if (locator >= 0) {
    final l = _read(f, locator, 20);
    if (u32(l, 0) == 0x07064b50) {
      final e = _read(f, u64(l, 8), 56);
      if (u32(e, 0) != 0x06064b50) throw _bad;
      count = u64(e, 32);
      size = u64(e, 40);
      start = u64(e, 48);
    }
  }
  if (size > _maxDirectory) throw _bad;
  final d = _read(f, start, size);
  final out = <ZipEntry>[];
  var p = 0;
  for (var i = 0; i < count; i++) {
    if (p + 46 > size || u32(d, p) != 0x02014b50) throw _bad;
    final flags = u16(d, p + 8);
    var bytes = u32(d, p + 24);
    final nameLength = u16(d, p + 28), extraLength = u16(d, p + 30);
    final next = p + 46 + nameLength + extraLength + u16(d, p + 32);
    if (next > size) throw _bad;
    final raw = Uint8List.sublistView(d, p + 46, p + 46 + nameLength);
    if (bytes == 0xffffffff) {
      for (var x = p + 46 + nameLength; x + 12 <= next;) {
        if (u16(d, x) == 1) {
          bytes = u64(d, x + 4);
          break;
        }
        x += 4 + u16(d, x + 2);
      }
    }
    // The upper half of the attributes is the mode of a file on Unix, whose
    // type 0xa000 is a link.
    final mode = u32(d, p + 38) >> 16;
    out.add((
      name: utf8.decode(raw, allowMalformed: true),
      size: bytes,
      encrypted: flags & 1 != 0,
      link: mode & 0xf000 == 0xa000,
    ));
    p = next;
  }
  return out;
}
