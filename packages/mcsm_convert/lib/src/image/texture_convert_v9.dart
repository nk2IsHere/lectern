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
ConvertedTexture _convertTextureV9(TextureInfo t, {required bool mips}) {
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
  return ConvertedTexture(
    base.first,
    _sidecarV9(t, base.length - 1),
    base.skip(1).toList(),
    layers,
    null,
    _ktx2(t, _sidecarV9(t, base.length - 1)),
  );
}

/// Sidecar keys KTX2's own header carries (size, levels, layers, layout).
const _structural = {
  'width',
  'height',
  'mipCount',
  'layout',
  'depth',
  'arraySize',
  'layers',
  'rawFile',
  'rawFormat',
  'rawLayout',
};

/// [t] as stored in KTX2, the values of its [sidecar] that the header does
/// not carry as key-value data under `telltale.` keys. S1 and S2 number the
/// surface formats alike; formats/s2/shaders.md "Surface formats to DXGI"
/// gives the formats.
Uint8List _ktx2(TextureInfo t, Map<String, Object?> sidecar) {
  final srgb = t.gamma == 1;
  // A4R4G4B4 has no GPU format here: its texels go as RGBA8, each nibble
  // times 17, which samples as the nibble's own value n / 15.
  final expand = _rawFormats[t.format] == 'argb4';
  final format = switch (_rawFormats[t.format]) {
    'rgba8' || 'argb4' => srgb ? Ktx2Format.rgba8Srgb : Ktx2Format.rgba8,
    'argb8' => srgb ? Ktx2Format.bgra8Srgb : Ktx2Format.bgra8,
    'dxt1' => srgb ? Ktx2Format.bc1Srgb : Ktx2Format.bc1,
    'dxt5' => srgb ? Ktx2Format.bc3Srgb : Ktx2Format.bc3,
    'l8' => Ktx2Format.r8,
    'rg8' => Ktx2Format.rg8,
    'a8' => Ktx2Format.a8,
    'rgba16f' => Ktx2Format.rgba16f,
    'unknown32' => Ktx2Format.r32ui,
    final other => throw TelltaleFormatError(
      'texture format ${other ?? t.format} has no KTX2 form yet',
      source: t.name,
    ),
  };
  // KTX2 halves a volume's depth at each level; one level is exact, and a
  // stored volume with more hasn't been seen.
  final volume = t.layout == TextureLayout.volume;
  if (volume && t.mipCount > 1) {
    throw TelltaleFormatError(
      'volume texture with mips has no KTX2 form yet',
      source: t.name,
    );
  }
  final levels = [
    for (var k = 0; k < t.mipCount && t.hasMip(k); k++)
      () {
        final b = BytesBuilder(copy: false);
        final (w, h) = t.mipSize(k);
        for (var l = 0; l < t.layers; l++) {
          final m = t.mip(k, layer: l);
          b.add(expand ? decodeTextureLevel(t, m, w, h) : m);
        }
        return b.toBytes();
      }(),
  ];
  return encodeKtx2(
    format: format,
    width: t.width,
    height: t.height,
    depth: volume ? t.layers : 0,
    layers: t.layout == TextureLayout.array ? t.layers : 0,
    faces: t.layout == TextureLayout.cube ? t.layers : 1,
    levels: levels,
    values: {
      for (final MapEntry(:key, :value) in sidecar.entries)
        if (!_structural.contains(key)) 'telltale.$key': jsonEncode(value),
    },
    writer: 'mcsm_convert',
  );
}

/// The sidecar of an S2 texture whose PNGs carry [mipFiles] mips below the
/// base (`<stem>.mip<k>.png`); its texels are not read.
Map<String, Object?> _sidecarV9(TextureInfo t, int mipFiles) {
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
Uint8List _decodeV9(int format, Uint8List top) {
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
