// A Text2 agent's layout keys as its key setters store them, and the
// extents `TextGetExtents` returns (formats/telltale/visual/text.md "Text2
// layout"). Shared by the game (Lua's metrics) and the player (drawing).
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_math/ucrt.dart' as ucrt;
import 'package:vector_math/vector_math.dart';

import 'text_layout.dart';

/// A key's value: a chore or direct write, else the props', by name.
typedef Text2Value = Object? Function(String key);

class Text2Params {
  Text2Params._({
    required this.fontFile,
    required this.style,
    required this.hAlign,
    required this.vAlign,
    required this.width,
    required this.maxLines,
    required this.orientation,
    required this.background,
    required this.backgroundColor,
    required this.minWidth,
    required this.minHeight,
    required this.extrudeX,
    required this.extrudeY,
    required this.textScale,
    required this.nonProportional,
    required this.pixelsPerWorldUnit,
    this.shrinkToFit = false,
    this.shrinkMinimumScale = 0.1,
  });

  factory Text2Params.read(Text2Value v) {
    double number(String k, double d) => switch (v(k)) {
      final num n => n.toDouble(),
      _ => d,
    };
    int enumOf(String k, int d) => switch (v(k)) {
      {'mVal': final num n} => n.toInt(),
      final num n => n.toInt(),
      _ => d,
    };
    List<double>? floats(String k) => switch (v(k)) {
      final Vector4 x => [x.x, x.y, x.z, x.w],
      final Vector3 x => [x.x, x.y, x.z],
      final List<Object?> l when l.every((e) => e is num) => [
        for (final e in l) (e as num).toDouble(),
      ],
      {'x': final num x, 'y': final num y, 'z': final num z} => [
        x.toDouble(),
        y.toDouble(),
        z.toDouble(),
      ],
      _ => null,
    };
    Vector4 vec4(String k, Vector4 d) {
      final f = floats(k);
      return f == null || f.length < 4 ? d : Vector4(f[0], f[1], f[2], f[3]);
    }

    Vector3 vec3(String k, Vector3 d) {
      final f = floats(k);
      return f == null || f.length < 3 ? d : Vector3(f[0], f[1], f[2]);
    }

    // Text Shadow Height < 0.1 is stored as 0 (its setter).
    var shadowHeight = number('Text Shadow Height', 0);
    if (shadowHeight < 0.1) shadowHeight = 0;
    return Text2Params._(
      fontFile: switch (v('Text Font')) {
        {'file': final String f} when f.isNotEmpty => f,
        final String f when f.isNotEmpty => f,
        _ => null,
      },
      style: TextLayoutStyle(
        color: vec4('Text Color', Vector4(1, 1, 1, 1)),
        shadowColor: vec4('Text Shadow Color', Vector4(0, 0, 0, 1)),
        kerning: number('Text Kerning', 1),
        leading: number('Text Leading', 1),
        skew: number('Text Skew', 0),
        shadowHeight: shadowHeight,
        glyphScale: number('Text Glyph Scale', 1),
        imageColor: vec4('Text Image Color', Vector4(1, 1, 1, 1)),
        imageScale: number('Text Image Scale', 1),
      ),
      hAlign: enumOf('Text Alignment Horizontal', 1),
      vAlign: enumOf('Text Alignment Vertical', 2),
      // Width and Min Width/Height are stored × 100 (their setters).
      width: number('Text Width', 0) * 100,
      maxLines: number('Text Max Lines To Display', 0).toInt(),
      orientation: enumOf('Text Orientation', 0),
      background: v('Text Background') == true,
      backgroundColor: vec4('Text Background Color', Vector4(0, 0, 0, 1))
        ..w *= number('Text Background Alpha Multiply', 1),
      minWidth: number('Text Min Width', 0) * 100,
      minHeight: number('Text Min Height', 0) * 100,
      // Clamped ≥ 0 by their setters.
      extrudeX: math.max(number('Text Extrude X', 2), 0.0),
      extrudeY: math.max(number('Text Extrude Y', 2), 0.0),
      textScale: number('Text Scale', 1),
      nonProportional: vec3('Text Scale Non-Proportional', Vector3(1, 1, 1)),
      pixelsPerWorldUnit: number('Text Pixels Per World Unit', 100),
      shrinkToFit: v('Text Shrink To Fit') == true,
      shrinkMinimumScale: number('Text Shrink To Fit Minimum Scale', 0.1),
    );
  }

