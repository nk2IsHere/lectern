import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';

/// Every glyph 29 × 48 at (4, 18), advance 37 (as text_layout_test).
TextFont _font() => TextFont(
  height: 74,
  base: 65,
  pageWidth: 512,
  pageHeight: 512,
  glyphs: {
    for (final cp in [0, ...'ab '.runes])
      cp: const FontGlyph(
        page: 0,
        left: 0,
        right: 0.1,
        top: 0,
        bottom: 0.1,
        xOffset: 4,
        yOffset: 18,
        width: 29,
        height: 48,
        advance: 37,
      ),
  },
);

/// `TextGetExtents` (0x732f00 → 0x6d2670): the laid-out box R+0xc4..0xd0 ×
/// (Non-Proportional · Text Scale), / Pixels Per World Unit for WorldXYZ.
void main() {
  Text2Params params(Map<String, Object?> keys) =>
      Text2Params.read((k) => keys[k]);

  test('the keys as the setters store them', () {
    final p = params({
      'Text Font': {'file': 'f.font'},
      'Text Width': 3.0,
      'Text Max Lines To Display': 2,
      'Text Alignment Horizontal': {'mVal': 2},
      'Text Min Width': 1.5,
      'Text Orientation': {'mVal': 2},
    });
    expect(p.fontFile, 'f.font');
    expect(p.width, 300);
    expect(p.maxLines, 2);
    expect(p.hAlign, 2);
    expect(p.vAlign, 2);
    expect(p.minWidth, 150);
    expect(p.orientation, 2);
  });

  test('extents: the layout box, scaled; WorldXYZ over PPWU', () {
    final font = _font();
    final screen = params({
      'Text Scale': 2.0,
      'Text Scale Non-Proportional': [1.5, 1.0, 1.0],
    });
    final l = screen.layout('ab', font);
    final e = screen.extents(l);
    expect(e.minX, l.boxMinX * 3);
    expect(e.maxX, l.boxMaxX * 3);
    expect(e.minY, l.boxMinY * 2);
    expect(e.maxY, l.boxMaxY * 2);
    expect(e.maxX, greaterThan(e.minX));
    final world = params({
      'Text Orientation': {'mVal': 2},
      'Text Pixels Per World Unit': 50.0,
    });
    final w = world.extents(world.layout('ab', font));
    expect(w.maxX, closeTo(l.boxMaxX / 50, 1e-6));
  });

  test('extents with a background: grown to Min Width and extruded', () {
    final p = params({
      'Text Background': true,
      'Text Min Width': 10.0, // 1000 px
      'Text Extrude X': 4.0,
      'Text Extrude Y': 3.0,
      'Text Alignment Horizontal': {'mVal': 1},
    });
    final e = p.extents(p.layout('ab', _font()));
    expect(e.maxX, 1000 + 4);
  });
}
