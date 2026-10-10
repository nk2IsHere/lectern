import 'dart:typed_data';

/// MPEG frames copied out of an FSB5 stream, padding removed.
class Mp3Remux {
  Mp3Remux(this.bytes, this.frames, this.samplesPerFrame, this.trailingBytes);
  final Uint8List bytes;
  final int frames, samplesPerFrame;

  /// Bytes dropped at the end: a truncated frame or a cut-off header.
  final int trailingBytes;
}

// Bitrates in kbps by (version, layer); version 3 = MPEG-1, 2 = MPEG-2, 0 = MPEG-2.5.
const _mpeg1L3 = [
  0,
  32,
  40,
  48,
  56,
  64,
  80,
  96,
  112,
  128,
  160,
  192,
  224,
  256,
  320,
];
const _mpeg1L2 = [
  0,
  32,
  48,
  56,
  64,
  80,
  96,
  112,
  128,
  160,
  192,
  224,
  256,
  320,
  384,
];
const _mpeg2L23 = [
  0,
  8,
  16,
  24,
  32,
  40,
  48,
  56,
  64,
  80,
  96,
  112,
  128,
  144,
  160,
];
const _rates = {
  3: [44100, 48000, 32000],
  2: [22050, 24000, 16000],
  0: [11025, 12000, 8000],
};

/// (frame size, samples per frame) of a Layer II/III frame header at [p], or null.
(int, int)? _frame(Uint8List b, int p) {
  if (p + 4 > b.length || b[p] != 0xFF || b[p + 1] & 0xE0 != 0xE0) return null;
  final version = b[p + 1] >> 3 & 3, layer = b[p + 1] >> 1 & 3;
  final bitrateIndex = b[p + 2] >> 4, rateIndex = b[p + 2] >> 2 & 3;
  final padding = b[p + 2] >> 1 & 1;
  if (version == 1 ||
      rateIndex == 3 ||
      bitrateIndex == 0 ||
      bitrateIndex == 15) {
    return null;
  }
  final List<int> table;
  final int spf;
  switch (layer) {
    case 1: // Layer III
      table = version == 3 ? _mpeg1L3 : _mpeg2L23;
      spf = version == 3 ? 1152 : 576;
    case 2: // Layer II
      table = version == 3 ? _mpeg1L2 : _mpeg2L23;
      spf = 1152;
    default:
      return null;
  }
  final bitrate = table[bitrateIndex] * 1000;
  final rate = _rates[version]![rateIndex];
  return (spf ~/ 8 * bitrate ~/ rate + padding, spf);
}

/// Lossless remux of an FSB5 MPEG stream (docs/formats/audio.md): every frame copied
/// byte-for-byte. Zero padding between frames is dropped. The stream ends at a frame
/// that doesn't fit, or at a sync word whose header is cut short or unusable (seen at
/// the end of 1,806 of 19,998 S1 voice files); those bytes are counted, not copied.
/// Any other byte that isn't a frame is a [FormatException].
///
/// With [numSamples] (the FSB5 header's count), a stream whose frames can't hold that
/// many samples is a [FormatException] too: a short stream never passes as converted.
Mp3Remux mpegToMp3(Uint8List stream, {int? numSamples}) {
  final out = BytesBuilder(copy: false);
  var p = 0, frames = 0, spf = 0;
  while (p < stream.length) {
    if (stream[p] == 0) {
      p++;
      continue;
    }
    final f = _frame(stream, p);
    // A cut-off or unusable header ends the stream only within the last frame's worth
    // of bytes (1,441 = the largest Layer III frame); earlier it's corruption.
    if (f == null && stream[p] == 0xFF && stream.length - p < 1441) break;
    if (f == null) {
      throw FormatException(
        'MPEG: byte 0x${stream[p].toRadixString(16)} at $p is neither a frame nor padding',
      );
    }
    final (size, samples) = f;
    if (p + size > stream.length) break; // truncated trailing frame
    out.add(Uint8List.sublistView(stream, p, p + size));
    frames++;
    spf = samples;
    p += size;
  }
  if (numSamples != null && (frames == 0 || frames * spf < numSamples)) {
    throw FormatException(
      'MPEG: $frames frames hold ${frames * spf} samples, header says $numSamples',
    );
  }
  return Mp3Remux(out.takeBytes(), frames, spf, stream.length - p);
}
