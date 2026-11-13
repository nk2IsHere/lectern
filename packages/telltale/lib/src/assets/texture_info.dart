import 'dart:math' as math;
import 'dart:typed_data';

import '../errors.dart';
import '../meta/meta_file.dart';
import '../meta/value.dart';

part 'texture_v9.dart';

class TextureRegion {
  TextureRegion(
    this.face,
    this.mip,
    this.mipCount,
    this.dataSize,
    this.pitch,
    this.offset, [
    int? slicePitch,
  ]) : slicePitch = slicePitch ?? dataSize;
  final int face, mip, mipCount, dataSize, pitch, offset;

  /// Bytes between a volume's depth slices (S2; S1 regions are one slice).
  final int slicePitch;
}

/// T3Texture layouts (eTextureLayout). [LOCAL Minecraft2.exe enum names]
enum TextureLayout { flat, cube, volume, array }

/// S1 T3Texture (v5) — header fields plus region table into the async section.
class TextureInfo {
  TextureInfo._(
    this.name,
    this.width,
    this.height,
    this.mipCount,
    this.format,
    this.type,
    this.gamma,
    this.alphaMode,
    this.sampler,
    this.hdrLightmapScale,
    this.importScale,
    this.importSpecularPower,
    this.specularGlossExponent,
    this.toonGradientCutoff,
    this.uvOffset,
    this.uvScale,
    this.regions,
    this._data,
    this._source, {
    this.version = 5,
    this.layout = TextureLayout.flat,
    this.depth = 1,
    this.arraySize = 1,
    this.swizzle = const [0, 1, 2, 3],
    this.colorMode = 0,
    this.arrayFrameNames = const [],
  });

  factory TextureInfo.fromMeta(MetaFile f) =>
      TextureInfo.fromObject(f.root as MetaObject, f.async);

  /// A T3Texture object and its pixel bytes: a `.d3dtx`'s async section, or
  /// an embedded texture's own span of its file's (a font's pages follow
  /// one another, [embeddedSpans]).
  factory TextureInfo.fromObject(MetaObject o, Uint8List data) {
    final f = (async: data);
    if (o.type != 'T3Texture') {
      throw TelltaleFormatError('not a T3Texture (${o.type})');
    }
    if (o['mVersion'] == 9) return _textureV9(o, data);
    final regions = <TextureRegion>[];
    var off = 0;
    for (final r in (o.extra['regions'] as List).cast<List>()) {
      final x = r.cast<int>();
      regions.add(TextureRegion(x[0], x[1], x[2], x[3], x[4], off));
      off += x[3];
    }
    if (off != f.async.length) {
      throw TelltaleFormatError(
        'texture regions total $off bytes, async section ${f.async.length}',
      );
    }
    return TextureInfo._(
      o['mName'] as String,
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
      o['mImportSpecularPower'] as double,
      o['mSpecularGlossExponent'] as double,
      o['mToonGradientCutoff'] as double,
      (o['mUVOffset'] as List).cast<double>(),
      (o['mUVScale'] as List).cast<double>(),
      regions,
      f.async,
      o['mName'] as String,
    );
  }

  /// Embedded textures' pixel spans in their file's async section, in
  /// order (each is its regions' total).
  static List<Uint8List> embeddedSpans(
    List<MetaObject> textures,
    Uint8List async,
  ) {
    var off = 0;
    final out = <Uint8List>[];
    for (final t in textures) {
      var n = 0;
      for (final r in (t.extra['regions'] as List).cast<List>()) {
        n += r[3] as int;
      }
      if (off + n > async.length) {
        throw TelltaleFormatError(
          'embedded textures need ${off + n} bytes, async section '
          '${async.length}',
        );
      }
      out.add(Uint8List.sublistView(async, off, off + n));
      off += n;
    }
    return out;
  }

  final String name;
  final int width, height, mipCount, format, type, gamma, alphaMode, sampler;
  final double hdrLightmapScale;

  /// Further header members (the look reads them: emissive intensity and UV
  /// transforms; see formats/telltale/visual/materials.md).
  final double importScale,
      importSpecularPower,
      specularGlossExponent,
      toonGradientCutoff;
  final List<double> uvOffset, uvScale;
  final List<TextureRegion> regions;
  final Uint8List _data;
  final String _source;

  /// mVersion: 5 in S1, 9 in S2.
  final int version;

  /// S2's members; S1 textures are flat, one layer, identity swizzle.
  final TextureLayout layout;
  final int depth, arraySize, colorMode;

