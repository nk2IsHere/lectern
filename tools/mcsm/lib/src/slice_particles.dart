import 'dart:typed_data';

import 'package:telltale/telltale.dart';

/// A `.particle`'s per-animation property samples (1024 × 12 floats over
/// normalised life: offset xyz, unused, a 2×2 corner matrix, colour RGBA;
/// research/2026-10-13/REPORT-particles.md §1.3) read from its textures.
///
/// The exe's particle shader samples the textures, not the floats
/// (`sParticlePositionMap`, `sParticleOrientationMap`, `sParticleColorMap`):
/// texture i, row a holds floats 4i..4i+3 of animation a. Ep106's copies of
/// the particles (fx_smoke 13 KB beside Ep105's 57 KB) ship with
/// `mDataFlags` 0, so no `ParticlePropertySamples`; the textures are all
/// there is, as ARGB8 (0, value / 255) and A16B16G16R16F (0x22), the
/// formats Ep106-108 use (Ep101-105's copies use A8/DXT1/DXT5 beside their
/// floats). Against Ep107-108's floats the textures are within 0.002.
///
/// Returns null for an animation the textures don't cover, or when the
/// textures aren't the expected shape.
List<Float32List?>? particleSamplesFromTextures(
  MetaObject root,
  Uint8List async,
) {
  final anims = (root['mAnimations'] as List).length;
  final textures = (root.extra['textures'] as List?) ?? const [];
  final present = [for (final t in textures) ?(t as MetaObject?)];
  if (present.length < 3) return null;
  final spans = TextureInfo.embeddedSpans(present, async);
  // Floats 4i..4i+3 for i = 0..2 (the fourth texture, Rotation3D, is
  // identity in S1 and isn't part of the 12).
  final maps = <(TextureInfo, Uint8List)>[];
  var span = 0;
  for (var i = 0; i < textures.length && maps.length < 3; i++) {
    final t = textures[i] as MetaObject?;
    if (t == null) return null;
    maps.add((TextureInfo.fromObject(t, spans[span]), spans[span]));
    span++;
  }
  final out = <Float32List?>[];
  for (var a = 0; a < anims; a++) {
    final s = Float32List(1024 * 12);
    var ok = true;
    for (var i = 0; i < 3 && ok; i++) {
      final (info, data) = maps[i];
      if (info.width != 1024 || a >= info.height) {
        ok = false;
        break;
      }
      final r = info.regions
          .where((r) => r.face == 0 && r.mip == 0)
          .firstOrNull;
      if (r == null) {
        ok = false;
        break;
      }
      final bd = ByteData.sublistView(data);
      for (var k = 0; k < 1024; k++) {
        final List<double> px;
        switch (info.format) {
          case 0x00: // A8R8G8B8: bytes B, G, R, A
            final p = r.offset + a * r.pitch + k * 4;
            px = [
              data[p + 2] / 255,
              data[p + 1] / 255,
              data[p] / 255,
              data[p + 3] / 255,
            ];
          case 0x22: // A16B16G16R16F: halves R, G, B, A
            final p = r.offset + a * r.pitch + k * 8;
            px = [
              for (var c = 0; c < 4; c++)
                halfToDouble(bd.getUint16(p + c * 2, Endian.little)),
            ];
          default:
            ok = false;
            px = const [];
        }
        if (!ok) break;
        for (var c = 0; c < 4; c++) {
          s[k * 12 + i * 4 + c] = px[c];
        }
      }
    }
    out.add(ok ? s : null);
  }
  return out;
}
