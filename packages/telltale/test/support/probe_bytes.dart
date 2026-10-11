import 'dart:typed_data';

/// A synthetic `.probe` (LightProbeData) in the layout of
/// research/2026-10-10/sp3e/probe/probe.py: MSV5 magic, 4 u32 section sizes,
/// one 12-byte class entry, the name block, `i32 version, T, P`, the blob.
Uint8List probeBytes({
  int t = 1,
  int p = 4,
  int version = 1,
  int trailing = 0,
}) {
  final blob = 72 * t + 80 * p;
  final data = 8 + 12 + blob + trailing;
  final b = ByteData(20 + 12 + data);
  var o = 0;
  for (final c in '5VSM'.codeUnits) {
    b.setUint8(o++, c);
  }
  b.setUint32(4, data - trailing, Endian.little);
  b.setUint32(8, 0, Endian.little);
  b.setUint32(12, trailing, Endian.little);
  b.setUint32(16, 1, Endian.little);
  o = 32;
  b.setUint32(o, 8, Endian.little);
  b.setUint32(o + 4, 0, Endian.little);
  o += 8;
  b.setInt32(o, version, Endian.little);
  b.setInt32(o + 4, t, Endian.little);
  b.setInt32(o + 8, p, Endian.little);
  o += 12;
  for (var i = 0; i < blob; i++) {
    b.setUint8(o + i, i & 0xff);
  }
  return b.buffer.asUint8List();
}
