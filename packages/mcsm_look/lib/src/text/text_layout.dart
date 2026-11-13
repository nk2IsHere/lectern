// Text2's layout as GameApp.exe runs it (formats/telltale/visual/text.md
// "Text2 layout"): markup, words and greedy wrap, line metrics, pages,
// placement and the glyph quads with their drop shadows. Everything is in
// layout pixels, x right, y up.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_math/ucrt.dart' as ucrt;
import 'package:vector_math/vector_math.dart';

/// One `Font::GlyphInfo`: the UV rect on its page and the metrics in font
/// pixels.
class FontGlyph {
  const FontGlyph({
    required this.page,
    required this.left,
    required this.right,
    required this.top,
    required this.bottom,
    required this.xOffset,
    required this.yOffset,
    required this.width,
    required this.height,
    required this.advance,
  });
  final int page;
  final double left, right, top, bottom;
  final double xOffset, yOffset, width, height, advance;
}

/// A `Font` (the slice's `fonts/<name>.json`).
class TextFont {
  TextFont({
    required this.height,
    required this.base,
    required this.pageWidth,
    required this.pageHeight,
    required this.glyphs,
  });

  factory TextFont.fromJson(Map<String, Object?> j) {
    double d(Object? v) => (v as num).toDouble();
    return TextFont(
      height: d(j['height']),
      base: d(j['base']),
      pageWidth: d(j['pageWidth'] ?? 512),
      pageHeight: d(j['pageHeight'] ?? 512),
      glyphs: {
        for (final g in (j['glyphs'] as List).cast<List>())
          g[0] as int: FontGlyph(
            page: g[1] as int,
            left: d(g[3]),
            right: d(g[4]),
            top: d(g[5]),
            bottom: d(g[6]),
            xOffset: d(g[7]),
            yOffset: d(g[8]),
            width: d(g[9]),
            height: d(g[10]),
            advance: d(g[11]),
          ),
      },
    );
  }

  final double height, base, pageWidth, pageHeight;
  final Map<int, FontGlyph> glyphs;

  /// A missing glyph, or one with an empty rect, is glyph 0.
  FontGlyph? glyph(int cp) {
    final g = glyphs[cp];
    if (g != null && g.right - g.left != 0) return g;
    return glyphs[0];
  }
}

/// The layout style record (0x4c bytes): what the keys set and the markup
/// tags change.
class TextLayoutStyle {
  TextLayoutStyle({
    required this.color,
    required this.shadowColor,
    this.kerning = 1,
    this.leading = 1,
    this.skew = 0,
    this.shadowHeight = 0,
    this.glyphScale = 1,
    Vector4? imageColor,
    this.imageScale = 1,
    this.font,
    this.fontName,
  }) : imageColor = imageColor ?? Vector4(1, 1, 1, 1);

  Vector4 color, shadowColor;
  double kerning, leading, skew, shadowHeight, glyphScale;

  /// Text Image Color (style +0x14) and Text Image Scale (+0x48): the
  /// inline images' tint and size factor.
  Vector4 imageColor;
  double imageScale;

  /// `^font:<name>^`'s font and its file (null: the text's own), a handle
  /// in the exe's style record (formats/telltale/visual/text.md "Markup").
  TextFont? font;
  String? fontName;

  TextLayoutStyle copy() => TextLayoutStyle(
    color: color.clone(),
    shadowColor: shadowColor.clone(),
    kerning: kerning,
    leading: leading,
    skew: skew,
    shadowHeight: shadowHeight,
    glyphScale: glyphScale,
    imageColor: imageColor.clone(),
    imageScale: imageScale,
    font: font,
    fontName: fontName,
  );
}

/// One glyph quad (or its shadow): corners top-left, bottom-left,
/// bottom-right, top-right as (x, y) pairs, the UV rect and the colour.
class TextQuad {
  TextQuad(
    this.page,
    this.shadow,
    this.corners,
    this.u0,
    this.v0,
    this.u1,
    this.v1,
    this.color, {
    this.image,
    this.index = 0,
    this.font,
  });

