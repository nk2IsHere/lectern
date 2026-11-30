// Text in one of the game's bitmap fonts, laid out by the game's own Text2
// layout (mcsm_look's layoutText, with the game's markup) and drawn from
// the font's page textures.
import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:mcsm_look/mcsm_look.dart'
    show TextLayout, TextLayoutStyle, layoutText, textBackgroundBox;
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
  });

  final String text;
  final UiTextStyle style;
  final UiAlign align;
  final double? width;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final kit = UiTheme.of(context);
    final px = UiScale.of(context);
    final font = kit.assets.font(style.font);
    if (font == null) {
      return SizedBox(
        width: width == null ? null : width! * px,
        child: Text(
          stripMarkup(text),
          textAlign: switch (align) {
            UiAlign.left => TextAlign.left,
            UiAlign.center => TextAlign.center,
            UiAlign.right => TextAlign.right,
          },
          maxLines: maxLines > 0 ? maxLines : null,
          style: TextStyle(color: style.color, fontSize: 24 * px),
        ),
      );
    }
    return _GlyphText(
      text: text,
      font: font,
      assets: kit.assets,
      style: style,
      align: align,
      width: width,
      maxLines: maxLines,
      px: px,
    );
  }
}

/// [text] without the game's `^…^` tags and `<…>` images.
String stripMarkup(String text) => text
    .replaceAll(RegExp(r'\^[^^]*\^'), '')
    .replaceAll(RegExp(r'<[^>]*>'), '');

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
  });

  final String text;
  final UiFont font;
  final UiAssets assets;
  final UiTextStyle style;
  final UiAlign align;
  final double? width;
  final int maxLines;
  final double px;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderGlyphText(text, font, assets, style, align, width, maxLines, px);

  @override
  void updateRenderObject(BuildContext context, _RenderGlyphText r) =>
      r.set(text, font, assets, style, align, width, maxLines, px);
}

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
  ) {
    _paint.filterQuality = _pixelFont(_font.name)
        ? FilterQuality.none
        : FilterQuality.low;
  }

  String _text;
  UiFont _font;
  UiAssets _assets;
  UiTextStyle _style;
  UiAlign _align;
  double? _width;
  int _maxLines;
  double _px;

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
  ) {
    if (text == _text &&
        font == _font &&
        style == _style &&
        align == _align &&
        width == _width &&
        maxLines == _maxLines &&
        px == _px) {
      return;
    }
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

  @override
  void performLayout() {
    final l = _lay();
    final w = _width ?? (l.boxMaxX - l.boxMinX);
    final h = l.boxMaxY - l.boxMinY;
    size = constraints.constrain(Size(w * _px, h * _px));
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

    for (final q in l.quads) {
      final i = imageOf(q.page, q.font) ?? _assets.image(q.image ?? '');
      if (i != null) counts[i] = (counts[i] ?? 0) + 1;
    }
    for (final q in l.quads) {
      final img = imageOf(q.page, q.font) ?? _assets.image(q.image ?? '');
      if (img == null) continue;
      final b = byImage[img] ??= _Batch(img, counts[img]!);
      final c = q.corners;
      final x0 = (c[0] + ox) * _px;
      final y0 = (top - c[1]) * _px;
      final sw = (q.u1 - q.u0) * img.width;
      final qw = (c[4] - c[0]) * _px;
      final s = sw == 0 ? 0.0 : qw / sw;
      final k = b.count * 4;
      b.transforms
        ..[k] = s
        ..[k + 1] = 0
        ..[k + 2] = x0
        ..[k + 3] = y0;
      b.rects
        ..[k] = q.u0 * img.width
        ..[k + 1] = q.v0 * img.height
        ..[k + 2] = q.u1 * img.width
        ..[k + 3] = q.v1 * img.height;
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
