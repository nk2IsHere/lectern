// Text in one of the game's bitmap fonts, laid out by the game's own Text2
// layout (mcsm_look's layoutText, with the game's markup) and drawn from
// the font's page textures.
import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show PipelineOwner;
import 'package:flutter/widgets.dart';
import 'package:mcsm_look/mcsm_look.dart'
    show
        FontGlyph,
        TextFont,
        TextLayout,
        TextLayoutStyle,
        TextQuad,
        layoutText,
        textBackgroundBox;
import 'package:vector_math/vector_math.dart' show Vector4;

import 'ui_assets.dart';
import 'ui_theme.dart';

/// A text style of the game's UI with a font of the season, its colours and
/// the drop shadow. All sizes are in reference pixels at 1080 lines.
@immutable
class UiTextStyle {
  const UiTextStyle({
    required this.font,
    this.color = const Color(0xFFFFFFFF),
    this.shadowColor = const Color(0xCC000000),
    this.shadowHeight = 0,
    this.glyphScale = 1,
    this.leading = 1,
    this.background = const Color(0x00000000),
    this.backgroundMin = Size.zero,
    this.backgroundExtrude = const Offset(2, 2),
  });

  /// The font's file stem, such as `GameplayDisplaySmall`.
  final String font;
  final Color color, shadowColor;
  final double shadowHeight, glyphScale;

  /// The line pitch as a share of the font's height (Text Leading).
  final double leading;

  /// The colour of the box behind the text, as the game's Text Background
  /// draws it, transparent for none. [backgroundMin] is its least size and
  /// [backgroundExtrude] how far its chamfered edges reach out, in
  /// reference pixels.
  final Color background;
  final Size backgroundMin;
  final Offset backgroundExtrude;

  UiTextStyle copyWith({Color? color, double? glyphScale}) => UiTextStyle(
    font: font,
    color: color ?? this.color,
    shadowColor: shadowColor,
    shadowHeight: shadowHeight,
    glyphScale: glyphScale ?? this.glyphScale,
    leading: leading,
    background: background,
    backgroundMin: backgroundMin,
    backgroundExtrude: backgroundExtrude,
  );

  @override
  bool operator ==(Object other) =>
      other is UiTextStyle &&
      other.font == font &&
      other.color == color &&
      other.shadowColor == shadowColor &&
      other.shadowHeight == shadowHeight &&
      other.glyphScale == glyphScale &&
      other.leading == leading &&
      other.background == background &&
      other.backgroundMin == backgroundMin &&
      other.backgroundExtrude == backgroundExtrude;

  @override
  int get hashCode => Object.hash(
    font,
    color,
    shadowColor,
    shadowHeight,
    glyphScale,
    leading,
    background,
    backgroundMin,
    backgroundExtrude,
  );
}

/// The horizontal alignment of a [UiText], as the game's Text Alignment
/// Horizontal.
enum UiAlign { left, center, right }

/// A text in a bitmap font of the season. [width] in reference pixels wraps
/// the text and sets the box the alignment works in. Without it the text
/// takes its own width. Markup such as `^color:#2a93bc^` applies as in the
/// game. Without the font the text draws in Flutter's default font.
class UiText extends StatelessWidget {
  const UiText(
    this.text, {
    super.key,
    required this.style,
    this.align = UiAlign.center,
    this.width,
    this.maxLines = 0,
    this.ellipsis = false,
  });

  final String text;
  final UiTextStyle style;
  final UiAlign align;
  final double? width;
  final int maxLines;

  /// Cuts a plain text without markup that does not fit [width] on
  /// [maxLines] lines, or one, at its end and ends it in "…".
  final bool ellipsis;

  @override
  Widget build(BuildContext context) {
    final kit = UiTheme.of(context);
    final px = UiScale.of(context);
    final font = kit.assets.font(style.font);
    if (font == null) {
      final flutterStyle = _fallbackStyle(kit.assets, style, px);
      final plain = stripMarkup(text);
      final w = width;
      return SizedBox(
        width: w == null ? null : w * px,
        child: Text(
          ellipsis && w != null
              ? _fitFallback(plain, flutterStyle, w * px, maxLines)
              : plain,
          textAlign: switch (align) {
            UiAlign.left => TextAlign.left,
            UiAlign.center => TextAlign.center,
            UiAlign.right => TextAlign.right,
          },
          maxLines: maxLines > 0 ? maxLines : null,
          style: flutterStyle,
        ),
      );
    }
    final w = width;
    return _GlyphText(
      text: ellipsis && w != null
          ? fitText(text, font, style, w, lines: maxLines)
          : text,
      font: font,
      assets: kit.assets,
      style: style,
      align: align,
      width: width,
      maxLines: maxLines,
      px: px,
      dpr: MediaQuery.maybeDevicePixelRatioOf(context) ?? 1,
    );
  }
}