  /// A font page, or -1 for an inline image.
  final int page;

  /// The font file of [page] when markup set one (`^font:…^`), else null:
  /// the text's own font.
  final String? font;

  /// The inline image's texture (`<name.d3dtx:dy>` markup), else null.
  final String? image;
  final bool shadow;
  final List<double> corners;
  final double u0, v0, u1, v1;
  final Vector4 color;

  /// The quad's place in the text's quad order (all pages; a shadow has
  /// its glyph's): the playback draws the quads below a limit
  /// ([textQuadLimit]).
  final int index;

  double get left => math.min(corners[0], corners[2]);
  double get right => math.max(corners[4], corners[6]);
  double get topY => corners[1];
  double get bottomY => corners[3];
}

class TextLine {
  TextLine(this.width, this.height);
  final double width, height;
}

class TextLayout {
  TextLayout(
    this.lines,
    this.quads, {
    this.boxMinX = 0,
    this.boxMinY = 0,
    this.boxMaxX = 0,
    this.boxMaxY = 0,
    this.pageQuads = const [0, 0],
    this.page = 0,
  });
  final List<TextLine> lines;

  /// The cumulative quad counts of the pages (T+0x94): `pageQuads[k]` quads
  /// come before page k; the last entry is the total (T+0x98).
  final List<int> pageQuads;

  /// The page laid out ([lines], [quads]).
  final int page;

  int get pageCount => pageQuads.length - 1;

  /// The Text Background box's extents in layout pixels: from
  /// (0,0,0,0) — it always contains the anchor — each line's top before and
  /// bottom after its drop, each element's advance span.
  final double boxMinX, boxMinY, boxMaxX, boxMaxY;

  /// Shadows first, then the glyphs, each in text order.
  final List<TextQuad> quads;
}

/// Markup units: a code point and the style it was set in.
class _Unit {
  _Unit(this.cp, this.style, {this.image, this.dy = 0});
  final int cp;
  final TextLayoutStyle style;

  /// An image element (cp −1): the texture and its vertical offset.
  final String? image;
  final double dy;
  bool get isImage => image != null;
  bool get isNewline => cp == 0x0a || cp == 0x0d;
  bool get isSpace => cp == 0x20 || cp == 0x09;
}

/// One word element: a maximal unbreakable run (or one whitespace or
/// newline unit).
class _Word {
  _Word(this.units, this.width);
  final List<_Unit> units;
  final double width;
  bool get isNewline => units.length == 1 && units.first.isNewline;
  bool get isSpace => units.every((u) => u.isSpace);
}

