import 'dart:math' as math;
import 'dart:typed_data';

import '../errors.dart';
import '../meta/meta_file.dart';
import '../meta/value.dart';

class TextureRegion {
  TextureRegion(
    this.face,
    this.mip,
    this.mipCount,
    this.dataSize,
    this.pitch,
    this.offset,
  );
  final int face, mip, mipCount, dataSize, pitch, offset;
}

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
    this._source,
  );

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
  /// transforms, research/2026-10-10/sp3e/REPORT-look-re.md §2.3).
  final double importScale,
      importSpecularPower,
      specularGlossExponent,
      toonGradientCutoff;
  final List<double> uvOffset, uvScale;
  final List<TextureRegion> regions;
  final Uint8List _data;
  final String _source;

  bool get pointSampled => sampler & 0x100 == 0;
  int get wrapU => sampler & 0xf;
  int get wrapV => (sampler >> 4) & 0xf;

  /// Bytes of mip 0 for this format at [width]×[height].
  int get topMipSize => _levelSize(width, height);

  int _levelSize(int width, int height) => switch (format) {
    0x00 || 0x0a => width * height * 4,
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

  /// Face 0, mip [level] (the shipped chain: D3D9 gets every level as
  /// stored, e.g. the 8×8 fx_mcFlameTorch's four) — size-checked against the
  /// format at [mipSize].
  Uint8List mip(int level) {
    final (width, height) = mipSize(level);
    final topMipSize = _levelSize(width, height);
    final r =
        regions.where((r) => r.face == 0 && r.mip == level).firstOrNull ??
        (throw TelltaleFormatError(
          'texture has no mip $level region',
          source: _source,
        ));
    final bpp = switch (format) {
      0x00 || 0x0a => 4,
      0x04 => 2,
      0x10 || 0x11 => 1,
      _ => 0,
    };
    if (bpp > 0) {
      // Uncompressed rows are `pitch` bytes (may be padded); return them tightly packed.
      final row = width * bpp;
      if (r.pitch < row || r.dataSize != r.pitch * height) {
        throw TelltaleFormatError(
          'mip $level is ${r.dataSize} bytes with pitch ${r.pitch}, expected $height rows of >= $row bytes',
          source: _source,
        );
      }
      if (r.pitch == row) {
        return Uint8List.sublistView(_data, r.offset, r.offset + r.dataSize);
      }
      final out = Uint8List(row * height);
      for (var y = 0; y < height; y++) {
        out.setRange(y * row, (y + 1) * row, _data, r.offset + y * r.pitch);
      }
      return out;
    }
    if (r.dataSize != topMipSize) {
      throw TelltaleFormatError(
        'mip $level is ${r.dataSize} bytes, expected $topMipSize',
        source: _source,
      );
    }
    return Uint8List.sublistView(_data, r.offset, r.offset + r.dataSize);
  }
}
