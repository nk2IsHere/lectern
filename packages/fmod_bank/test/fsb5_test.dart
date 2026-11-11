import 'dart:typed_data';

import 'package:fmod_bank/fmod_bank.dart';
import 'package:test/test.dart';

import 'support/fsb5_writer.dart';

void main() {
  Uint8List bytes(int n, int seed) =>
      Uint8List.fromList(List.generate(n, (i) => (i * 31 + seed) & 0xff));

  test('parses mode word fields and chunks', () {
    final setup = Uint8List(8)
      ..buffer.asByteData().setUint32(0, 0xDEADBEEF, Endian.little);
    final f = Fsb5.parse(
      writeFsb5(
        codec: 15,
        samples: [
          (
            rate: 44100,
            channels: 1,
            numSamples: 1000,
            data: bytes(70, 1),
            chunks: [(11, setup)],
            name: null,
          ),
          (
            rate: 48000,
            channels: 2,
            numSamples: 77777,
            data: bytes(33, 2),
            chunks: [],
            name: null,
          ),
        ],
      ),
    );
    expect(f.version, 1);
    expect(f.codec, 15);
    expect(f.samples, hasLength(2));
    final a = f.samples[0], b = f.samples[1];
    expect((a.frequency, a.channels, a.numSamples), (44100, 1, 1000));
    expect(a.vorbisSetupCrc, 0xDEADBEEF);
    expect((b.frequency, b.channels, b.numSamples), (48000, 2, 77777));
    expect(b.vorbisSetupCrc, isNull);
    expect(a.chunks.single.$1, 11);
  });

  test('Vorbis intra-layers multiply the channels', () {
    final layers = Uint8List(4)
      ..buffer.asByteData().setUint32(0, 4, Endian.little);
    final f = Fsb5.parse(
      writeFsb5(
        codec: 15,
        samples: [
          (
            rate: 48000,
            channels: 1,
            numSamples: 1000,
            data: bytes(70, 1),
            chunks: [(14, layers)],
            name: null,
          ),
        ],
      ),
    );
    expect(f.samples.single.channels, 4);
  });

  test('stream sizes follow data offsets; names read', () {
    final f = Fsb5.parse(
      writeFsb5(
        codec: 11,
        samples: [
          (
            rate: 44100,
            channels: 1,
            numSamples: 10,
            data: bytes(70, 1),
            chunks: [],
            name: 'one',
          ),
          (
            rate: 44100,
            channels: 1,
            numSamples: 10,
            data: bytes(33, 2),
            chunks: [],
            name: 'two',
          ),
        ],
      ),
    );
    expect(f.samples[0].name, 'one');
    expect(f.samples[1].name, 'two');
    // Sample 0's stream runs to sample 1's 32-aligned offset (70 bytes + 26 padding).
    expect(f.samples[0].data.sublist(0, 70), bytes(70, 1));
    expect(f.samples[0].data.length, 96);
    expect(f.samples[1].data, bytes(33, 2));
  });

  test('bad magic throws FormatException', () {
    expect(() => Fsb5.parse(Uint8List(64)), throwsFormatException);
  });

  test('name offsets outside the name table throw FormatException', () {
    final b = writeFsb5(
      codec: 11,
      samples: [
        (
          rate: 44100,
          channels: 1,
          numSamples: 10,
          data: bytes(8, 1),
          chunks: [],
          name: 'one',
        ),
      ],
    );
    // The single name offset sits right after the 0x3C header + 8-byte sample header.
    b.buffer.asByteData().setUint32(0x3C + 8, 0x7FFFFFFF, Endian.little);
    expect(() => Fsb5.parse(b), throwsFormatException);
  });
}