/// The style of a text whose font is not loaded. A family of the app's
/// fonts takes the size of the font it stands in for.
TextStyle _fallbackStyle(UiAssets assets, UiTextStyle s, double px) {
  final family = assets.textFamily;
  // The menus have no DefaultTextStyle above them: an inherited style draws
  // Flutter's warning underline under every text.
  if (family == null) {
    return TextStyle(inherit: false, color: s.color, fontSize: 24 * px);
  }
  // A font's line height holds its ascent and descent, about 1.25 times
  // its size.
  final size = (UiAssets.fontHeights[s.font] ?? 30) / 1.25 * s.glyphScale;
  return TextStyle(
    inherit: false,
    color: s.color,
    fontFamily: family,
    fontSize: size * px,
    height: 1.25,
    // A coding font joins letter pairs, such as `fi` or `->`, into one
    // glyph that reads as another letter.
    fontFeatures: const [
      ui.FontFeature.disable('liga'),
      ui.FontFeature.disable('calt'),
    ],
    shadows: s.shadowHeight > 0
        ? [Shadow(color: s.shadowColor, offset: Offset(0, s.shadowHeight * px))]
        : null,
  );
}

TextLayoutStyle _layoutStyle(UiTextStyle s) => TextLayoutStyle(
  color: Vector4(s.color.r, s.color.g, s.color.b, s.color.a),
  shadowColor: Vector4(
    s.shadowColor.r,
    s.shadowColor.g,
    s.shadowColor.b,
    s.shadowColor.a,
  ),
  shadowHeight: s.shadowHeight,
  glyphScale: s.glyphScale,
  leading: s.leading,
);

// alloc-cold: a text cut once when its widget builds.
/// Returns [text] when it fits [width] on one line in [style] of [font], or
/// on [lines] lines, else its longest start that fits with "…" at its end. A
/// text of more lines ends at a whole word.
String fitText(
  String text,
  UiFont font,
  UiTextStyle style,
  double width, {
  int lines = 1,
}) {
  final st = _layoutStyle(style);
  bool fits(String t) {
    if (lines > 1) {
      return layoutText(
            t,
            font.font,
            st,
            width: width,
            maxLines: lines,
            minecraft2: true,
          ).pageCount <=
          1;
    }
    final l = layoutText(t, font.font, st, minecraft2: true);
    return l.boxMaxX - l.boxMinX <= width;
  }

  if (fits(text)) return text;
  var (lo, hi) = (0, text.length);
  while (lo < hi) {
    final mid = (lo + hi + 1) >> 1;
    if (fits('${text.substring(0, mid).trimRight()}…')) {
      lo = mid;
    } else {
      hi = mid - 1;
    }
  }
  if (lines > 1 && lo < text.length && text[lo] != ' ') {
    final word = text.lastIndexOf(' ', lo);
    if (word > 0) lo = word;
  }
  return '${text.substring(0, lo).trimRight()}…';
}

/// [text] in the app's [style], cut at its end and ended in three full
/// stops where it is wider than [width] logical pixels, or takes more than
/// [lines] lines of that width. The cut is measured
/// with the stops' own advances: Flutter's ellipsis of a pixel font draws
/// its last dot past the box's edge, where the box cuts it.
// alloc-cold: a value's text laid out once per build.
String _fitFallback(String text, TextStyle style, double width, int lines) {
  bool fits(String t) {
    final p = TextPainter(
      text: TextSpan(text: t, style: style),
      textDirection: TextDirection.ltr,
      maxLines: lines > 1 ? lines : 1,
    )..layout(maxWidth: lines > 1 ? width : double.infinity);
    final fit = lines > 1 ? !p.didExceedMaxLines : p.width <= width;
    p.dispose();
    return fit;
  }

  if (fits(text)) return text;
  var (lo, hi) = (0, text.length);
  while (lo < hi) {
    final mid = (lo + hi + 1) >> 1;
    if (fits('${text.substring(0, mid).trimRight()}...')) {
      lo = mid;
    } else {
      hi = mid - 1;
    }
  }
  return '${text.substring(0, lo).trimRight()}...';
}

