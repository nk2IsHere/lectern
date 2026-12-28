// The length of a voice recording from its file's own numbers, without
// decoding it.
import 'dart:typed_data';

import 'package:mcsm_paths/mcsm_paths.dart';

// alloc-cold: once per line of a chore that loads with the mod.
/// The seconds of the voice recording [f], an MP3 file of one bit rate (S1) or
/// an Ogg Vorbis file (S2). Null for a file of another form.
double? voiceSeconds(GameFile f) {
  final size = f.length;
  if (size < 64) return null;
  final head = f.range(0, 64);
  if (head[0] == 0x4f && head[1] == 0x67) return _ogg(f, head, size);
  if (head[0] != 0xff || head[1] & 0xe0 != 0xe0) return null;
  // The bit rates of MPEG 1 and MPEG 2, layer 3, in kbit/s.
  const one = [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256];
  const two = [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160];
  final rates = (head[1] >> 3) & 3 == 3 ? [...one, 320] : two;
  final at = head[2] >> 4;
  if (at == 0 || at >= rates.length) return null;
  return size * 8 / (rates[at] * 1000);
}

/// The samples of the last page over the rate of the first packet.
double? _ogg(GameFile f, Uint8List head, int size) {
  final rate = ByteData.sublistView(head).getUint32(40, Endian.little);
  if (rate == 0) return null;
  // A page has at most 65307 bytes.
  final from = size > 65307 ? size - 65307 : 0;
  final b = f.range(from, size - from);
  for (var i = b.length - 14; i >= 0; i--) {
    if (b[i] == 0x4f && b[i + 1] == 0x67 && b[i + 2] == 0x67) {
      if (b[i + 3] != 0x53) continue;
      return ByteData.sublistView(b).getInt64(i + 6, Endian.little) / rate;
    }
  }
  return null;
}
