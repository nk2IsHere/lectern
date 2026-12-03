import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fmod_bank/fmod_bank.dart';
import 'package:test/test.dart';

/// Ogg pages parsed back: (header type, granule, packets completed on the page).
List<(int, int, List<Uint8List>)> readPages(Uint8List ogg) {
  final out = <(int, int, List<Uint8List>)>[];
  final d = ByteData.sublistView(ogg);
  var p = 0;
  var partial = BytesBuilder();
  while (p < ogg.length) {
    expect(ascii.decode(ogg.sublist(p, p + 4)), 'OggS');
    final type = ogg[p + 5];
    final granule = d.getInt64(p + 6, Endian.little);
    final crc = d.getUint32(p + 22, Endian.little);
    final segments = ogg[p + 26];
    final lacing = ogg.sublist(p + 27, p + 27 + segments);
    final bodyLen = lacing.fold(0, (a, b) => a + b);
    final end = p + 27 + segments + bodyLen;
    final page = Uint8List.fromList(ogg.sublist(p, end))
      ..setRange(22, 26, [0, 0, 0, 0]);
    expect(oggCrc(page), crc, reason: 'page CRC');
    final packets = <Uint8List>[];
    var q = p + 27 + segments;
    for (final l in lacing) {
      partial.add(ogg.sublist(q, q + l));
      q += l;
      if (l < 255) packets.add(partial.takeBytes());
    }
    out.add((type, granule, packets));
    p = end;
  }
  return out;
}

void main() {
  // The smallest regenerated setup.
  final setupCrc = vorbisSetups.keys.reduce(
    (a, b) => vorbisSetups[a]!.packet.length <= vorbisSetups[b]!.packet.length
        ? a
        : b,
  );
  final setup = vorbisSetups[setupCrc]!;

  Uint8List packet(bool long, int seed) => Uint8List.fromList([
    long ? 0x02 : 0x00,
    for (var i = 1; i < 1500; i++) (i + seed) & 0xff,
  ]);

  Fsb5Sample sample(
    List<Uint8List> packets, {
    int? crc,
    int numSamples = 4000,
  }) {
    final b = BytesBuilder();
    for (final p in packets) {
      b
        ..add(
          Uint8List(2)
            ..buffer.asByteData().setUint16(0, p.length, Endian.little),
        )
        ..add(p);
    }
    b.add([0, 0]);
    return Fsb5Sample(
      index: 0,
      frequency: setup.rate,
      channels: setup.channels,
      numSamples: numSamples,
      data: b.takeBytes(),
      chunks: const [],
      vorbisSetupCrc: crc ?? setupCrc,
    );
  }

  final audio = [
    for (final (i, long) in [true, true, false, true, true, true].indexed)
      packet(long, i),
  ];

  test('ogg pages carry valid CRCs and headers in order', () {
    final pages = readPages(vorbisToOgg(sample(audio), name: 'x'));
    final packets = [for (final (_, _, ps) in pages) ...ps];
    expect(packets[0].sublist(0, 7), [1, ...ascii.encode('vorbis')]);
    expect(packets[0][11], setup.channels);
    expect(packets[1].sublist(0, 7), [3, ...ascii.encode('vorbis')]);
    expect(packets[2], base64.decode(setup.packet));
    expect(packets.sublist(3), audio);
    expect(pages.first.$1 & 2, 2, reason: 'beginning of stream');
    expect(pages.last.$1 & 4, 4, reason: 'end of stream');
  });

  test('granules follow prev/4 + cur/4; last = sample count', () {
    final pages = readPages(vorbisToOgg(sample(audio), name: 'x'));
    final granules = [for (final (_, g, _) in pages) g];
    // Headers 0, 0; first audio page after 3 packets: 0 + (512 + 512) + (512 + 64) = 1600.
    expect(granules, [0, 0, 1600, 4000]);
  });

  // Ep202's voice line 386446147 is the one sample of S2 with setup
  // 632b1fac (a census of every voice sample of both seasons).
  test('the table holds every setup of the census, each under its CRC', () {
    final census = [
      for (final l in File('tool/setup_crcs.txt').readAsLinesSync())
        if (l.trim().isNotEmpty && !l.startsWith('#')) int.parse(l, radix: 16),
    ];
    expect(census, contains(0x632b1fac));
    expect(vorbisSetups.keys.toSet(), census.toSet());
    for (final MapEntry(:key, :value) in vorbisSetups.entries) {
      expect(_crc32(base64.decode(value.packet)), key);
    }
  });

  test('unknown setup CRC throws', () {
    expect(
      () => vorbisToOgg(sample(audio, crc: 0x12345678), name: 'x'),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'm',
          contains('12345678'),
        ),
      ),
    );
  });

  test('blocksizes come from the setup entry (512/4096 setups)', () {
    final custom = {
      setupCrc: (
        channels: setup.channels,
        rate: setup.rate,
        quality: -0.1,
        blocksizes: (512, 4096),
        packet: setup.packet,
      ),
    };
    final pages = readPages(
      vorbisToOgg(sample(audio, numSamples: 7000), name: 'x', setups: custom),
    );
    // id header: blocksize byte 0xC9 (2^9 / 2^12).
    expect(pages.first.$3.single[28], 0xC9);
    // First audio page after 3 packets: (1024 + 1024) + (1024 + 128) = 3200.
    expect([for (final (_, g, _) in pages) g], [0, 0, 3200, 7000]);
  });

  test('a stream whose packets cannot cover the sample count throws', () {
    expect(
      () => vorbisToOgg(sample(audio, numSamples: 1000000), name: 'x'),
      throwsFormatException,
    );
  });
}

int _crc32(List<int> bytes) {
  var c = 0xFFFFFFFF;
  for (final b in bytes) {
    c ^= b;
    for (var k = 0; k < 8; k++) {
      c = c & 1 != 0 ? (c >> 1) ^ 0xEDB88320 : c >> 1;
    }
  }
  return c ^ 0xFFFFFFFF;
}