/// [text] without the game's `^…^` tags and `<…>` images. A character after
/// a backslash stays, as the game's layout keeps it.
String stripMarkup(String text) =>
    text.replaceAllMapped(_markup, (m) => m[1] ?? '');
final _markup = RegExp(r'\\(.)|\^[^^]*\^|<[^>]*>', dotAll: true);

/// [text] with the characters of the game's markup marked as plain, for a
/// text that the player or a mod wrote.
String plainMarkup(String text) =>
    text.replaceAllMapped(RegExp(r'[\\^<]'), (m) => '\\${m[0]}');

class _GlyphText extends LeafRenderObjectWidget {
  const _GlyphText({
    required this.text,
    required this.font,
    required this.assets,
    required this.style,
    required this.align,
    required this.width,
    required this.maxLines,
    required this.px,
    required this.dpr,
  });

  final String text;
  final UiFont font;
  final UiAssets assets;
  final UiTextStyle style;
  final UiAlign align;
  final double? width;
  final int maxLines;
  final double px, dpr;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderGlyphText(
    text,
    font,
    assets,
    style,
    align,
    width,
    maxLines,
    px,
    dpr,
  );

  @override
  void updateRenderObject(BuildContext context, _RenderGlyphText r) =>
      r.set(text, font, assets, style, align, width, maxLines, px, dpr);
}

/// A glyph quad drawn from a larger face, in layout pixels.
typedef _Drawn = ({
  ui.Image image,
  double left,
  double top,
  double width,
  FontGlyph glyph,
});

/// The faces of each smooth font family, smallest first.
const _sizes = ['Small', 'Medium', 'Large'];

/// A glyph's key by its page and the texel of its UV rect's corner.
int _uvKey(int page, double u, double v, TextFont f) =>
    (page << 40) |
    ((u * f.pageWidth).round() << 20) |
    (v * f.pageHeight).round();

/// The glyphs of a font by [_uvKey].
final _uvIndex = Expando<Map<int, int>>('glyphs by UV');

Map<int, int> _glyphsByUv(TextFont f) => _uvIndex[f] ??= {
  for (final MapEntry(key: cp, value: g) in f.glyphs.entries)
    _uvKey(g.page, g.left, g.top, f): cp,
};

/// The quads of one font page as atlas data.
class _Batch {
  _Batch(this.image, int n)
    : transforms = Float32List(n * 4),
      rects = Float32List(n * 4),
      colors = Int32List(n);
  final ui.Image image;
  final Float32List transforms, rects;
  final Int32List colors;
  int count = 0;
}

class _RenderGlyphText extends RenderBox {
  _RenderGlyphText(
    this._text,
    this._font,
    this._assets,
    this._style,
    this._align,
    this._width,
    this._maxLines,
    this._px,
    this._dpr,
  ) {
    _paint.filterQuality = _pixelFont(_font.name)
        ? FilterQuality.none
        : FilterQuality.low;
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    UiAssets.swapped.addListener(_relayout);
  }

  @override
  void detach() {
    UiAssets.swapped.removeListener(_relayout);
    super.detach();
  }

  /// Lays the text out again with the pictures that [UiAssets.swap] gives
  /// now.
  void _relayout() {
    _layout = null;
    markNeedsLayout();
  }

  String _text;
  UiFont _font;
  UiAssets _assets;
  UiTextStyle _style;
  UiAlign _align;
  double? _width;
  int _maxLines;
  double _px, _dpr;

  TextLayout? _layout;
  List<_Batch> _batches = const [];
  final _paint = Paint()..filterQuality = FilterQuality.low;

  /// The Mojang Bitmap fonts, S2's `GameplayDisplay` faces, draw their
  /// texels as square blocks, point sampled as the exe draws them. A
  /// filtered page blurs the glyph's edge into its drop shadow at sizes over
  /// the page's own [ORACLE S2 main menu at 1280x800, sharp glyph and
  /// shadow edges].
  static bool _pixelFont(String name) =>
      name.startsWith('GameplayDisplay') || name.startsWith('mojangBitmap');

