import 'dart:typed_data';

import 'package:telltale/telltale.dart';

import 'texture_convert.dart';

/// A `.font` for the engine: its metrics and glyph table as JSON, and each
/// texture page as a KTX2 file.
class ConvertedFont {
  ConvertedFont(this.json, this.pages);

  /// `{name, unicode, height, base, fontScale, distanceField, pages,
  /// pageWidth, pageHeight,
  /// glyphs: [[codepoint, page, channel, left, right, top, bottom, xOffset,
  /// yOffset, width, height, xAdvance], …]}`. The rect is in UV, the rest in
  /// font pixels (`Font::GlyphInfo`).
  final Map<String, Object?> json;

  /// The pages as KTX2 files, `textures/<name>_page<i>.ktx2` in a slice,
  /// with their texels as stored, which the text draws sample as the exe
  /// uploads them.
  final List<Uint8List> pages;
}

/// The texture stem of page [page] of the font with the file stem [font].
String fontPageStem(String font, int page) => '${font}_page$page';

/// `Font` (S1): the glyph map and the embedded T3Texture pages, whose pixels
/// follow one another in the async section.
ConvertedFont convertFont(MetaFile f) {
  final root = f.root as MetaObject;
  if (root.type != 'Font') {
    throw TelltaleFormatError('not a Font (${root.type})');
  }
  final pages = (root['mTexturePages'] as List).cast<MetaObject>();
  final spans = TextureInfo.embeddedSpans(pages, f.async);
  final glyphs = <List<Object?>>[];
  for (final (k, v) in (root['mGlyphInfo'] as MetaMap).entries) {
    final g = v as MetaObject;
    final r = g['mGlyph'] as MetaObject;
    glyphs.add([
      k,
      g['mTexturePage'],
      g['mChannel'],
      r['left'],
      r['right'],
      r['top'],
      r['bottom'],
      g['mXOffset'],
      g['mYOffset'],
      g['mWidth'],
      g['mHeight'],
      g['mXAdvance'],
    ]);
  }
  return ConvertedFont(
    {
      'name': root['mName'],
      'unicode': root['mbUnicode'],
      'height': root['mHeight'],
      'base': root['mBase'],
      'fontScale': root['mFontScale'],
      'distanceField': root['mIsDistanceField'],
      'pages': pages.length,
      // The half-texel UV offset divides by the page size (see
      // formats/telltale/visual/text.md "Quads").
      'pageWidth': pages.isEmpty ? 0 : pages.first['mWidth'],
      'pageHeight': pages.isEmpty ? 0 : pages.first['mHeight'],
      'glyphs': glyphs,
    },
    [
      for (var i = 0; i < pages.length; i++)
        textureKtx2File(
          TextureInfo.fromObject(pages[i], spans[i]),
          mipFiles: 0,
        ),
    ],
  );
}
