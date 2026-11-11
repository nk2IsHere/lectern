import 'dart:convert';
import 'dart:typed_data';

const _rates = [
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
const _channels = [1, 2, 6, 8];

/// One sample (subsong) of an FSB5.
class Fsb5Sample {
  Fsb5Sample({
    required this.index,
    required this.frequency,
    required this.channels,
    required this.numSamples,
    required this.data,
    required this.chunks,
    this.name,
    this.vorbisSetupCrc,
  });
  final int index, frequency, channels, numSamples;
  final String? name;

  /// CRC32 of the Vorbis setup packet (chunk type 11); null for other codecs.
  final int? vorbisSetupCrc;

  /// This sample's encoded stream (up to the next sample's 32-aligned start).
  final Uint8List data;
  final List<(int type, Uint8List payload)> chunks;
}

/// FMOD sound bank v1 (docs/formats/audio.md "FSB5 layout").
class Fsb5 {
  Fsb5._(this.version, this.codec, this.samples, this.size);

  factory Fsb5.parse(Uint8List bytes, {int offset = 0}) {
    Never bad(String m) => throw FormatException('FSB5: $m');
    if (bytes.length < offset + 0x3C ||
        ascii.decode(bytes.sublist(offset, offset + 4), allowInvalid: true) !=
            'FSB5') {
      bad('missing FSB5 magic at $offset');
    }
    final d = ByteData.sublistView(bytes);
    int u32(int o) => d.getUint32(offset + o, Endian.little);
    final version = u32(4), count = u32(8), shSize = u32(12);
    final ntSize = u32(16), dataSize = u32(20), codec = u32(24);
    final header = version == 1 ? 0x3C : 0x40;
    final shBase = offset + header;
    final ntBase = shBase + shSize;
    final dataBase = ntBase + ntSize;
    final size = header + shSize + ntSize + dataSize;
    if (offset + size > bytes.length) {
      bad('needs $size bytes at $offset, have ${bytes.length - offset}');
    }

    final raw = <({int mode, List<(int, Uint8List)> chunks})>[];
    var p = shBase;
    for (var i = 0; i < count; i++) {
      if (p + 8 > ntBase) bad('sample header $i overruns');
      final mode = d.getUint64(p, Endian.little);
      p += 8;
      final chunks = <(int, Uint8List)>[];
      if (mode & 1 != 0) {
        while (true) {
          if (p + 4 > ntBase) bad('chunk of sample $i overruns');
          final word = d.getUint32(p, Endian.little);
          final type = word >> 25 & 0x7F, len = word >> 1 & 0xFFFFFF;
          if (p + 4 + len > ntBase) bad('chunk $type of sample $i overruns');
          chunks.add((type, Uint8List.sublistView(bytes, p + 4, p + 4 + len)));
          p += 4 + len;
          if (word & 1 == 0) break;
        }
      }
      raw.add((mode: mode, chunks: chunks));
    }

    String? nameOf(int i) {
      if (ntSize == 0) return null;
      if (4 * i + 4 > ntSize) bad('name table holds no offset for sample $i');
      final o = ntBase + d.getUint32(ntBase + 4 * i, Endian.little);
      if (o >= dataBase) bad('name of sample $i starts outside the name table');
      var e = o;
      while (e < dataBase && bytes[e] != 0) {
        e++;
      }
      return utf8.decode(bytes.sublist(o, e), allowMalformed: true);
    }

    final starts = [for (final r in raw) (r.mode >> 7 & 0x07FFFFFF) << 5];
    final samples = <Fsb5Sample>[];
    for (var i = 0; i < count; i++) {
      final mode = raw[i].mode;
      final start = starts[i], end = i + 1 < count ? starts[i + 1] : dataSize;
      if (end < start || end > dataSize) bad('sample $i data [$start, $end)');
      var rate = (mode >> 1 & 0xF) < _rates.length
          ? _rates[mode >> 1 & 0xF]
          : 0;
      var channels = _channels[mode >> 5 & 3];
      int? setup;
      var layers = 1;
      for (final (type, payload) in raw[i].chunks) {
        final pd = ByteData.sublistView(payload);
        switch (type) {
          case 1 when payload.isNotEmpty:
            channels = payload[0];
          case 2 when payload.length >= 4:
            rate = pd.getInt32(0, Endian.little);
          case 11 when payload.length >= 4:
            setup = pd.getUint32(0, Endian.little);
          // Vorbis intra-layers: one Vorbis stream of channels × layers
          // channels (S2's quad `AMB_Cave_CreakyDirty`) [SRC vgmstream
          // fsb5.c] [ORACLE fmod109 its quad capture].
          case 14 when payload.length >= 4:
            layers = pd.getUint32(0, Endian.little);
        }
      }
      if (layers > 1) channels *= layers;
      samples.add(
        Fsb5Sample(
          index: i,
          frequency: rate,
          channels: channels,
          numSamples: mode >> 34 & 0x3FFFFFFF,
          data: Uint8List.sublistView(bytes, dataBase + start, dataBase + end),
          chunks: raw[i].chunks,
          name: nameOf(i),
          vorbisSetupCrc: setup,
        ),
      );
    }
    return Fsb5._(version, codec, samples, size);
  }

  final int version;

  /// 11 MPEG, 15 Vorbis, … (FMOD_SOUND_FORMAT).
  final int codec;
  final List<Fsb5Sample> samples;

  /// Header + sample headers + names + data.
  final int size;
}