/// Lays out [text] (code points) in [font] from [style]. [width] is the wrap
/// width in pixels (Text Width × 100; ≤ 0: no wrapping). [hAlign]: 0 None,
/// 1 Left, 2 Centered, 3 Right; [vAlign]: 0 None, 1 Top, 2 Middle, 3 Bottom.
/// [imageSize]: an inline image texture's size in texels (null: unknown, the
/// image takes no room and draws nothing).
/// [page]: the Max Lines page laid out ([textPage] picks it), the
/// others only counted. [fontOf] finds the font a `^font:<name>^` tag names
/// (its file, `.font` added when missing); without it, or for a font it
/// doesn't find, the tag changes nothing. Not modelled: the CJK break rules.
TextLayout layoutText(
  String text,
  TextFont font,
  TextLayoutStyle style, {
  double width = 0,
  int hAlign = 1,
  int vAlign = 2,
  int maxLines = 0,
  int page = 0,
  (double, double)? Function(String texture)? imageSize,
  TextFont? Function(String file)? fontOf,
  bool minecraft2 = false,
}) {
  final units = _markup(text, style, fontOf);
  // Each glyph takes its metrics and page from its style's font: the
  // markup's, else the text's [INF the per-glyph use].
  TextFont fo(_Unit u) => u.style.font ?? font;
  // An image element: width = texture width × Image Scale.
  (double, double)? size(_Unit u) => imageSize?.call(u.image!);
  double adv(_Unit u) {
    if (u.isImage) return (size(u)?.$1 ?? 0) * u.style.imageScale;
    final g = fo(u).glyph(u.cp);
    if (u.isNewline || g == null || g.width <= 0) return 0;
    return g.advance * u.style.glyphScale * u.style.kerning;
  }

  // Words: a break opportunity sits next to any whitespace or newline.
  final words = <_Word>[];
  var run = <_Unit>[];
  void flush() {
    if (run.isEmpty) return;
    words.add(_Word(run, run.fold(0.0, (s, u) => s + adv(u))));
    run = [];
  }

  for (final u in units) {
    if (u.isSpace || u.isNewline) {
      flush();
      words.add(_Word([u], adv(u)));
    } else {
      run.add(u);
    }
  }
  flush();

  // Greedy wrap.
  final lines = <List<_Word>>[[]];
  var lw = 0.0;
  final skipLeading = hAlign >= 1 && hAlign <= 3;
  void newLine() {
    lines.add([]);
    lw = 0;
  }

  for (final w in words) {
    if (w.isNewline) {
      lines.last.add(w);
      newLine();
      continue;
    }
    if (lw <= 0 && skipLeading && w.isSpace) continue;
    if (width > 0 && lw + w.width >= width) {
      if (w.width < width) {
        newLine();
        if (skipLeading && w.isSpace) continue;
        lines.last.add(w);
        lw = w.width;
      } else {
        // Split by characters, filling lines while the sum stays below W.
        var piece = <_Unit>[];
        var pw = 0.0;
        for (final u in w.units) {
          final a = adv(u);
          if (lw + pw + a >= width && (piece.isNotEmpty || lw > 0)) {
            if (piece.isNotEmpty) lines.last.add(_Word(piece, pw));
            newLine();
            piece = [];
            pw = 0;
          }
          piece.add(u);
          pw += a;
        }
        if (piece.isNotEmpty) {
          lines.last.add(_Word(piece, pw));
          lw += pw;
        }
      }
      continue;
    }
    lines.last.add(w);
    lw += w.width;
  }
  if (lines.length > 1 && lines.last.isEmpty) lines.removeLast();
  // Centred and right-aligned lines drop a trailing space.
  final trim = hAlign == 2 || hAlign == 3;
  for (final line in lines) {
    if (trim && line.isNotEmpty && line.last.isSpace) line.removeLast();
  }
  // Max Lines To Display: pages of that many lines (≤ 0: one page), with
  // their cumulative element counts. Every character counts, spaces too,
  // though a space draws nothing [ORACLE ep105 cs_aidenThroneRoom_4];
  // newlines don't and images do [INF] (formats/telltale/visual/text.md
  // "Playback: Percent To Display, linked lines and pages").
  int quadsOf(List<_Word> line) {
    var n = 0;
    for (final w in line) {
      for (final u in w.units) {
        if (!u.isNewline) n++;
      }
    }
    return n;
  }

  final perPage = maxLines > 0 ? maxLines : lines.length;
  final pageQuads = <int>[0];
  for (var i = 0; i < lines.length; i += perPage) {
    var n = pageQuads.last;
    for (final l in lines.skip(i).take(perPage)) {
      n += quadsOf(l);
    }
    pageQuads.add(n);
  }
  final shownPage = page.clamp(0, pageQuads.length - 2);
  if (pageQuads.length > 2) {
    final from = shownPage * perPage;
    final keep = lines.sublist(from, math.min(from + perPage, lines.length));
    lines
      ..clear()
      ..addAll(keep);
  }
  var quadIndex = pageQuads[shownPage];

  // Line metrics and the page.
  final metrics = <({double width, double h, double base, int d})>[];
  final leading = style.leading;
  for (final line in lines) {
    var w = 0.0;
    for (final e in line) {
      w += e.width;
    }
    // An image element's descent is −1: it stays out of the line metrics;
    // a word's metrics come from its first glyph.
    _Unit? first(_Word e) => e.units.where((u) => !u.isImage).firstOrNull;
    double descent(_Word e) {
      final u = first(e)!, f = fo(u);
      return (f.height - f.base) * u.style.glyphScale;
    }

    double height(_Word e) => fo(first(e)!).height * first(e)!.style.glyphScale;
    final glyphWords = [
      for (final e in line)
        if (first(e) != null) e,
    ];
    var d = 0;
    final ds = [
      for (final e in glyphWords)
        if (descent(e) >= 0) descent(e).truncate(),
    ]..sort();
    if (ds.isNotEmpty) d = ds.first;
    var above = 0.0, below = 0.0;
    for (final e in glyphWords) {
      final lower = math.max(descent(e) - d, 0.0);
      above = math.max(above, height(e) - lower);
      below = math.min(below, -lower);
    }
    if (glyphWords.isEmpty) {
      above = font.height * style.glyphScale;
    }
    metrics.add((
      width: w,
      // S2 spaces lines by Leading but keeps a line's own height: its
      // single-line texts sit as with Leading 1. [ORACLE2 ep201 Treasure
      // Room Intro, first choice: the dialog buttons, Leading 0.9] [INF
      // several lines]
      h: (above - below) * (minecraft2 && metrics.isEmpty ? 1 : leading),
      base: below.abs(),
      d: d,
    ));
  }
  var pageH = 0.0;
  for (final m in metrics) {
    // The page applies Leading a second time (an exe quirk; GameApp.exe's).
    pageH += minecraft2 ? m.h : m.h * leading;
  }

  // Placement and the quads.
  final main = <TextQuad>[], shadows = <TextQuad>[];
  // GameApp.exe's D3D9 half-texel offset; Minecraft2.exe's D3D11 has none.
  // [ORACLE2 ep201 first choice: the dialog buttons' UVs]
  // Minecraft2.exe places the quads in float32, step by step (its shadow
  // corners round apart from GameApp.exe's). [ORACLE2 ep201 first choice:
  // the dialog buttons' shadow quads]
  double f(double v) => minecraft2 ? ucrt.r32(v) : v;
  var y = vAlign == 2
      ? pageH * 0.5
      : vAlign == 3
      ? pageH
      : 0.0;
  var minX = 0.0, maxX = 0.0, minY = 0.0, maxY = 0.0;
  for (var li = 0; li < lines.length; li++) {
    final m = metrics[li];
    maxY = math.max(maxY, y);
    y -= m.h;
    minY = math.min(minY, y);
    var x = hAlign == 2
        ? -0.5 * m.width
        : hAlign == 3
        ? -m.width
        : 0.0;
    for (final e in lines[li]) {
      minX = math.min(minX, x);
      maxX = math.max(maxX, x + e.width);
      final u0 = e.units.where((u) => !u.isImage).firstOrNull ?? e.units.first;
      final f0 = fo(u0);
      final v = math.max(
        (f0.height - f0.base) * u0.style.glyphScale - m.d,
        0.0,
      );
      final by = y + m.base - v;
      for (final u in e.units) {
        if (u.isNewline) continue;
        final idx = quadIndex++;
        if (u.isImage) {
          // The image element's draw (formats/telltale/visual/text.md
          // "Inline images"): bottom at the
          // line's baseline (y + d) + dy × Image Scale, texture size × Image
          // Scale, Image Color; a drop shadow like the glyphs'.
          final sz = size(u);
          final st = u.style;
          if (sz != null) {
            final sc = st.imageScale;
            TextQuad img(double qx, double qy, Vector4 c, bool shadow) {
              final bottom = qy, top = qy + sz.$2 * sc;
              final xr = qx + sz.$1 * sc;
              return TextQuad(
                -1,
                shadow,
                [qx, top, qx, bottom, xr, bottom, xr, top],
                0,
                0,
                1,
                1,
                c,
                image: u.image,
                index: idx,
              );
            }

            final iy = y + m.base + m.d + u.dy * st.imageScale;
            if (st.shadowHeight > 0) {
              shadows.add(
                img(
                  x + st.shadowHeight,
                  iy - st.shadowHeight,
                  st.shadowColor,
                  true,
                ),
              );
            }
            main.add(img(x, iy, st.imageColor, false));
          }
          x += adv(u);
          continue;
        }
        final gf = fo(u);
        final g = gf.glyph(u.cp);
        if (g == null || g.width <= 0) continue;
        final st = u.style;
        final hu = minecraft2 ? 0.0 : 0.5 / gf.pageWidth;
        final hv = minecraft2 ? 0.0 : 0.5 / gf.pageHeight;
        final gs = st.glyphScale;
        if (!u.isSpace) {
          TextQuad quad(double qx, double qy, Vector4 c, bool shadow) {
            final top = f(f(qy + f(gf.height * gs)) - f(g.yOffset * gs));
            final bottom = f(top - f(g.height * gs));
            final xl = f(qx + f(g.xOffset * gs));
            final xr = f(xl + f(g.width * gs));
            final sk = st.skew * gs;
            return TextQuad(
              g.page,
              shadow,
              [xl + sk, top, xl - sk, bottom, xr - sk, bottom, xr + sk, top],
              g.left + hu,
              g.top + hv,
              g.right + hu,
              g.bottom + hv,
              c,
              index: idx,
              font: st.fontName,
            );
          }

          if (st.shadowHeight > 0) {
            shadows.add(
              quad(
                f(x + st.shadowHeight),
                f(by - st.shadowHeight),
                st.shadowColor,
                true,
              ),
            );
          }
          main.add(quad(x, by, st.color, false));
        }
        x += g.advance * gs * st.kerning;
      }
    }
  }
  return TextLayout(
    [for (final m in metrics) TextLine(m.width, m.h)],
    [...shadows, ...main],
    boxMinX: minX,
    boxMinY: minY,
    boxMaxX: maxX,
    boxMaxY: maxY,
    pageQuads: pageQuads,
    page: shownPage,
  );
}

