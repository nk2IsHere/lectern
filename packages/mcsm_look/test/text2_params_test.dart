import 'dart:math' as math;

import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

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

/// `TextGetExtents`: the laid-out box R+0xc4..0xd0 ×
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

  test('Shrink To Fit: S2 shrinks the glyphs 0.05 a step to one page', () {
    // "ab ab ab" is 296 wide at scale 1 (8 advances of 37), over 200.
    final keys = {
      'Text Width': 2.0,
      'Text Max Lines To Display': 1,
      'Text Shrink To Fit': true,
    };
    final p = params(keys);
    final font = _font();
    final s1 = p.layout('ab ab ab', font);
    final s2 = p.layout('ab ab ab', font, minecraft2: true);
    expect(s1.lines.length, 1);
    expect(s1.pageCount, greaterThan(1));
    expect(s2.pageCount, 1);
    // The widest scale at which 8 advances fit in 200: 0.65 (192.4).
    final right = s2.quads.map((q) => q.corners[4]).reduce(math.max);
    expect(right, lessThan(200));
    // Without Max Lines To Display the text is one page: no shrink.
    final unpaged = params({...keys, 'Text Max Lines To Display': 0});
    expect(unpaged.layout('ab ab ab', font, minecraft2: true).lines.length, 2);
    expect(
      params({
        ...keys,
        'Text Shrink To Fit': false,
      }).layout('ab ab ab', font, minecraft2: true).pageCount,
      greaterThan(1),
    );
  });

  test('the anchor: Text Offset, snapped to the Extents box by alignment', () {
    final offset = Vector3(1, 2, 3);
    Vector3 at(int align) =>
        params({
          'Text Alignment Vertical': {'mVal': align},
          'Extents Min': [0, -1, 0],
          'Extents Max': [0, 3, 0],
        }).anchorOffset(
          (k) => switch (k) {
            'Text Offset' => offset,
            'Extents Min' => [0, -1, 0],
            'Extents Max' => [0, 3, 0],
            _ => null,
          },
        );
    expect(at(0).y, 2, reason: 'no alignment: the offset alone');
    expect(at(1).y, 2 + 1 + 2, reason: 'top: the middle plus half');
    expect(at(2).y, 2 + 1, reason: 'middle');
    expect(at(3).y, 2 + 1 - 2, reason: 'bottom: the middle less half');
    expect(offset, Vector3(1, 2, 3), reason: "the key's vector unchanged");
  });
}