  void set(
    String text,
    UiFont font,
    UiAssets assets,
    UiTextStyle style,
    UiAlign align,
    double? width,
    int maxLines,
    double px,
    double dpr,
  ) {
    if (text == _text &&
        font == _font &&
        style == _style &&
        align == _align &&
        width == _width &&
        maxLines == _maxLines &&
        px == _px &&
        dpr == _dpr) {
      return;
    }
    _dpr = dpr;
    _text = text;
    _font = font;
    _assets = assets;
    _style = style;
    _align = align;
    _width = width;
    _maxLines = maxLines;
    _px = px;
    _layout = null;
    _paint.filterQuality = _pixelFont(font.name)
        ? FilterQuality.none
        : FilterQuality.low;
    markNeedsLayout();
  }

  static Vector4 _v(Color c) => Vector4(c.r, c.g, c.b, c.a);

  TextLayout _lay() => _layout ??= layoutText(
    _text,
    _font.font,
    TextLayoutStyle(
      color: _v(_style.color),
      shadowColor: _v(_style.shadowColor),
      shadowHeight: _style.shadowHeight,
      glyphScale: _style.glyphScale,
      leading: _style.leading,
    ),
    width: _width ?? 0,
    hAlign: _align.index + 1,
    vAlign: 1,
    maxLines: _maxLines,
    imageSize: (t) {
      final i = _assets.image(t);
      if (i == null) {
        // An image of the text that the kit has not loaded yet: the text
        // lays out again once it is there.
        // alloc: a text's image that is not loaded, once per image
        unawaited(
          _assets.loadImage(t).then((loaded) {
            if (loaded == null || !attached) return;
            _layout = null;
            markNeedsLayout();
          }),
        );
      }
      return i == null ? null : (i.width.toDouble(), i.height.toDouble());
    },
    fontOf: (file) => _assets.font(file)?.font,
    minecraft2: true,
  );

  /// The size of the text in logical pixels. No constraint changes it.
  Size _natural() {
    final l = _lay();
    return Size(
      (_width ?? (l.boxMaxX - l.boxMinX)) * _px,
      (l.boxMaxY - l.boxMinY) * _px,
    );
  }

  @override
  double computeMinIntrinsicWidth(double height) => _natural().width;
  @override
  double computeMaxIntrinsicWidth(double height) => _natural().width;
  @override
  double computeMinIntrinsicHeight(double width) => _natural().height;
  @override
  double computeMaxIntrinsicHeight(double width) => _natural().height;
  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      constraints.constrain(_natural());

  @override
  void performLayout() {
    final l = _lay();
    size = constraints.constrain(_natural());
    // The layout's x origin is the box's left edge for a left alignment,
    // its middle or its right edge for the others.
    final ox = _width == null
        ? -l.boxMinX
        : switch (_align) {
            UiAlign.left => 0.0,
            UiAlign.center => _width! / 2,
            UiAlign.right => _width!,
          };
    _batches = _build(l, ox, l.boxMaxY);
    _box = _style.background.a > 0 ? _boxOf(l, ox, l.boxMaxY) : null;
  }

  /// The Text Background box, null without one.
  Path? _box;
  final _boxPaint = Paint();

  // alloc-cold: a text is laid out again only when it or its size changes.
  Path _boxOf(TextLayout l, double ox, double top) {
    final b = textBackgroundBox(
      l,
      minWidth: _style.backgroundMin.width,
      minHeight: _style.backgroundMin.height,
      extrudeX: _style.backgroundExtrude.dx,
      extrudeY: _style.backgroundExtrude.dy,
      hAlign: _align.index + 1,
      vAlign: 1,
    );
    final v = b.vertices;
    Offset at(int i) =>
        Offset((v[i * 2] + ox) * _px, (top - v[i * 2 + 1]) * _px);
    // The mesh's outline, its chamfered octagon: the top edge's two
    // vertices, the right side's two, the bottom's two, the left side's two.
    return Path()..addPolygon([
      for (final i in const [2, 6, 10, 11, 9, 5, 1, 0]) at(i),
    ], true);
  }