  /// "Text Font"'s file, null when unset.
  final String? fontFile;
  final TextLayoutStyle style;

  /// Horizontal 1 Left, 2 Centered, 3 Right; vertical 1 Top, 2 Middle,
  /// 3 Bottom.
  final int hAlign, vAlign;

  /// Layout pixels (× 100 applied).
  final double width, minWidth, minHeight, extrudeX, extrudeY;
  final int maxLines;

  /// 0 Screen, 1 WorldZ, 2 WorldXYZ.
  final int orientation;
  final bool background;

  /// Text Background Color, its alpha × Background Alpha Multiply.
  final Vector4 backgroundColor;
  final double textScale, pixelsPerWorldUnit;
  final Vector3 nonProportional;

  /// Text Shrink To Fit and its Minimum Scale (S2's layout, [layout]).
  final bool shrinkToFit;
  final double shrinkMinimumScale;

  /// Whether [o] holds the same values, bit for bit (its style's too): a
  /// text's params made again for keys that changed elsewhere lay out and
  /// draw as these.
  bool same(Text2Params o) {
    final a = style, b = o.style;
    return fontFile == o.fontFile &&
        hAlign == o.hAlign &&
        vAlign == o.vAlign &&
        maxLines == o.maxLines &&
        orientation == o.orientation &&
        background == o.background &&
        shrinkToFit == o.shrinkToFit &&
        _d(width, o.width) &&
        _d(minWidth, o.minWidth) &&
        _d(minHeight, o.minHeight) &&
        _d(extrudeX, o.extrudeX) &&
        _d(extrudeY, o.extrudeY) &&
        _d(textScale, o.textScale) &&
        _d(pixelsPerWorldUnit, o.pixelsPerWorldUnit) &&
        _d(shrinkMinimumScale, o.shrinkMinimumScale) &&
        _v(backgroundColor.storage, o.backgroundColor.storage) &&
        _v(nonProportional.storage, o.nonProportional.storage) &&
        _v(a.color.storage, b.color.storage) &&
        _v(a.shadowColor.storage, b.shadowColor.storage) &&
        _v(a.imageColor.storage, b.imageColor.storage) &&
        _d(a.kerning, b.kerning) &&
        _d(a.leading, b.leading) &&
        _d(a.skew, b.skew) &&
        _d(a.shadowHeight, b.shadowHeight) &&
        _d(a.glyphScale, b.glyphScale) &&
        _d(a.imageScale, b.imageScale) &&
        identical(a.font, b.font) &&
        a.fontName == b.fontName;
  }

  static bool _d(double a, double b) => a == b && a.isNegative == b.isNegative;

  static bool _v(Float32List a, Float32List b) {
    for (var i = 0; i < a.length; i++) {
      if (!_d(a[i], b[i])) return false;
    }
    return true;
  }

