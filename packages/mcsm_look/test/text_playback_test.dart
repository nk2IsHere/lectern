import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

/// Every glyph 20 wide, advance 20 (space too, drawn as no quad).
TextFont _font() => TextFont(
  height: 40,
  base: 32,
  pageWidth: 512,
  pageHeight: 512,
  glyphs: {
    for (final cp in [0, ...' abcdefghijklmnopqrstuvwxyz'.runes])
      cp: FontGlyph(
        page: 0,
        left: 0,
        right: 0.1,
        top: 0,
        bottom: 0.1,
        xOffset: 0,
        yOffset: 0,
        width: 20,
        height: 30,
        advance: 20,
      ),
  },
);

TextLayoutStyle _style() => TextLayoutStyle(
  color: Vector4(1, 1, 1, 1),
  shadowColor: Vector4(0, 0, 0, 1),
  shadowHeight: 3,
);

/// REPORT-text2-render §6.4: Percent To Display, the linked line, pages and
/// the quads a page shows (0x6d1e20, 0x9bc830, 0x6d45ef–0x6d46db).
void main() {
  test('the playback fraction: Percent To Display, then the line', () {
    expect(textPlayback(1, null), 1);
    expect(textPlayback(1, 0.25), 0.25);
    // Below 1 the percent wins (plus 1e-6, saturated) and the line is unread.
    expect(textPlayback(0.5, 0.1), closeTo(0.500001, 1e-7));
    expect(textPlayback(-2, 0.1), 0);
  });

  test('pages of Max Lines, with cumulative element counts', () {
    // Width 100 px: "abcd" then the space reaches 100 and breaks; the
    // break's space is dropped, so it isn't counted.
    final l = layoutText(
      'abcd efgh ijkl mn',
      _font(),
      _style(),
      width: 100,
      maxLines: 2,
    );
    expect(l.pageQuads, [0, 8, 14]);
    expect(l.lines.length, 2);
    expect(l.page, 0);
    final p1 = layoutText(
      'abcd efgh ijkl mn',
      _font(),
      _style(),
      width: 100,
      maxLines: 2,
      page: 1,
    );
    expect(p1.page, 1);
    expect(p1.lines.length, 2);
    // Page 1's quads carry their place in the whole text, shadows too.
    expect(p1.quads.map((q) => q.index).toSet(), {8, 9, 10, 11, 12, 13});
    expect(p1.quads.where((q) => q.shadow).length, 6);
  });

  test('the page: the last one whose start is at most p, if linked', () {
    const q = [0, 8, 14];
    expect(textPage(q, 0.9, linked: false), 0);
    expect(textPage(q, 0, linked: true), 0);
    expect(textPage(q, 0.57, linked: true), 0);
    expect(textPage(q, 0.58, linked: true), 1);
    expect(textPage(q, 1, linked: true), 1);
  });

  test('the quads drawn: trunc((p − a)/(b − a) · speed · n), capped', () {
    final l = layoutText('i killed you', _font(), _style());
    // 12 characters, spaces counted, one page.
    expect(l.pageQuads, [0, 12]);
    // Speed 2: the page is done at half the line.
    expect(textQuadLimit(l, 0, 2), 0);
    expect(textQuadLimit(l, 0.04, 2), 0);
    expect(textQuadLimit(l, 0.05, 2), 1);
    expect(textQuadLimit(l, 0.3, 2), 7);
    expect(textQuadLimit(l, 0.5, 2), 12);
    expect(textQuadLimit(l, 0.9, 2), 12);
    expect(textQuadLimit(l, 1, 2), 12);
    // The glyph quads carry their character's place: "i" 0, "k" 2.
    expect(l.quads.where((q) => !q.shadow).map((q) => q.index).toList(), [
      0,
      2,
      3,
      4,
      5,
      6,
      7,
      9,
      10,
      11,
    ]);
    // Empty text: nothing (0/0 is NaN in the exe's float maths).
    final e = layoutText('', _font(), _style());
    expect(textQuadLimit(e, 0.5, 2), 0);
  });
}
