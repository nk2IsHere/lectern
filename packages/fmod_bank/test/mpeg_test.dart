import 'dart:typed_data';

import 'package:fmod_bank/fmod_bank.dart';
import 'package:test/test.dart';

/// One MPEG frame: [header] then a body pattern up to [size] bytes.
Uint8List frame(List<int> header, int size, int seed) => Uint8List.fromList([
  ...header,
  for (var i = 4; i < size; i++)
    (i * 7 + seed) & 0xff | 1, // never 0, never a sync
]);

// MPEG-1 Layer III, 64 kbps, 44.1 kHz, no padding, mono: 144 × 64000 / 44100 = 208 bytes.
Uint8List mpeg1(int seed) => frame([0xFF, 0xFB, 0x50, 0xC4], 208, seed);

void main() {
  test('strips zero padding between frames', () {
    final a = mpeg1(1), b = mpeg1(2);
    final r = mpegToMp3(Uint8List.fromList([...a, 0, 0, 0, 0, ...b]));
    expect(r.frames, 2);
    expect(r.samplesPerFrame, 1152);
    expect(r.bytes, [...a, ...b]);
  });

  test('truncated trailing frame is dropped', () {
    final a = mpeg1(1), b = mpeg1(2), c = mpeg1(3);
    final r = mpegToMp3(Uint8List.fromList([...a, ...b, ...c.sublist(0, 50)]));
    expect(r.frames, 2);
    expect(r.bytes, [...a, ...b]);
  });

  test('non-padding garbage throws', () {
    expect(
      () =>
          mpegToMp3(Uint8List.fromList([...mpeg1(1), 0x12, 0x34, ...mpeg1(2)])),
      throwsFormatException,
    );
  });

  test('MPEG-2 Layer III uses 576 samples per frame', () {
    // MPEG-2 L3, 40 kbps, 22.05 kHz: 72 × 40000 / 22050 = 130 bytes.
    final f = frame([0xFF, 0xF3, 0x50, 0xC4], 130, 5);
    final r = mpegToMp3(Uint8List.fromList([...f, ...f]));
    expect((r.frames, r.samplesPerFrame), (2, 576));
  });

  test('a header cut short at the end is dropped and counted', () {
    final a = mpeg1(1);
    final r = mpegToMp3(Uint8List.fromList([...a, 0xFF, 0xFB, 0x50]));
    expect(r.frames, 1);
    expect(r.bytes, a);
    expect(r.trailingBytes, 3);
    // A sync with an unusable header (free-format bitrate) also ends the stream.
    final r2 = mpegToMp3(
      Uint8List.fromList([...a, 0xFF, 0xFB, 0x00, 0x00, 1, 2]),
    );
    expect((r2.frames, r2.trailingBytes), (1, 6));
    // Mid-stream, an unusable header is an error, not a silent truncation.
    expect(
      () => mpegToMp3(
        Uint8List.fromList([0xFF, 0xFB, 0x00, 0x00, ...List.filled(2000, 1)]),
      ),
      throwsFormatException,
    );
  });

  test('with a sample count, too few frames throw', () {
    final two = Uint8List.fromList([...mpeg1(1), ...mpeg1(2)]);
    expect(mpegToMp3(two, numSamples: 2304).frames, 2);
    expect(() => mpegToMp3(two, numSamples: 5000), throwsFormatException);
    expect(
      () => mpegToMp3(Uint8List(10), numSamples: 1),
      throwsFormatException,
    );
  });
}
