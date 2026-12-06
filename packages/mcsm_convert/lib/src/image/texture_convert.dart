import 'dart:convert';
import 'dart:typed_data';

import 'package:prismarine_assets/prismarine_assets.dart';
import 'package:telltale/telltale.dart';

part 'texture_convert_v9.dart';

class ConvertedTexture {
  ConvertedTexture(
    this.png,
    this.sidecar, [
    this.mips = const [],
    this.layers = const [],
    this.raw,
    this.ktx2,
  ]);
  final Uint8List png;
  final Map<String, Object?> sidecar;

  /// The shipped mip levels 1… as PNGs (the sidecar's `mipFiles` counts
  /// them; `<stem>.mip<k>.png` in a slice).
  final List<Uint8List> mips;

  /// S2's further layers (cube faces, array or depth slices) 1…, each its
  /// mip 0 then, with mips, its levels 1… (`<stem>.layer<k>.png`,
  /// `<stem>.layer<k>.mip<j>.png`).
  final List<List<Uint8List>> layers;

  /// The exact texels of a format a PNG can't hold (`<stem>.bin`, the
  /// sidecar's `rawFile`), every layer and mip in region order.
  final Uint8List? raw;

  /// The texture as stored, every level and layer with its values
  /// (`<stem>.ktx2`); it replaces the sidecar and the raw texels.
  final Uint8List? ktx2;

  /// The files a slice writes for [stem], in order, with their bytes.
  List<(String, Uint8List)> files(String stem) => [
    ('$stem.png', png),
    for (var k = 0; k < mips.length; k++) ('$stem.mip${k + 1}.png', mips[k]),
    for (var l = 0; l < layers.length; l++)
      for (var k = 0; k < layers[l].length; k++)
        (
          k == 0 ? '$stem.layer${l + 1}.png' : '$stem.layer${l + 1}.mip$k.png',
          layers[l][k],
        ),
    if (ktx2 case final Uint8List k)
      ('$stem.ktx2', k)
    else if (raw case final Uint8List r)
      ('$stem.bin', r),
  ];
}

String _wrap(int w) => switch (w) {
  1 => 'repeat',
  _ => 'clamp',
};

/// [t]'s description in the keys of its KTX2 file's `telltale.` values,
/// with [mipFiles] shipped mip PNGs beside its base; no texel is decoded.
Map<String, Object?> textureSidecar(TextureInfo t, {int mipFiles = 0}) =>
    t.version == 9 ? _sidecarV9(t, mipFiles) : _sidecarV5(t, mipFiles);

/// The shipped mip levels below [t]'s base that a slice writes as PNGs.
int shippedMipFiles(TextureInfo t) {
  var n = 0;
  for (var k = 1; k < t.mipCount && t.hasMip(k); k++) {
    n++;
  }
  return n;
}

/// S2 texture [t] as KTX2 (texelsV9Ktx2), for a slice that writes no PNGs.
Uint8List textureKtx2V9(TextureInfo t) => _ktx2(t, _sidecarV9(t, 0));

/// S1 texture [t] as stored in KTX2 with the values of [sidecar], for a
/// slice that writes no PNGs.
Uint8List textureKtx2(TextureInfo t, Map<String, Object?> sidecar) =>
    _ktx2(t, sidecar);

/// T3Texture (S1 v5) → PNG (mip 0) and the KTX2 file as stored with the
/// texture's values, and with [mips] the shipped mip levels below the base
/// as PNGs: the exe uploads every stored level and samples them (a
/// point-sampled texture with D3DTEXF_POINT mips) [ORACLE ep101 apitrace];
/// they aren't a box filter of the level above.
ConvertedTexture convertTexture(TextureInfo t, {bool mips = false}) {
  if (t.version == 9) return _convertTextureV9(t, mips: mips);
  final levels = <Uint8List>[];
  if (mips) {
    for (var k = 1; k < t.mipCount && t.hasMip(k); k++) {
      final (w, h) = t.mipSize(k);
      levels.add(encodePng(w, h, decodeTextureLevel(t, t.mip(k), w, h)));
    }
  }
  final sidecar = _sidecarV5(t, levels.length);
  return ConvertedTexture(
    encodePng(
      t.width,
      t.height,
      decodeTextureLevel(t, t.topMip(), t.width, t.height),
    ),
    sidecar,
    levels,
    const [],
    null,
    _ktx2(t, sidecar),
  );
}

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
