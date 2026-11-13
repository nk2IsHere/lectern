import 'dart:typed_data';

import 'package:telltale/telltale.dart';

/// The tetrahedral mesh of an S2 `.probe` (LightProbeData, MSV6;
/// formats/s2/lighting.md "Light probes"): the TetrahedralMeshData after
/// its block size, as shipped (`i32 version, i32 T, i32 V`, T × 60-byte
/// tetrahedra, V × 12-byte positions). Probe-lit meshes locate their sample
/// point in it to weight the Enlighten probe sets' SH (formats/s2/
/// enlighten.md "Probe consumers"); its vertices are the probe sets' probes.
({Uint8List bytes, int tetrahedra, int vertices}) probeT3Mesh(Uint8List b) {
  Never bad(String m) => throw TelltaleFormatError('probe: $m');
  if (b.length < 20 || String.fromCharCodes(b.sublist(0, 4)) != '6VSM') {
    bad('not MSV6');
  }
  final h = ByteData.sublistView(b);
  var p = 20 + 12 * h.getUint32(16, Endian.little);
  if (p + 8 > b.length) bad('truncated header');
  p += h.getUint32(p, Endian.little); // mName's block counts its own size
  p += 4; // mVersion
  if (p + 16 > b.length) bad('truncated mesh header');
  final block = h.getUint32(p, Endian.little);
  final t = h.getInt32(p + 8, Endian.little);
  final v = h.getInt32(p + 12, Endian.little);
  if (t < 0 || v < 0 || 16 + 60 * t + 12 * v != block || p + block > b.length) {
    bad('mesh block $block for $t tetrahedra, $v vertices');
  }
  return (
    bytes: Uint8List.sublistView(b, p + 4, p + block),
    tetrahedra: t,
    vertices: v,
  );
}