  /// The face of the text's smooth font family that draws its glyphs at
  /// least at their size on the screen's device pixels, with the index of
  /// the text's own glyphs. Null for a bitmap font, at one device pixel per
  /// logical pixel, or when the text's own face is that face. The faces are the same letters rendered at 28 to 60 pixels, and
  /// a smaller face drawn larger than its texels blurs.
  (UiFont, Map<int, int>)? _sharpFace(TextLayout l) {
    final name = _font.name;
    // At one device pixel per logical pixel the text's own face is the
    // one the exe draws at that size.
    if (_dpr <= 1 || _pixelFont(name)) return null;
    final size = _sizes.where(name.endsWith).firstOrNull;
    if (size == null) return null;
    final family = name.substring(0, name.length - size.length);
    final shown = _font.font.height * _style.glyphScale * _px * _dpr;
    UiFont? pick;
    for (final s in _sizes) {
      final f = _assets.font('$family$s');
      if (f == null) continue;
      pick = f;
      if (f.font.height >= shown * 0.98) break;
    }
    if (pick == null || pick.font.height <= _font.font.height) return null;
    return (pick, _glyphsByUv(_font.font));
  }

  // alloc-cold: a text is laid out again only when it or its size changes.
  List<_Batch> _build(TextLayout l, double ox, double top) {
    final byImage = <ui.Image, _Batch>{};
    final counts = <ui.Image, int>{};
    ui.Image? imageOf(int page, String? font) {
      if (page < 0) return null;
      final f = font == null ? _font : _assets.font(font);
      if (f == null || page >= f.pages.length) return null;
      return f.pages[page];
    }

    final sharp = _sharpFace(l);
    // A glyph of the text's own font draws from [sharp]'s page when there
    // is one: its quad is the layout's, the glyph's picture the larger
    // face's at the same size.
    _Drawn? drawn(TextQuad q) {
      if (sharp == null || q.page < 0 || q.font != null) return null;
      final (face, index) = sharp;
      final f = _font.font;
      final cp = index[_uvKey(q.page, q.u0, q.v0, f)];
      final g = cp == null ? null : f.glyphs[cp];
      final big = cp == null ? null : face.font.glyphs[cp];
      if (g == null || big == null || g.width == 0) return null;
      if (big.page >= face.pages.length) return null;
      final c = q.corners;
      final gs = (c[4] - c[0]) / g.width;
      final r = f.height / face.font.height;
      return (
        image: face.pages[big.page],
        left: c[0] + (big.xOffset * r - g.xOffset) * gs,
        top: c[1] - (big.yOffset * r - g.yOffset) * gs,
        width: big.width * r * gs,
        glyph: big,
      );
    }

    for (final q in l.quads) {
      final i =
          drawn(q)?.image ??
          imageOf(q.page, q.font) ??
          _assets.image(q.image ?? '');
      if (i != null) counts[i] = (counts[i] ?? 0) + 1;
    }
    for (final q in l.quads) {
      final d = drawn(q);
      final img =
          d?.image ?? imageOf(q.page, q.font) ?? _assets.image(q.image ?? '');
      if (img == null) continue;
      final b = byImage[img] ??= _Batch(img, counts[img]!);
      final c = q.corners;
      final g = d?.glyph;
      final u0 = g?.left ?? q.u0, v0 = g?.top ?? q.v0;
      final u1 = g?.right ?? q.u1, v1 = g?.bottom ?? q.v1;
      final x0 = ((d?.left ?? c[0]) + ox) * _px;
      final y0 = (top - (d?.top ?? c[1])) * _px;
      final sw = (u1 - u0) * img.width;
      final qw = (d?.width ?? (c[4] - c[0])) * _px;
      final s = sw == 0 ? 0.0 : qw / sw;
      final k = b.count * 4;
      b.transforms
        ..[k] = s
        ..[k + 1] = 0
        ..[k + 2] = x0
        ..[k + 3] = y0;
      b.rects
        ..[k] = u0 * img.width
        ..[k + 1] = v0 * img.height
        ..[k + 2] = u1 * img.width
        ..[k + 3] = v1 * img.height;
      b.colors[b.count] = Color.from(
        alpha: q.color.w.clamp(0, 1),
        red: q.color.x.clamp(0, 1),
        green: q.color.y.clamp(0, 1),
        blue: q.color.z.clamp(0, 1),
      ).toARGB32();
      b.count++;
    }
    return [...byImage.values];
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final canvas = context.canvas;
    canvas.save();
    canvas.translate(offset.dx, offset.dy);
    if (_box case final box?) {
      canvas.drawPath(box, _boxPaint..color = _style.background);
    }
    for (final b in _batches) {
      canvas.drawRawAtlas(
        b.image,
        b.transforms,
        b.rects,
        b.colors,
        BlendMode.modulate,
        null,
        _paint,
      );
    }
    canvas.restore();
  }
}
