import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

/// A Unifont_74-like font: every glyph 29 × 48 at offset (4, 18), advance
/// 37, on a 512² page; 'X' missing (falls back to glyph 0).
TextFont _font() {
  final glyphs = <int, FontGlyph>{};
  for (final cp in [0, ...' !.ABDEGKLOSTUabeilnorty'.runes]) {
    glyphs[cp] = FontGlyph(
      page: cp == 0x4f ? 1 : 0,
      left: 0.25,
      right: 0.3,
      top: 0.5,
      bottom: 0.6,
      xOffset: 4,
      yOffset: 18,
      width: 29,
      height: 48,
      advance: 37,
    );
  }
  return TextFont(
    height: 74,
    base: 65,
    pageWidth: 512,
    pageHeight: 512,
    glyphs: glyphs,
  );
}

final _white = Vector4(1, 1, 1, 1);
final _shadow = Vector4(0, 0, 0, 0.6);

TextLayoutStyle _style({double shadow = 0}) =>
    TextLayoutStyle(color: _white, shadowColor: _shadow, shadowHeight: shadow);

/// Text2's layout (formats/telltale/visual/text.md "Text2 layout").
void main() {
  const sign =
      '^glyphScale:0.7^Gabriel Keynote!\n^glyphScale:1^^color:red^SOLD OUT';

  group('the signpost (centred, middle, shadow 7)', () {
    late TextLayout l;
    setUp(() {
      l = layoutText(
        sign,
        _font(),
        _style(shadow: 7),
        width: 600,
        hAlign: 2,
        vAlign: 2,
      );
    });

    test('two lines centred on the anchor: widths 414.4 and 296', () {
      expect(l.lines.map((w) => w.width), [
        closeTo(414.4, 1e-4),
        closeTo(296, 1e-4),
      ]);
      expect(l.lines.map((w) => w.height), [
        closeTo(51.8, 1e-4),
        closeTo(74, 1e-4),
      ]);
    });

    test('the first glyph of each line (§7)', () {
      final main = l.quads.where((q) => !q.shadow).toList();
      final g = main.first, s = main[15];
      // Line 1: x [−204.4, −184.1], y [16.7, 50.3].
      expect(g.left, closeTo(-204.4, 1e-4));
      expect(g.right, closeTo(-184.1, 1e-4));
      expect(g.bottomY, closeTo(16.7, 1e-4));
      expect(g.topY, closeTo(50.3, 1e-4));
      expect(g.color, _white);
      // Line 2 ("S"): x [−144, −115], y [−54.9, −6.9], red.
      expect(s.left, closeTo(-144, 1e-4));
      expect(s.right, closeTo(-115, 1e-4));
      expect(s.bottomY, closeTo(-54.9, 1e-4));
      expect(s.topY, closeTo(-6.9, 1e-4));
      expect(s.color, Vector4(1, 0, 0, 1));
    });

    test('spaces advance without a quad; every glyph has a shadow at '
        '(+7, −7), all shadows before the glyphs', () {
      final main = l.quads.where((q) => !q.shadow).toList();
      final shadows = l.quads.where((q) => q.shadow).toList();
      // "Gabriel Keynote!" (15 inked) + "SOLD OUT" (7 inked).
      expect(main, hasLength(22));
      expect(shadows, hasLength(22));
      expect(l.quads.take(22).every((q) => q.shadow), isTrue);
      expect(shadows.first.left - main.first.left, closeTo(7, 1e-9));
      expect(shadows.first.topY - main.first.topY, closeTo(-7, 1e-9));
      expect(shadows.first.color, _shadow);
    });

    test('UVs carry half a texel; pages come from the glyph', () {
      final g = l.quads.firstWhere((q) => !q.shadow);
      expect(g.u0, closeTo(0.25 + 0.5 / 512, 1e-12));
      expect(g.v0, closeTo(0.5 + 0.5 / 512, 1e-12));
      expect(g.u1, closeTo(0.3 + 0.5 / 512, 1e-12));
      expect(g.v1, closeTo(0.6 + 0.5 / 512, 1e-12));
      expect(
        l.quads.where((q) => !q.shadow && q.page == 1),
        hasLength(2), // the two 'O's of SOLD OUT
      );
    });
  });

  test('left/top: the block hangs below the anchor from x = 0', () {
    final l = layoutText('AB', _font(), _style(), hAlign: 1, vAlign: 1);
    final q = l.quads.first;
    expect(q.left, closeTo(4, 1e-9));
    expect(q.topY, closeTo(-18, 1e-9)); // line top at 0, cell 74 tall
    expect(l.quads[1].left, closeTo(41, 1e-9));
  });

  test('right/bottom: the line ends at the anchor, the block sits above', () {
    final l = layoutText('AB', _font(), _style(), hAlign: 3, vAlign: 3);
    expect(l.lines.single.width, 74);
    expect(l.quads.first.left, closeTo(-74 + 4, 1e-9));
    expect(l.quads.first.topY, closeTo(74 - 18, 1e-9));
  });

  test('wrap: a word that would reach the width starts a new line; the '
      'leading space is skipped', () {
    // "AB AB" = 185 px; W = 150 (Text Width 1.5).
    final l = layoutText('AB AB', _font(), _style(), width: 150, hAlign: 1);
    expect(l.lines.map((w) => w.width), [111, 74]);
  });

  test('centred lines trim trailing whitespace', () {
    final l = layoutText('AB ', _font(), _style(), hAlign: 2);
    expect(l.lines.single.width, 74);
    final left = layoutText('AB ', _font(), _style(), hAlign: 1);
    expect(left.lines.single.width, 111);
  });

  test(
    'markup: ^^ resets the style, \\ escapes, a missing glyph is glyph 0',
    () {
      final l = layoutText(
        r'^color:#ff0000^A^^B\^X',
        _font(),
        _style(),
        hAlign: 1,
      );
      expect(l.quads.map((q) => q.color), [
        Vector4(1, 0, 0, 1),
        _white,
        _white, // '^' (missing → glyph 0)
        _white, // 'X' (missing → glyph 0)
      ]);
    },
  );

  test('skew leans the top edge right and the bottom edge left', () {
    final l = layoutText(
      'A',
      _font(),
      TextLayoutStyle(color: _white, shadowColor: _shadow, skew: 2),
      hAlign: 1,
    );
    final q = l.quads.single;
    expect(q.corners[0], closeTo(4 + 2, 1e-9)); // top-left x
    expect(q.corners[2], closeTo(4 - 2, 1e-9)); // bottom-left x
  });

  // The box extents (start at the anchor; per line maxY before, minY after
  // the line's drop; per element its x span) and the chamfered box (12
  // vertices, 14 triangles).
  group('the Text Background box', () {
    test('extents: advance-based, containing the anchor', () {
      // 'AB' centred, bottom-aligned: two advances of 37, one line of 74.
      final l = layoutText('AB', _font(), _style(), hAlign: 2, vAlign: 3);
      expect((l.boxMinX, l.boxMaxX), (-37.0, 37.0));
      expect((l.boxMinY, l.boxMaxY), (0.0, 74.0));
    });

    test('Min Width / Height grow by alignment; extrude chamfers', () {
      final l = layoutText('AB', _font(), _style(), hAlign: 2, vAlign: 3);
      final b = textBackgroundBox(
        l,
        minWidth: 200,
        minHeight: 0,
        extrudeX: 5,
        extrudeY: 3,
        hAlign: 2,
        vAlign: 3,
      );
      // Centred: ±100; y unchanged [0, 74].
      expect(b.vertices.sublist(0, 4), [-105.0, 74.0, -105.0, 0.0]);
      expect(b.vertices.sublist(4, 8), [-100.0, 77.0, -100.0, 74.0]);
      expect(b.vertices.sublist(20, 24), [105.0, 74.0, 105.0, 0.0]);
      expect(b.indices, hasLength(42));
      expect(b.indices.take(6), [0, 1, 3, 3, 1, 4]);
    });

    test('Max Lines keeps the first lines', () {
      final l = layoutText(
        'AB\nAB\nAB',
        _font(),
        _style(),
        hAlign: 2,
        vAlign: 3,
        maxLines: 2,
      );
      expect(l.lines, hasLength(2));
    });
  });

  // An image element (formats/telltale/visual/text.md "Inline images") is
  // texture size × Image Scale, sits at the baseline +
  // dy × scale, takes room like a glyph and stays out of the line metrics.
  test('an inline image: its own quad, sized, offset, advancing', () {
    final l = layoutText(
      'AB^imageScale:0.5^<icon.d3dtx:-20> AB',
      _font(),
      _style(),
      hAlign: 1,
      vAlign: 1,
      imageSize: (t) => t == 'icon.d3dtx' ? (64.0, 80.0) : null,
    );
    final img = l.quads.where((q) => q.image != null).single;
    expect(img.image, 'icon.d3dtx');
    expect(img.page, -1);
    // x after "AB" (2 × 37); width 64 × 0.5.
    expect(img.left, 74);
    expect(img.right, 106);
    expect(img.topY - img.bottomY, 40);
    // The line (top 0, height 74, descent 9): baseline at −65; dy −20 × 0.5.
    expect(img.bottomY, closeTo(-65 - 10, 1e-9));
    // The next word starts after the image and the space.
    final glyphs = l.quads.where((q) => q.image == null).toList();
    expect(glyphs[2].left, 106 + 37 + 4);
    expect(l.lines.single.height, 74);
  });

  test('an image with no known size takes no room and draws nothing', () {
    final l = layoutText('A<missing.d3dtx:0>B', _font(), _style());
    expect(l.quads.where((q) => q.image != null), isEmpty);
    expect(l.quads[1].left - l.quads[0].left, 37);
  });
  test('^font:…^ lays its glyphs out in the named font and its pages; an '
      'unknown name keeps the text\'s own font; ^font^ resets it', () {
    // A larger font: height 100, base 80, advance 50, its own page 0.
    final big = TextFont(
      height: 100,
      base: 80,
      pageWidth: 512,
      pageHeight: 512,
      glyphs: {
        for (final cp in [0, ...'AB'.runes])
          cp: const FontGlyph(
            page: 0,
            left: 0,
            right: 0.1,
            top: 0,
            bottom: 0.1,
            xOffset: 0,
            yOffset: 10,
            width: 40,
            height: 70,
            advance: 50,
          ),
      },
    );
    TextFont? fontOf(String file) => file == 'Big.font' ? big : null;
    final l = layoutText(
      '^font:Big^AB^font:Missing.font^A^font^B',
      _font(),
      _style(),
      fontOf: fontOf,
    );
    expect(
      [for (final q in l.quads) q.font],
      ['Big.font', 'Big.font', null, null],
    );
    // Advances 50 + 50 in Big, then 37 + 37 in the text's font.
    expect(l.lines.single.width, closeTo(174, 1e-4));
    // The line is as tall as the taller font's glyphs make it.
    expect(l.lines.single.height, greaterThanOrEqualTo(100));
    // Without a resolver the tag changes nothing.
    final plain = layoutText('^font:Big^AB', _font(), _style());
    expect(plain.quads.map((q) => q.font), [null, null]);
    expect(plain.lines.single.width, closeTo(74, 1e-4));
  });
}
