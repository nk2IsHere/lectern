part of 'texture_convert.dart';

const _layoutNames = {
  TextureLayout.flat: '2d',
  TextureLayout.cube: 'cube',
  TextureLayout.volume: '3d',
  TextureLayout.array: '2dArray',
};

/// Every S2 surface format by the name the sidecar's `rawFormat` gives it:
/// `<stem>.bin` keeps every texture's texels as stored, which S2's own
/// shaders sample as the exe binds them (block-compressed formats as blocks,
/// formats/s2/shaders.md "Surface formats to DXGI"); the PNGs stay the
/// editable view.
const _rawFormats = {
  0x00: 'argb8',
  0x04: 'argb4',
  0x09: 'rg8',
  0x0a: 'rgba8',
  0x0b: 'unknown32',
  0x10: 'a8',
  0x11: 'l8',
  0x22: 'rgba16f',
  0x40: 'dxt1',
  0x42: 'dxt5',
};

/// T3Texture (S2 v9) → PNG per layer and mip, the S1 sidecar keys (without
/// import specular power and normal-map format, which v9 dropped) plus the
/// layout, layers, swizzle, colour mode, raw sampler state and array frame
/// names (see formats/telltale/visual/textures.md "T3Texture, S2"). Pixels
/// stay as stored; the swizzle is carried, not applied.
ConvertedTexture _convertTextureS2(TextureInfo t, {required bool mips}) {
  List<Uint8List> levels(int layer) => [
    for (var k = 0; k < (mips ? t.mipCount : 1) && t.hasMip(k); k++)
      () {
        final (w, h) = t.mipSize(k);
        return encodePng(
          w,
          h,
          decodeTextureLevel(t, t.mip(k, layer: layer), w, h),
        );
      }(),
  ];
  final base = levels(0);
  final layers = [for (var l = 1; l < t.layers; l++) levels(l)];
  final rawFormat = _rawFormats[t.format];
  Uint8List? raw;
  if (rawFormat != null) {
    final b = BytesBuilder(copy: false);
    for (var l = 0; l < t.layers; l++) {
      for (var k = 0; k < t.mipCount && t.hasMip(k); k++) {
        b.add(t.mip(k, layer: l));
      }
    }
    raw = b.toBytes();
  }
  return ConvertedTexture(
    base.first,
    _sidecarS2(t, base.length - 1),
    base.skip(1).toList(),
    layers,
    raw,
  );
}

/// The sidecar of an S2 texture whose PNGs carry [mipFiles] mips below the
/// base (`<stem>.mip<k>.png`); its texels are not read.
Map<String, Object?> _sidecarS2(TextureInfo t, int mipFiles) {
  final rawFormat = _rawFormats[t.format];
  return {
    'name': t.name,
    'version': t.version,
    'width': t.width,
    'height': t.height,
    'sourceFormat': t.format,
    'type': t.type,
    'colorSpace': t.gamma == 1 ? 'srgb' : 'linear',
    'filter': t.pointSampled ? 'nearest' : 'linear',
    'wrapU': _wrap(t.wrapU),
    'wrapV': _wrap(t.wrapV),
    'samplerState': t.sampler,
    'alphaMode': t.alphaMode,
    'colorMode': t.colorMode,
    'hdrLightmapScale': t.hdrLightmapScale,
    'importScale': t.importScale,
    'specularGlossExponent': t.specularGlossExponent,
    'toonGradientCutoff': t.toonGradientCutoff,
    'uvOffset': t.uvOffset,
    'uvScale': t.uvScale,
    'mipCount': t.mipCount,
    if (mipFiles > 0) 'mipFiles': mipFiles,
    'layout': _layoutNames[t.layout],
    'depth': t.depth,
    'arraySize': t.arraySize,
    'layers': t.layers,
    'swizzle': t.swizzle,
    if (t.arrayFrameNames.isNotEmpty)
      'arrayFrameNames': [for (final s in t.arrayFrameNames) hex64(s)],
    if (rawFormat != null) ...{
      'rawFile': true,
      'rawFormat': rawFormat,
      'rawLayout': 'layer-major, mips from 0, rows tightly packed',
    },
  };
}

/// S2-only uncompressed formats → RGBA8. RG8 (SMAA's area lookup) puts its
/// channels in red and green; RGBA16F (the tetrahedral lookup) is clamped to
/// [0, 1] for the preview (the exact halves go to `.bin`); format 0x0B, which
/// the exe's surface-format enum doesn't name (one 4×4 placeholder,
/// `color_FFF`), shows its bytes as stored.
Uint8List _decodeS2(int format, Uint8List top) {
  switch (format) {
    case 0x09:
      final o = Uint8List(top.length * 2);
      for (var i = 0; i < top.length ~/ 2; i++) {
        o[i * 4] = top[i * 2];
        o[i * 4 + 1] = top[i * 2 + 1];
        o[i * 4 + 3] = 255;
      }
      return o;
    case 0x22:
      final bd = ByteData.sublistView(top);
      final o = Uint8List(top.length ~/ 2);
      for (var i = 0; i < o.length; i++) {
        final v = halfToDouble(bd.getUint16(i * 2, Endian.little));
        o[i] = (v.isNaN ? 0.0 : v.clamp(0.0, 1.0) * 255).round();
      }
      return o;
    default:
      return Uint8List.fromList(top);
  }
}
