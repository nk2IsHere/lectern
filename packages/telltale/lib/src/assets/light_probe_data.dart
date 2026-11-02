import 'dart:convert';
import 'dart:typed_data';

import '../errors.dart';

/// A scene's LightEnv probe set (`.probe`, LightProbeData; see
/// formats/telltale/visual/shading.md, "LightProbeData `.probe` (S1)").
///
/// MSV5 header, `[b]String mName`, `i32 mVersion` (1), `i32 T`, `i32 P`, then
/// one blob: T × 72-byte tetrahedra (`f32 M[3][4]`, `i32 neighbour[4]`,
/// `u16 point[4]`), P × 12-byte positions, P × 12-byte hull rays and P ×
/// 56-byte ProbeSH (`i16 R[9], G[9], B[9]`, pad; value = i16 × 32/32767).
class LightProbeData {
  LightProbeData._(
    this.name,
    this.version,
    this.tetrahedraCount,
    this.probeCount,
    this.blob,
  );

  final String name;
  final int version, tetrahedraCount, probeCount;
  final Uint8List blob;

  static LightProbeData parse(Uint8List b) {
    Never bad(String m) => throw TelltaleFormatError('probe: $m');
    if (b.length < 20 || ascii.decode(b.sublist(0, 4)) != '5VSM') {
      bad('not MSV5');
    }
    final h = ByteData.sublistView(b);
    final n = h.getUint32(16, Endian.little);
    var o = 20 + 12 * n;
    if (o + 8 > b.length) bad('truncated header');
    final block = h.getUint32(o, Endian.little);
    final len = h.getUint32(o + 4, Endian.little);
    if (block != 8 + len || o + block + 12 > b.length) {
      bad('name block $block (length $len)');
    }
    final name = latin1.decode(b.sublist(o + 8, o + 8 + len));
    o += block;
    final version = h.getInt32(o, Endian.little);
    final t = h.getInt32(o + 4, Endian.little);
    final p = h.getInt32(o + 8, Endian.little);
    o += 12;
    if (version != 1) {
      bad('mVersion $version (the legacy path 0x6ccfb0 is not ported)');
    }
    final size = 72 * t + 80 * p;
    if (t < 0 || p < 0 || o + size > b.length) {
      bad('blob of $size bytes truncated');
    }
    for (var i = o + size; i < b.length; i++) {
      if (b[i] != 0) bad('non-zero trailing byte at $i');
    }
    return LightProbeData._(
      name,
      version,
      t,
      p,
      Uint8List.sublistView(b, o, o + size),
    );
  }
}