final _f32 = Float32List(1);
double _r(double x) => (_f32..[0] = x)[0];

/// The fraction of a text its draw shows (formats/telltale/visual/text.md
/// "Playback: Percent To Display, linked lines and pages"): Percent To Display
/// below 1 gives `sat(pct + 1e-6)`; otherwise a linked subtitle line's
/// progress ([line], the game's `time / (length − 0.75)` saturated, or 1),
/// else 1. Float32 as the exe.
double textPlayback(double percent, double? line) {
  final pct = _r(percent);
  if (1.0 > pct) {
    var p = _r(pct + _r(1e-6));
    if (!(p >= 0)) p = 0;
    if (_r(p - 1) >= 0) p = 1;
    return p;
  }
  return line ?? 1;
}

/// The page a text shows at playback fraction [p] (same section):
/// page 0 without a linked line; with one, the last page whose start
/// (`pageQuads[k] / total`, float32) is at most [p].
int textPage(List<int> pageQuads, double p, {required bool linked}) {
  if (!linked) return 0;
  final count = pageQuads.length;
  final total = pageQuads.last.toDouble();
  var i = 0;
  while (i < count && !(_r(pageQuads[i] / total) > p)) {
    i++;
  }
  i--;
  if (i <= 0) i = 0;
  return math.min(i, count - 2);
}

