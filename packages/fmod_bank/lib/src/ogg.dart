import 'dart:convert';
import 'dart:typed_data';

import 'fsb5.dart';
import 'vorbis_setups.g.dart';

final _oggTable = List<int>.generate(256, (i) {
  var r = i << 24;
  for (var k = 0; k < 8; k++) {
    r = r & 0x80000000 != 0 ? (r << 1) ^ 0x04C11DB7 : r << 1;
  }
  return r & 0xFFFFFFFF;
});

/// Ogg page checksum: CRC-32, polynomial 0x04C11DB7, not reflected, initial 0.
int oggCrc(List<int> bytes) {
  var c = 0;
  for (final b in bytes) {
    c = ((c << 8) & 0xFFFFFFFF) ^ _oggTable[((c >> 24) & 0xFF) ^ b];
  }
  return c;
}

final _zipTable = List<int>.generate(256, (i) {
  var r = i;
  for (var k = 0; k < 8; k++) {
    r = r & 1 != 0 ? (r >> 1) ^ 0xEDB88320 : r >> 1;
  }
  return r;
});

int _crc32(List<int> bytes) {
  var c = 0xFFFFFFFF;
  for (final b in bytes) {
    c = (c >> 8) ^ _zipTable[(c ^ b) & 0xFF];
  }
  return c ^ 0xFFFFFFFF;
}

Uint8List _u32(int v) =>
    Uint8List(4)..buffer.asByteData().setUint32(0, v, Endian.little);

/// Lossless remux of an FSB5 Vorbis sample into an Ogg Vorbis stream
/// (docs/formats/audio.md "Lossless conversion paths"):
/// - an id header (blocksizes 256/2048) and a comment header;
/// - the setup header regenerated from [vorbisSetups] by the sample's CRC32;
/// - the stored `[u16 size][packet]` audio packets, unchanged.
///
/// [name] seeds the stream serial, so output is deterministic.
Uint8List vorbisToOgg(
  Fsb5Sample s, {
  required String name,
  Map<int, VorbisSetup> setups = vorbisSetups,
}) {
  final crc = s.vorbisSetupCrc;
  final setupEntry = crc == null ? null : setups[crc];
  if (setupEntry == null) {
    throw FormatException(
      'Vorbis setup CRC ${crc?.toRadixString(16).padLeft(8, '0') ?? '(none)'} is not in the regenerated table',
    );
  }
  final setup = base64.decode(setupEntry.packet);
  final (shortBlock, longBlock) = setupEntry.blocksizes;
  int log2(int v) => v.bitLength - 1;
  final id = BytesBuilder()
    ..addByte(1)
    ..add(ascii.encode('vorbis'))
    ..add(_u32(0)) // version
    ..addByte(s.channels)
    ..add(_u32(s.frequency))
    ..add(Uint8List(12)) // bitrate max/nominal/min: unset
    ..addByte(log2(longBlock) << 4 | log2(shortBlock)) // blocksize_0 low nibble
    ..addByte(1);
  final vendor = utf8.encode('mcsm fmod_bank');
  final comment = BytesBuilder()
    ..addByte(3)
    ..add(ascii.encode('vorbis'))
    ..add(_u32(vendor.length))
    ..add(vendor)
    ..add(_u32(0))
    ..addByte(1);

  final packets = <Uint8List>[];
  final d = ByteData.sublistView(s.data);
  var p = 0;
  while (p + 2 <= s.data.length) {
    final n = d.getUint16(p, Endian.little);
    if (n == 0 || n == 0xFFFF) break;
    if (p + 2 + n > s.data.length) {
      throw FormatException('Vorbis packet at $p overruns the stream');
    }
    packets.add(Uint8List.sublistView(s.data, p + 2, p + 2 + n));
    p += 2 + n;
  }

  final serial = _crc32(utf8.encode(name)) & 0x7FFFFFFF;
  final out = BytesBuilder(copy: false);
  var sequence = 0;
  void page(List<Uint8List> body, int granule, int type) {
    final lacing = <int>[];
    for (final b in body) {
      var n = b.length;
      while (n >= 255) {
        lacing.add(255);
        n -= 255;
      }
      lacing.add(n);
    }
    if (lacing.length > 255) {
      throw const FormatException('Vorbis packet too large for one Ogg page');
    }
    final h = ByteData(27)
      ..setUint32(0, 0x5367674F, Endian.little) // 'OggS'
      ..setUint8(4, 0)
      ..setUint8(5, type)
      ..setInt64(6, granule, Endian.little)
      ..setUint32(14, serial, Endian.little)
      ..setUint32(18, sequence++, Endian.little)
      ..setUint8(26, lacing.length);
    final bytes = BytesBuilder()
      ..add(h.buffer.asUint8List())
      ..add(lacing);
    for (final b in body) {
      bytes.add(b);
    }
    final page = bytes.takeBytes();
    page.buffer.asByteData().setUint32(22, oggCrc(page), Endian.little);
    out.add(page);
  }

  int segments(Uint8List b) => b.length ~/ 255 + 1;
  page([id.takeBytes()], 0, 0x02);
  page([comment.takeBytes(), setup], 0, packets.isEmpty ? 0x04 : 0);

  // Granule: += prev/4 + cur/4, blocksize from the packet's mode bit (every table
  // setup has exactly two modes, blockflags [0, 1], verified by the generator); the
  // last page carries the sample count.
  var granule = 0;
  int? prev;
  var body = <Uint8List>[];
  var bodyBytes = 0, bodySegments = 0;
  for (var i = 0; i < packets.length; i++) {
    final pk = packets[i];
    final block = pk.isNotEmpty && pk[0] & 2 != 0 ? longBlock : shortBlock;
    if (bodySegments + segments(pk) > 255) {
      page(body, granule, 0);
      body = [];
      bodyBytes = 0;
      bodySegments = 0;
    }
    if (prev != null) granule += prev ~/ 4 + block ~/ 4;
    prev = block;
    body.add(pk);
    bodyBytes += pk.length;
    bodySegments += segments(pk);
    final last = i == packets.length - 1;
    if (bodyBytes > 4000 || last) {
      page(
        body,
        last ? s.numSamples : (granule < s.numSamples ? granule : s.numSamples),
        last ? 0x04 : 0,
      );
      body = [];
      bodyBytes = 0;
      bodySegments = 0;
    }
  }
  if (granule < s.numSamples) {
    throw FormatException(
      'Vorbis: packets cover $granule samples, header says ${s.numSamples}',
    );
  }
  return out.takeBytes();
}
