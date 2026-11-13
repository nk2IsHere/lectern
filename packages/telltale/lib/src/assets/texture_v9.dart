part of 'texture_info.dart';

/// S2 T3Texture (v9): S1's header without the import specular power, with
/// depth, array size, layout, swizzle and array frame names, and regions
/// that carry a slice pitch (see formats/telltale/visual/textures.md
/// "T3Texture, S2").
TextureInfo _textureV9(MetaObject o, Uint8List data) {
  final regions = <TextureRegion>[];
  var off = 0;
  for (final r in (o.extra['regions'] as List).cast<List>()) {
    final x = r.cast<int>();
    regions.add(TextureRegion(x[0], x[1], x[2], x[3], x[4], off, x[5]));
    off += x[3];
  }
  final name = o['mName'] as String;
  if (off != data.length) {
    throw TelltaleFormatError(
      'texture regions total $off bytes, async section ${data.length}',
      source: name,
    );
  }
  final layout = o['mTextureLayout'] as int;
  if (layout < 0 || layout >= TextureLayout.values.length) {
    throw TelltaleFormatError('texture layout $layout', source: name);
  }
  final swizzle = o['mSwizzle'] as MetaObject;
  return TextureInfo._(
    name,
    o['mWidth'] as int,
    o['mHeight'] as int,
    o['mNumMipLevels'] as int,
    o['mSurfaceFormat'] as int,
    o['mType'] as int,
    o['mSurfaceGamma'] as int,
    o['mAlphaMode'] as int,
    (o['mSamplerState'] as MetaObject)['mData'] as int,
    o['mHDRLightmapScale'] as double,
    o['mImportScale'] as double,
    0,
    o['mSpecularGlossExponent'] as double,
    o['mToonGradientCutoff'] as double,
    (o['mUVOffset'] as List).cast<double>(),
    (o['mUVScale'] as List).cast<double>(),
    regions,
    data,
    name,
    version: 9,
    layout: TextureLayout.values[layout],
    depth: o['mDepth'] as int,
    arraySize: o['mArraySize'] as int,
    swizzle: [for (var i = 0; i < 4; i++) swizzle['mSwizzle[$i]'] as int],
    colorMode: o['mColorMode'] as int,
    arrayFrameNames: [
      for (final s in (o['mArrayFrameNames'] as List).cast<MetaSymbol>()) s.crc,
    ],
  );
}