  /// [text] laid out in [font] with these keys ([minecraft2]: that exe's
  /// layout arithmetic; [shrink]: Shrink To Fit applies, by default with
  /// [minecraft2]).
  TextLayout layout(
    String text,
    TextFont font, {
    int page = 0,
    (double, double)? Function(String texture)? imageSize,
    TextFont? Function(String file)? fontOf,
    bool minecraft2 = false,
    bool? shrink,
  }) {
    TextLayout at(TextLayoutStyle st, int lines, int pg) => layoutText(
      text,
      font,
      st,
      width: width,
      hAlign: hAlign,
      vAlign: vAlign,
      maxLines: lines,
      page: pg,
      imageSize: imageSize,
      fontOf: fontOf,
      minecraft2: minecraft2,
    );
    if (!(shrink ?? minecraft2) || !shrinkToFit) {
      return at(style, maxLines, page);
    }
    // Shrink To Fit: while the text takes more than one page (Max Lines
    // To Display lines each; one page when that is 0) and the scale is
    // above its minimum, lay out again at 0.05 less, the scale
    // multiplying Glyph Scale and Image Scale; Text Width stays.
    // [formats/telltale/visual/text.md "Shrink To Fit (S2)"]
    var scale = 1.0;
    var st = style;
    while (at(st, maxLines, 0).pageCount > 1 && scale > shrinkMinimumScale) {
      scale = ucrt.r32(scale - ucrt.r32(0.05));
      st = style.copy()
        ..glyphScale = ucrt.r32(style.glyphScale * scale)
        ..imageScale = ucrt.r32(style.imageScale * scale);
    }
    return at(st, maxLines, page);
  }

  /// `TextGetExtents` (formats/telltale/engine-api/frame.md): the laid-out
  /// box R+0xc4..0xd0 — with a background, the box grown to Min Width/Height
  /// and extruded (the cull box), else the layout's extents [INF] — times
  /// Non-Proportional · Text Scale, and over Pixels Per World Unit for
  /// WorldXYZ (R+0xa0 bit 0x1000).
  ({double minX, double minY, double maxX, double maxY}) extents(TextLayout l) {
    var (minX, minY, maxX, maxY) = (l.boxMinX, l.boxMinY, l.boxMaxX, l.boxMaxY);
    if (background) {
      final v = textBackgroundBox(
        l,
        minWidth: minWidth,
        minHeight: minHeight,
        extrudeX: extrudeX,
        extrudeY: extrudeY,
        hAlign: hAlign,
        vAlign: vAlign,
      ).vertices;
      // v0 = (minX − e, maxY), v1 = (minX − e, minY), v2 = (minX, maxY + f),
      // v5 = (minX, minY − f), v10 = (maxX + e, maxY).
      minX = v[0];
      maxY = v[5];
      minY = v[11];
      maxX = v[20];
    }
    var sx = nonProportional.x * textScale;
    var sy = nonProportional.y * textScale;
    if (orientation == 2) {
      sx /= pixelsPerWorldUnit;
      sy /= pixelsPerWorldUnit;
    }
    return (minX: minX * sx, minY: minY * sy, maxX: maxX * sx, maxY: maxY * sy);
  }

  /// The anchor's offset from the agent's place in its own space: Text
  /// Offset, and for any vertical alignment the snap to the middle, top or
  /// bottom of the Selectable's Extents box (formats/telltale/visual/text.md
  /// "Placement"), as both exes place a text. A new vector each call.
  Vector3 anchorOffset(Text2Value keys) {
    final off = _vec3(keys('Text Offset'));
    if (vAlign >= 1 && vAlign <= 3) {
      final lo = _vec3(keys('Extents Min')), hi = _vec3(keys('Extents Max'));
      off.y += (lo.y + hi.y) / 2;
      if (vAlign == 1) off.y += (hi.y - lo.y) / 2;
      if (vAlign == 3) off.y -= (hi.y - lo.y) / 2;
    }
    return off;
  }

  /// A key's vector as the sources hold it (a Vector3, an x/y/z map or a
  /// list), copied: the snap adds to it.
  static Vector3 _vec3(Object? v) => switch (v) {
    final Vector3 x => x.clone(),
    {'x': final num x, 'y': final num y, 'z': final num z} => Vector3(
      x.toDouble(),
      y.toDouble(),
      z.toDouble(),
    ),
    [final num x, final num y, final num z, ...] => Vector3(
      x.toDouble(),
      y.toDouble(),
      z.toDouble(),
    ),
    _ => Vector3.zero(),
  };
}