/// The quads the draw shows of [layout]'s page at playback fraction [p]
/// and Text Playback Speed [speed] (same section): every quad of the
/// page for p ≥ 1, else the first `min(n, trunc((p − a)/(b − a) · speed ·
/// n))` (at least 0), a and b the page's start and end fractions; the
/// result is a [TextQuad.index] bound (quads below it draw).
int textQuadLimit(TextLayout layout, double p, double speed) {
  final q = layout.pageQuads, k = layout.page;
  final start = q[k];
  var n = q[k + 1] - start;
  if (1.0 > p) {
    final total = _r(q.last.toDouble());
    final a = _r(start / total);
    final b = _r(_r(q[k + 1] / total) - a);
    final m = _r(_r(_r(_r(p - a) / b) * _r(speed)) * n);
    // cvttss2si: NaN or out of int32 range gives 0x80000000.
    final t = m.isFinite && m > -2147483649.0 && m < 2147483648.0
        ? m.truncate()
        : -0x80000000;
    if (t < n) n = t;
    if (n < 0) n = 0;
  }
  return start + n;
}

/// The Text Background mesh (formats/telltale/visual/text.md "Background
/// box") in layout pixels: the extents grown to Min Width/Height (×100
/// already applied by the caller) by alignment, then a rectangle extruded by
/// (e, f) with chamfered corners — 12 vertices (x, y) and 14 triangles from
/// the shared index buffer.
({List<double> vertices, List<int> indices}) textBackgroundBox(
  TextLayout l, {
  required double minWidth,
  required double minHeight,
  required double extrudeX,
  required double extrudeY,
  required int hAlign,
  required int vAlign,
}) {
  var (minX, maxX, minY, maxY) = (l.boxMinX, l.boxMaxX, l.boxMinY, l.boxMaxY);
  if (minWidth > maxX - minX) {
    switch (hAlign) {
      case 1:
        maxX = minWidth;
      case 2:
        minX = -minWidth / 2;
        maxX = minWidth / 2;
      default:
        minX = maxX - minWidth;
    }
  }
  if (minHeight > maxY - minY) {
    switch (vAlign) {
      case 1:
        minY = maxY - minHeight;
      case 3:
        maxY = minHeight;
      default:
        final grow = (minHeight - (maxY - minY)) / 2;
        minY -= grow;
        maxY += grow;
    }
  }
  final e = extrudeX, f = extrudeY;
  return (
    vertices: [
      minX - e, maxY, minX - e, minY, //
      minX, maxY + f, minX, maxY, minX, minY, minX, minY - f,
      maxX, maxY + f, maxX, maxY, maxX, minY, maxX, minY - f,
      maxX + e, maxY, maxX + e, minY,
    ],
    indices: const [
      0, 1, 3, 3, 1, 4, 2, 3, 6, 6, 3, 7, 7, 3, 4, 7, 4, 8, 8, 4, 5, //
      8, 5, 9, 7, 8, 10, 10, 8, 11, 2, 0, 3, 4, 1, 5, 6, 7, 10, 11, 8, 9,
    ],
  );
}

