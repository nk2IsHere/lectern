import 'dart:convert';
import 'dart:typed_data';

import 'package:prismarine_assets/prismarine_assets.dart';
import 'package:telltale/telltale.dart';

part 'texture_convert_v9.dart';

String _wrap(int w) => switch (w) {
  1 => 'repeat',
  _ => 'clamp',
};

/// [t]'s description in the keys of its KTX2 file's `telltale.` values,
/// with [mipFiles] the shipped mip levels below its base. No texel is
/// decoded.
Map<String, Object?> textureSidecar(TextureInfo t, {int mipFiles = 0}) =>
    t.version == 9 ? _sidecarV9(t, mipFiles) : _sidecarV5(t, mipFiles);

/// The shipped mip levels below [t]'s base. The exe uploads every stored
/// level and samples them, as a point-sampled texture's D3DTEXF_POINT mips
/// [ORACLE ep101 apitrace]. They are not a box filter of the level above.
int shippedMipFiles(TextureInfo t) {
  var n = 0;
  for (var k = 1; k < t.mipCount && t.hasMip(k); k++) {
    n++;
  }
  return n;
}

/// The KTX2 file of texture [t] (`textures/<stem>.ktx2` in a slice): every
/// stored level and layer as stored, with its description as `telltale.`
/// values ([textureSidecar]) that record [mipFiles], by default
/// [shippedMipFiles].
Uint8List textureKtx2File(TextureInfo t, {int? mipFiles}) =>
    _ktx2(t, textureSidecar(t, mipFiles: mipFiles ?? shippedMipFiles(t)));

Map<String, Object?> _sidecarV5(TextureInfo t, int mipFiles) => {
  'name': t.name,
  'width': t.width,
  'height': t.height,
  'sourceFormat': t.format,
  'type': t.type,
  'colorSpace': t.gamma == 1 ? 'srgb' : 'linear',
  'filter': t.pointSampled ? 'nearest' : 'linear',
  'wrapU': _wrap(t.wrapU),
  'wrapV': _wrap(t.wrapV),
  'alphaMode': t.alphaMode,
  'hdrLightmapScale': t.hdrLightmapScale,
  'importScale': t.importScale,
  'importSpecularPower': t.importSpecularPower,
  'specularGlossExponent': t.specularGlossExponent,
  'toonGradientCutoff': t.toonGradientCutoff,
  'uvOffset': t.uvOffset,
  'uvScale': t.uvScale,
  'mipCount': t.mipCount,
  if (mipFiles > 0) 'mipFiles': mipFiles,
};

/// One level's [top] bytes at [width]×[height] → RGBA8.
Uint8List decodeTextureLevel(
  TextureInfo t,
  Uint8List top,
  int width,
  int height,
) {
  return switch (t.format) {
    0x40 => decodeBc1(top, width, height),
    0x09 || 0x0b || 0x22 => _decodeV9(t.format, top),
    0x42 => decodeBc3(top, width, height),
    0x0a => Uint8List.fromList(top),
    // A4R4G4B4: little-endian words, alpha in the top nibble (font pages).
    0x04 => () {
      final o = Uint8List(top.length * 2);
      for (var i = 0; i < top.length; i += 2) {
        final v = top[i] | (top[i + 1] << 8);
        final p = i * 2;
        o[p] = ((v >> 8) & 0xf) * 17;
        o[p + 1] = ((v >> 4) & 0xf) * 17;
        o[p + 2] = (v & 0xf) * 17;
        o[p + 3] = ((v >> 12) & 0xf) * 17;
      }
      return o;
    }(),
    // A8: D3D9 samples it as (0, 0, 0, a).
    0x10 => Uint8List.fromList([
      for (final a in top) ...[0, 0, 0, a],
    ]),
    0x11 => Uint8List.fromList([
      for (final l in top) ...[l, l, l, 255],
    ]), // L8
    0x00 => () {
      final o = Uint8List(top.length);
      for (var i = 0; i < top.length; i += 4) {
        o[i] = top[i + 2];
        o[i + 1] = top[i + 1];
        o[i + 2] = top[i];
        o[i + 3] = top[i + 3];
      }
      return o;
    }(),
    _ => throw TelltaleFormatError(
      'unsupported texture format 0x${t.format.toRadixString(16)}',
      source: t.name,
    ),
  };
}
