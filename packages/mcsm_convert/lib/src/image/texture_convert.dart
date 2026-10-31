import 'dart:typed_data';

import 'package:telltale/telltale.dart';

import 'bc.dart';
import 'png.dart';

class ConvertedTexture {
  ConvertedTexture(this.png, this.sidecar, [this.mips = const []]);
  final Uint8List png;
  final Map<String, Object?> sidecar;

  /// The shipped mip levels 1… as PNGs (the sidecar's `mipFiles` counts
  /// them; `<stem>.mip<k>.png` in a slice).
  final List<Uint8List> mips;
}

String _wrap(int w) => switch (w) {
  1 => 'repeat',
  _ => 'clamp',
};

/// T3Texture (S1 v5) → PNG (mip 0) + sidecar describing what PNG can't hold,
/// and with [mips] the shipped mip levels below it as PNGs: the exe uploads
/// every stored level and samples them (a point-sampled texture with
/// D3DTEXF_POINT mips) [ORACLE 2026-10-31, Wine apitrace]; they aren't a box
/// filter of the level above.
ConvertedTexture convertTexture(TextureInfo t, {bool mips = false}) {
  final levels = <Uint8List>[];
  if (mips) {
    for (var k = 1; k < t.mipCount && t.hasMip(k); k++) {
      final (w, h) = t.mipSize(k);
      levels.add(encodePng(w, h, _decode(t, t.mip(k), w, h)));
    }
  }
  return ConvertedTexture(
    encodePng(t.width, t.height, _decode(t, t.topMip(), t.width, t.height)),
    {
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
      if (levels.isNotEmpty) 'mipFiles': levels.length,
    },
    levels,
  );
}

/// One level's [top] bytes at [width]×[height] → RGBA8.
Uint8List _decode(TextureInfo t, Uint8List top, int width, int height) {
  return switch (t.format) {
    0x40 => decodeBc1(top, width, height),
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
