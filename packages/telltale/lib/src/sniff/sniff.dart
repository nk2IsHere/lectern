import 'dart:typed_data';

/// How many leading bytes [sniff] looks at.
const sniffHeadLength = 64;

const _fsb5Codecs = [
  'none', 'pcm8', 'pcm16', 'pcm24', 'pcm32', 'pcmfloat', 'gcadpcm', //
  'imaadpcm', 'vag', 'hevag', 'xma', 'mpeg', 'celt', 'at9', 'xwma', 'vorbis',
  'fadpcm',
];
const _metaMagics = {'MSV5', 'MSV6', 'MSV4', 'MBIN', 'MTRE', 'MBES', 'MCOM'};

/// Identifies content from its first bytes, independent of the file
/// extension. Kinds are documented in docs/formats/metastream-and-files.md.
String sniff(Uint8List head) {
  if (head.isEmpty) return 'empty';
  String ascii(int from, int len) => head.length >= from + len
      ? String.fromCharCodes(head.sublist(from, from + len))
      : '';
  final m4 = ascii(0, 4);
  final reversed = m4.split('').reversed.join();
  if (_metaMagics.contains(reversed)) return 'meta:$reversed';
  if (m4 == 'FSB5') {
    if (head.length < 28) return 'fsb5:?';
    final mode = ByteData.sublistView(head).getUint32(24, Endian.little);
    return 'fsb5:${mode < _fsb5Codecs.length ? _fsb5Codecs[mode] : 'mode$mode'}';
  }
  if (m4 == 'RIFF' && head.length >= 12) {
    final form = ascii(8, 4);
    return form == 'FEV ' ? 'fmod-bank' : 'riff:${form.trim()}';
  }
  if (head.length >= 4 && head[0] == 0x1B && head[1] == 0x4C) {
    if (head[2] == 0x45 && head[3] == 0x6E) return 'lua:LEn';
    if (head[2] == 0x45 && head[3] == 0x6F) return 'lua:LEo';
    if (head[2] == 0x75 && head[3] == 0x61) return 'lua:bytecode';
  }
  if (m4 == 'NCTT' || m4 == 'ZCTT' || m4 == 'ECTT') return 'ttarch2:$m4';
  if (head.length >= 4 &&
      head[0] == 0xD1 &&
      head[1] == 0x0A &&
      head[2] == 0xE1 &&
      head[3] == 0x87) {
    return 't3fxpreloadpack';
  }
  if (m4 == 'SFPK') return 'sfk';
  var printable = true;
  for (final c in head) {
    if (c < 0x20 && c != 0x09 && c != 0x0A && c != 0x0D) {
      printable = false;
      break;
    }
  }
  if (printable) {
    final t = String.fromCharCodes(head).trimLeft();
    return t.startsWith('<?xml') || t.startsWith('<') ? 'xml' : 'text';
  }
  return 'unknown';
}