/// The markup pass: `\` escapes, `^name:value^` sets,
/// `^name^` resets one field, `^^` resets all; `<texture:dy>` is an image.
List<_Unit> _markup(
  String text,
  TextLayoutStyle base,
  TextFont? Function(String file)? fontOf,
) {
  final cps = text.runes.toList();
  final out = <_Unit>[];
  var cur = base.copy();
  for (var i = 0; i < cps.length; i++) {
    final c = cps[i];
    if (c == 0x5c && i + 1 < cps.length) {
      out.add(_Unit(cps[++i], cur));
      continue;
    }
    if (c == 0x5e) {
      final end = cps.indexOf(0x5e, i + 1);
      if (end < 0) break; // an unterminated tag is dropped
      final tag = String.fromCharCodes(cps.sublist(i + 1, end));
      i = end;
      cur = _applyTag(tag, cur, base, fontOf);
      continue;
    }
    if (c == 0x3c) {
      final end = cps.indexOf(0x3e, i + 1);
      if (end >= 0) {
        // `<texture:dy>`: the number (CRT atof) offsets the
        // image vertically.
        final body = String.fromCharCodes(cps.sublist(i + 1, end)).trim();
        final colon = body.lastIndexOf(':');
        final name = (colon < 0 ? body : body.substring(0, colon)).trim();
        final dy = colon < 0
            ? 0.0
            : double.tryParse(body.substring(colon + 1).trim()) ?? 0.0;
        i = end;
        if (name.isNotEmpty) out.add(_Unit(-1, cur, image: name, dy: dy));
        continue;
      }
    }
    out.add(_Unit(c, cur));
  }
  return out;
}

