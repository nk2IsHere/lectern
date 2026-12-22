// A texture's KTX2 levels as RGBA8 texels. The stored blocks or bytes are
// decoded as mcsm_convert's decodeTextureLevel decodes them, and as
// Direct3D 9 samples them, A8 as (0, 0, 0, a) and L8 as (l, l, l, 255). The
// cook fills S1's texture arrays with them and S1's look uploads them, so
// both sample the same texels. The UI's pictures are made from them.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:prismarine_assets/prismarine_assets.dart';
import 'package:prismarine_bc7/prismarine_bc7.dart';

// alloc-cold: once per texture that a slice's lookups or the UI read.
/// The RGBA8 texels of level [level] of the first layer of the KTX2 file
/// [bytes], with its size.
({int width, int height, Uint8List rgba}) ktx2Rgba8(
  Uint8List bytes, {
  int level = 0,
}) {
  final k = readKtx2(bytes);
  final w = math.max(1, k.width >> level), h = math.max(1, k.height >> level);
  final all = ktx2LevelRgba8(k, level);
  return (
    width: w,
    height: h,
    rgba: all.length == w * h * 4
        ? all
        : Uint8List.sublistView(all, 0, w * h * 4),
  );
}

// alloc-cold: once per texture level that a cook or a lookup reads.
/// Level [l] of [k] as RGBA8, every layer of it for the formats stored
/// uncompressed and the first for BC1, BC3 and BC7.
Uint8List ktx2LevelRgba8(Ktx2Image k, int l) {
  final w = k.width >> l < 1 ? 1 : k.width >> l;
  final h = k.height >> l < 1 ? 1 : k.height >> l;
  final b = k.levels[l];
  switch (k.format) {
    case Ktx2Format.bc1 || Ktx2Format.bc1Srgb:
      return decodeBc1(b, w, h);
    case Ktx2Format.bc3 || Ktx2Format.bc3Srgb:
      return decodeBc3(b, w, h);
    case Ktx2Format.bc7 || Ktx2Format.bc7Srgb:
      return decodeBc7(Uint8List.sublistView(b, 0, bc7Length(w, h)), w, h);
    case Ktx2Format.rgba8 || Ktx2Format.rgba8Srgb:
      return Uint8List.fromList(b);
    case Ktx2Format.bgra8 || Ktx2Format.bgra8Srgb:
      final o = Uint8List(b.length);
      for (var i = 0; i < b.length; i += 4) {
        o[i] = b[i + 2];
        o[i + 1] = b[i + 1];
        o[i + 2] = b[i];
        o[i + 3] = b[i + 3];
      }
      return o;
    case Ktx2Format.a8:
      final o = Uint8List(b.length * 4);
      for (var i = 0; i < b.length; i++) {
        o[i * 4 + 3] = b[i];
      }
      return o;
    case Ktx2Format.r8:
      final o = Uint8List(b.length * 4);
      for (var i = 0; i < b.length; i++) {
        o[i * 4] = o[i * 4 + 1] = o[i * 4 + 2] = b[i];
        o[i * 4 + 3] = 255;
      }
      return o;
    case Ktx2Format.rg8:
      final o = Uint8List(b.length * 2);
      for (var i = 0; i < b.length ~/ 2; i++) {
        o[i * 4] = b[i * 2];
        o[i * 4 + 1] = b[i * 2 + 1];
        o[i * 4 + 3] = 255;
      }
      return o;
    // Each half clamped to 0 to 1, as S2's tetrahedral lookup is shown.
    case Ktx2Format.rgba16f:
      final d = ByteData.sublistView(b);
      final o = Uint8List(b.length ~/ 2);
      for (var i = 0; i < o.length; i++) {
        final v = _half(d.getUint16(i * 2, Endian.little));
        o[i] = (v.isNaN ? 0.0 : v.clamp(0.0, 1.0) * 255).round();
      }
      return o;
    case Ktx2Format.r32ui:
      return Uint8List.fromList(b);
  }
}

// alloc-cold: once per texel of an RGBA16F texture read whole.
double _half(int h) {
  final s = (h >> 15) & 1, e = (h >> 10) & 0x1f, m = h & 0x3ff;
  final double v;
  if (e == 0) {
    v = m * math.pow(2, -24).toDouble();
  } else if (e == 31) {
    v = m == 0 ? double.infinity : double.nan;
  } else {
    v = (1 + m / 1024) * math.pow(2, e - 15).toDouble();
  }
  return s == 1 ? -v : v;
}
