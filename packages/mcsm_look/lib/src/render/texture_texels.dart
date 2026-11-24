// A texture's KTX2 levels as the RGBA8 texels the look samples: the stored
// blocks or bytes decoded as the slicer decoded them into its PNGs
// (mcsm_convert's decodeTextureLevel), and as Direct3D 9 samples them: A8
// as (0, 0, 0, a), L8 as (l, l, l, 255). The cook fills S1's texture arrays
// with them and S1's look uploads them, so both sample the same texels.
import 'dart:typed_data';

import 'package:prismarine_assets/prismarine_assets.dart';

/// Level [l] of [k] as RGBA8.
Uint8List ktx2LevelRgba8(Ktx2Image k, int l) {
  final w = k.width >> l < 1 ? 1 : k.width >> l;
  final h = k.height >> l < 1 ? 1 : k.height >> l;
  final b = k.levels[l];
  switch (k.format) {
    case Ktx2Format.bc1 || Ktx2Format.bc1Srgb:
      return decodeBc1(b, w, h);
    case Ktx2Format.bc3 || Ktx2Format.bc3Srgb:
      return decodeBc3(b, w, h);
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
    default:
      throw ArgumentError('no RGBA8 texels for KTX2 format ${k.format.name}');
  }
}
