import 'dart:typed_data';

import 'package:telltale/telltale.dart';

import 'bc.dart';
import 'png.dart';

class ConvertedTexture {
  ConvertedTexture(this.png, this.sidecar);
  final Uint8List png;
  final Map<String, Object?> sidecar;
}

String _wrap(int w) => switch (w) {
  1 => 'repeat',
  _ => 'clamp',
};

/// T3Texture (S1 v5) → PNG (mip 0) + sidecar describing what PNG can't hold.
ConvertedTexture convertTexture(TextureInfo t) {
  final top = t.topMip();
  final rgba = switch (t.format) {
    0x40 => decodeBc1(top, t.width, t.height),
    0x42 => decodeBc3(top, t.width, t.height),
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
  return ConvertedTexture(encodePng(t.width, t.height, rgba), {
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
  });
}