  /// mSwizzle (RenderSwizzleParams): the channel each output reads.
  final List<int> swizzle;

  /// mArrayFrameNames: one symbol per array slice when named.
  final List<int> arrayFrameNames;

  /// Faces, array slices or depth slices: the planes of mip 0.
  int get layers => switch (layout) {
    TextureLayout.flat => 1,
    TextureLayout.cube => 6 * arraySize,
    TextureLayout.volume => depth,
    TextureLayout.array => arraySize,
  };

  bool get pointSampled => sampler & 0x100 == 0;
  int get wrapU => sampler & 0xf;
  int get wrapV => (sampler >> 4) & 0xf;

  /// Bytes of mip 0 for this format at [width]×[height].
  int get topMipSize => _levelSize(width, height);

  int _levelSize(int width, int height) => switch (format) {
    0x00 || 0x0a || 0x0b => width * height * 4,
    0x09 => width * height * 2, // RG8 (S2's SMAA area lookup)
    0x22 => width * height * 8, // RGBA16F (S2's tetrahedral lookup)
    0x04 => width * height * 2, // A4R4G4B4 (font pages)
    0x10 || 0x11 => width * height, // A8, L8
    0x40 => ((width + 3) ~/ 4) * ((height + 3) ~/ 4) * 8,
    0x42 => ((width + 3) ~/ 4) * ((height + 3) ~/ 4) * 16,
    _ => throw TelltaleFormatError(
      'unsupported texture format 0x${format.toRadixString(16)}',
      source: _source,
    ),
  };

  /// Mip [level]'s width and height (each halved per level, at least 1).
  (int, int) mipSize(int level) =>
      (math.max(1, width >> level), math.max(1, height >> level));

  /// Face 0, mip 0 — size-checked against the format.
  Uint8List topMip() => mip(0);

  /// Whether face 0 has a region for mip [level].
  bool hasMip(int level) => regions.any((r) => r.face == 0 && r.mip == level);

  /// The bytes per texel of an uncompressed format, else 0.
  int get bytesPerTexel => switch (format) {
    0x00 || 0x0a || 0x0b => 4,
    0x04 || 0x09 => 2,
    0x10 || 0x11 => 1,
    0x22 => 8,
    _ => 0,
  };

  /// Face 0, mip [level] (the shipped chain: D3D9 gets every level as
  /// stored, e.g. the 8×8 fx_mcFlameTorch's four) — size-checked against the
  /// format at [mipSize].
  ///
  /// [layer] picks a cube face, array slice or volume depth slice (S2).
  Uint8List mip(int level, {int layer = 0}) {
    final (width, height) = mipSize(level);
    final topMipSize = _levelSize(width, height);
    // A volume keeps each mip's depth slices in one region, slicePitch apart.
    final volume = layout == TextureLayout.volume;
    final face = volume ? 0 : layer;
    final r =
        regions.where((r) => r.face == face && r.mip == level).firstOrNull ??
        (throw TelltaleFormatError(
          'texture has no face $face mip $level region',
          source: _source,
        ));
    final slices = volume ? depth : 1;
    final sliceSize = volume ? r.slicePitch : r.dataSize;
    if (volume && (layer >= depth || r.dataSize != r.slicePitch * depth)) {
      throw TelltaleFormatError(
        'volume mip $level is ${r.dataSize} bytes, $depth slices of ${r.slicePitch}',
        source: _source,
      );
    }
    final start = r.offset + (volume ? layer * r.slicePitch : 0);
    final bpp = bytesPerTexel;
    if (bpp > 0) {
      // Uncompressed rows are `pitch` bytes (may be padded); return them tightly packed.
      final row = width * bpp;
      if (r.pitch < row ||
          sliceSize * slices != r.dataSize ||
          sliceSize != r.pitch * height) {
        throw TelltaleFormatError(
          'mip $level is ${r.dataSize} bytes with pitch ${r.pitch}, expected $height rows of >= $row bytes',
          source: _source,
        );
      }
      if (r.pitch == row) {
        return Uint8List.sublistView(_data, start, start + sliceSize);
      }
      final out = Uint8List(row * height);
      for (var y = 0; y < height; y++) {
        out.setRange(y * row, (y + 1) * row, _data, start + y * r.pitch);
      }
      return out;
    }
    if (sliceSize != topMipSize) {
      throw TelltaleFormatError(
        'mip $level is $sliceSize bytes, expected $topMipSize',
        source: _source,
      );
    }
    return Uint8List.sublistView(_data, start, start + sliceSize);
  }
}
