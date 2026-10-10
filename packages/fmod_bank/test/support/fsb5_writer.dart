import 'dart:convert';
import 'dart:typed_data';

const rates = [
  4000,
  8000,
  11000,
  11025,
  16000,
  22050,
  24000,
  32000,
  44100,
  48000,
  96000,
];
const chans = [1, 2, 6, 8];

typedef SampleSpec = ({
  int rate,
  int channels,
  int numSamples,
  Uint8List data,
  List<(int, Uint8List)> chunks,
  String? name,
});

/// Test-only FSB5 v1 writer (docs/formats/audio.md "FSB5 layout").
Uint8List writeFsb5({required int codec, required List<SampleSpec> samples}) {
  final headers = BytesBuilder();
  final data = BytesBuilder();
  for (final s in samples) {
    while (data.length % 32 != 0) {
      data.addByte(0);
    }
    final offset = data.length;
    data.add(s.data);
    final mode =
        (s.chunks.isEmpty ? 0 : 1) |
        rates.indexOf(s.rate) << 1 |
        chans.indexOf(s.channels) << 5 |
        (offset >> 5) << 7 |
        s.numSamples << 34;
    headers.add(_u64(mode));
    for (final (i, (type, payload)) in s.chunks.indexed) {
      final more = i < s.chunks.length - 1 ? 1 : 0;
      headers.add(_u32(type << 25 | payload.length << 1 | more));
      headers.add(payload);
    }
  }
  final names = BytesBuilder();
  if (samples.any((s) => s.name != null)) {
    final strings = BytesBuilder();
    final offsets = <int>[];
    for (final s in samples) {
      offsets.add(4 * samples.length + strings.length);
      strings
        ..add(utf8.encode(s.name ?? ''))
        ..addByte(0);
    }
    for (final o in offsets) {
      names.add(_u32(o));
    }
    names.add(strings.takeBytes());
  }
  final sh = headers.takeBytes(), nt = names.takeBytes(), d = data.takeBytes();
  final out = BytesBuilder()
    ..add(ascii.encode('FSB5'))
    ..add(_u32(1)) // version
    ..add(_u32(samples.length))
    ..add(_u32(sh.length))
    ..add(_u32(nt.length))
    ..add(_u32(d.length))
    ..add(_u32(codec))
    ..add(Uint8List(0x3C - 0x1C))
    ..add(sh)
    ..add(nt)
    ..add(d);
  return out.takeBytes();
}

Uint8List _u32(int v) =>
    Uint8List(4)..buffer.asByteData().setUint32(0, v, Endian.little);
Uint8List _u64(int v) =>
    Uint8List(8)..buffer.asByteData().setUint64(0, v, Endian.little);