TextLayoutStyle _applyTag(
  String tag,
  TextLayoutStyle cur,
  TextLayoutStyle base,
  TextFont? Function(String file)? fontOf,
) {
  if (tag.isEmpty) return base.copy();
  final colon = tag.indexOf(':');
  final name = (colon < 0 ? tag : tag.substring(0, colon)).trim();
  final value = colon < 0 ? null : tag.substring(colon + 1).trim();
  final s = cur.copy();
  double num(String v) => double.tryParse(v) ?? 0;
  switch (name) {
    case 'color':
      s.color = value == null ? base.color.clone() : _color(value);
    case 'shadowColor':
      s.shadowColor = value == null ? base.shadowColor.clone() : _color(value);
    case 'kerning':
      s.kerning = value == null ? base.kerning : num(value);
    case 'skew':
      s.skew = value == null ? base.skew : num(value);
    case 'shadowHeight':
      s.shadowHeight = value == null ? base.shadowHeight : num(value);
    case 'glyphScale':
      s.glyphScale = value == null ? base.glyphScale : num(value);
    case 'imageScale':
      s.imageScale = value == null ? base.imageScale : num(value);
    case 'imageColor':
      s.imageColor = value == null ? base.imageColor.clone() : _color(value);
    // The font resource of that name, `.font` added when the name lacks it
    // (formats/telltale/visual/text.md "Markup"); a name no resource has
    // (the credits' MenuGameplaySmall, which S2 doesn't ship) draws in the
    // text's own font [INF: the exe's credits show those lines so].
    case 'font':
      final file = value == null || value.isEmpty
          ? null
          : value.toLowerCase().endsWith('.font')
          ? value
          : '$value.font';
      final f = file == null ? null : fontOf?.call(file);
      s
        ..font = f ?? base.font
        ..fontName = f == null ? base.fontName : file;
  }
  return s;
}

/// `#rrggbb`, a colour name (the exe's colour table), or white.
Vector4 _color(String v) {
  if (v.startsWith('#') && v.length >= 7) {
    int h(int i) => int.tryParse(v.substring(i, i + 2), radix: 16) ?? 0;
    return Vector4(h(1) / 255, h(3) / 255, h(5) / 255, 1);
  }
  const half = 0.5;
  return switch (v.toLowerCase()) {
    'black' => Vector4(0, 0, 0, 1),
    'red' => Vector4(1, 0, 0, 1),
    'green' => Vector4(0, 1, 0, 1),
    'blue' => Vector4(0, 0, 1, 1),
    'cyan' => Vector4(0, 1, 1, 1),
    'magenta' => Vector4(1, 0, 1, 1),
    'yellow' => Vector4(1, 1, 0, 1),
    'dark-red' => Vector4(half, 0, 0, 1),
    'dark-green' => Vector4(0, half, 0, 1),
    'dark-blue' => Vector4(0, 0, half, 1),
    'dark-cyan' => Vector4(0, half, half, 1),
    'dark-magenta' => Vector4(half, 0, half, 1),
    'dark-yellow' => Vector4(half, half, 0, 1),
    'gray' => Vector4(half, half, half, 1),
    _ => Vector4(1, 1, 1, 1),
  };
}
