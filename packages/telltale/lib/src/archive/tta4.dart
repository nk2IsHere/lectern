import 'dart:convert';

import '../errors.dart';
import '../hash/crc64.dart';
import '../io/byte_source.dart';

class Tta4Entry {
  const Tta4Entry({
    required this.name,
    required this.nameCrc,
    required this.offset,
    required this.size,
    this.preloadSize = 0,
  });
  final String name;
  final int nameCrc;

  /// Relative to [Tta4Archive.dataBase].
  final int offset;
  final int size;

  /// The u32 after `size`. S1: 0, or the meta file size minus its async
  /// section; S2: always 0 (docs/formats/ttarch2.md).
  final int preloadSize;
}

/// TTA4 table of a decoded ttarch2 stream (docs/formats/ttarch2.md).
class Tta4Archive {
  Tta4Archive._(this._stream, this.entries, this.dataBase);

  static Tta4Archive parse(ByteSource stream) {
    final src = stream.name;
    if (stream.length < 12) {
      throw TelltaleFormatError(
        'stream too short for TTA4',
        source: src,
        offset: 0,
      );
    }
    final h = ByteReader(stream.read(0, 12), source: src);
    final magic = String.fromCharCodes(h.bytes(4));
    if (magic != '4ATT') {
      throw TelltaleFormatError(
        'expected TTA4 table (4ATT), found "$magic"',
        source: src,
        offset: 0,
      );
    }
    final nameTableSize = h.u32();
    final count = h.u32();
    final tableEnd = 12 + 28 * count + nameTableSize;
    if (tableEnd > stream.length) {
      throw TelltaleFormatError(
        'TTA4 table ($count entries) runs past end of stream',
        source: src,
        offset: 12,
      );
    }
    final r = ByteReader(
      stream.read(12, 28 * count),
      source: src,
      baseOffset: 12,
    );
    final names = stream.read(12 + 28 * count, nameTableSize);
    final entries = <Tta4Entry>[];
    for (var i = 0; i < count; i++) {
      final crc = r.u64();
      final offset = r.u64();
      final size = r.u32();
      final preload = r.u32();
      final p = r.u16() * 0x10000 + r.u16();
      var end = p;
      while (end < names.length && names[end] != 0) {
        end++;
      }
      if (end >= names.length) {
        throw TelltaleFormatError(
          'entry $i name offset $p outside name table',
          source: src,
          offset: 12 + 28 * i,
        );
      }
      // u64 offsets >= 2^63 read back negative; compare without overflow.
      final dataLen = stream.length - tableEnd;
      if (offset < 0 || offset > dataLen || size > dataLen - offset) {
        throw TelltaleFormatError(
          'entry $i data runs past end of stream',
          source: src,
          offset: 12 + 28 * i,
        );
      }
      entries.add(
        Tta4Entry(
          name: latin1.decode(names.sublist(p, end)),
          nameCrc: crc,
          offset: offset,
          size: size,
          preloadSize: preload,
        ),
      );
    }
    return Tta4Archive._(stream, List.unmodifiable(entries), tableEnd);
  }

  final ByteSource _stream;
  final List<Tta4Entry> entries;
  final int dataBase;

  String get name => _stream.name;

  Tta4Entry? lookup(String fileName) {
    final h = crc64OfName(fileName);
    var lo = 0, hi = entries.length - 1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      final c = ucmp(entries[mid].nameCrc, h);
      if (c == 0) return entries[mid];
      if (c < 0) {
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return null;
  }

  ByteSource open(Tta4Entry e) => SliceSource(
    _stream,
    dataBase + e.offset,
    e.size,
    name: '$name:${e.name}',
  );

  /// Hash, ordering, uniqueness and overlap checks. Empty = healthy.
  List<String> checkIntegrity() {
    final problems = <String>[];
    final seen = <String>{};
    for (var i = 0; i < entries.length; i++) {
      final e = entries[i];
      if (crc64OfName(e.name) != e.nameCrc) {
        problems.add('hash mismatch: ${e.name}');
      }
      if (!seen.add(e.name.toLowerCase())) {
        problems.add('duplicate name: ${e.name}');
      }
      if (i > 0 && ucmp(entries[i - 1].nameCrc, e.nameCrc) >= 0) {
        problems.add('table not sorted at ${e.name}');
      }
    }
    final bySpan = [...entries.where((e) => e.size > 0)]
      ..sort((a, b) => a.offset.compareTo(b.offset));
    for (var i = 1; i < bySpan.length; i++) {
      final prev = bySpan[i - 1];
      if (prev.offset + prev.size > bySpan[i].offset) {
        problems.add('overlap: ${prev.name} / ${bySpan[i].name}');
      }
    }
    return problems;
  }

  void close() => _stream.close();
}
