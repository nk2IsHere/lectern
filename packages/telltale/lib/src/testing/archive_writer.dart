import 'dart:io';
import 'dart:typed_data';

import '../container/container.dart';
import '../hash/crc64.dart';

Uint8List _u16(int v) =>
    Uint8List(2)..buffer.asByteData().setUint16(0, v, Endian.little);
Uint8List _u32(int v) =>
    Uint8List(4)..buffer.asByteData().setUint32(0, v, Endian.little);
Uint8List _u64(int v) =>
    Uint8List(8)..buffer.asByteData().setUint64(0, v, Endian.little);

/// NCTT container around a decoded stream.
Uint8List wrapNctt(Uint8List stream) =>
    (BytesBuilder()
          ..add('NCTT'.codeUnits)
          ..add(_u64(stream.length))
          ..add(stream))
        .toBytes();

/// ZCTT/ECTT container: raw-deflated chunks, optionally encrypted after compression.
Uint8List wrapChunked(
  Uint8List stream, {
  required ContainerKind kind,
  int chunkSize = 0x10000,
  Uint8List Function(Uint8List)? encrypt,
}) {
  final magic = switch (kind) {
    ContainerKind.zctt => 'ZCTT',
    ContainerKind.ectt => 'ECTT',
    ContainerKind.nctt => throw ArgumentError('use wrapNctt'),
  };
  final chunks = <Uint8List>[];
  for (var o = 0; o < stream.length; o += chunkSize) {
    final end = o + chunkSize < stream.length ? o + chunkSize : stream.length;
    var c = Uint8List.fromList(
      ZLibEncoder(raw: true).convert(stream.sublist(o, end)),
    );
    if (encrypt != null) c = encrypt(c);
    chunks.add(c);
  }
  final b = BytesBuilder()
    ..add(magic.codeUnits)
    ..add(_u32(chunkSize))
    ..add(_u32(chunks.length));
  var off = 12 + 8 * (chunks.length + 1);
  for (final c in chunks) {
    b.add(_u64(off));
    off += c.length;
  }
  b.add(_u64(off));
  for (final c in chunks) {
    b.add(c);
  }
  return b.toBytes();
}

/// TTA4 stream (table sorted by unsigned name hash, names packed in 0x10000 blocks).
Uint8List buildTta4(
  Map<String, Uint8List> files, {
  Map<String, int>? crcOverride,
}) {
  int crcOf(String n) => crcOverride?[n] ?? crc64OfName(n);
  final names = files.keys.toList()..sort((a, b) => ucmp(crcOf(a), crcOf(b)));
  final nameTable = BytesBuilder();
  final nameRef = <String, (int, int)>{};
  for (final n in names) {
    final bytes = [...n.codeUnits, 0];
    final pos = nameTable.length;
    if ((pos + bytes.length - 1) ~/ 0x10000 != pos ~/ 0x10000) {
      nameTable.add(Uint8List(0x10000 - pos % 0x10000));
    }
    final p = nameTable.length;
    nameRef[n] = (p ~/ 0x10000, p % 0x10000);
    nameTable.add(bytes);
  }
  if (nameTable.length % 0x10000 != 0) {
    nameTable.add(Uint8List(0x10000 - nameTable.length % 0x10000));
  }
  final table = nameTable.toBytes();
  final b = BytesBuilder()
    ..add('4ATT'.codeUnits)
    ..add(_u32(table.length))
    ..add(_u32(names.length));
  var off = 0;
  for (final n in names) {
    final (blk, noff) = nameRef[n]!;
    b
      ..add(_u64(crcOf(n)))
      ..add(_u64(off))
      ..add(_u32(files[n]!.length))
      ..add(_u32(0))
      ..add(_u16(blk))
      ..add(_u16(noff));
    off += files[n]!.length;
  }
  b.add(table);
  for (final n in names) {
    b.add(files[n]!);
  }
  return b.toBytes();
}
