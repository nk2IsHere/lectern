import 'package:mcsm_tool/src/cook/library_mesh.dart';
import 'package:test/test.dart';

const _surface = '''
uniform Material_aaaa {
  float alpha;
  vec3 tint;
  vec2 scroll;
  float glow;
};
uniform sampler2D diffuse;
uniform sampler2D mask;
vec4 pre0_aaaa;
void values_aaaa() {
  pre0_aaaa = vec4(glow);
}
void surface_aaaa(in SurfaceIn s, inout SurfaceOut o) {
  values_aaaa();
  o.albedo = texture(diffuse, s.uv0 + scroll).xyz * tint;
  o.alpha = texture(mask, s.uv1).w * alpha;
}
vec4 uv_aaaa(vec2 inTexcoord0, vec2 inTexcoord1, vec2 inTexcoord2, vec4 inColor) {
  return vec4(inTexcoord1, inTexcoord0 * alpha);
}
''';

const _vertex = '''
uniform Material_bbbb {
  vec3 offset;
};
vec3 vertex_bbbb(vec4 inPosition, vec3 inNormal, vec4 inColor) {
  return inPosition.xyz + offset * inColor.x;
}
''';

void main() {
  test('lays out a block as std140', () {
    final f = LibraryFile.parse('aaaa', _surface);
    expect(f.members.map((m) => m.$2), ['alpha', 'tint', 'scroll', 'glow']);
    // tint aligns to a row, glow fills the row's last word after scroll.
    expect(f.offsets, [0, 4, 8, 10]);
    expect(f.rows, 3);
    expect(f.samplers, ['diffuse', 'mask']);
  });

  test('reads members from the block and samplers from the inputs', () {
    final f = LibraryFile.parse('aaaa', _surface);
    final s = f.text({'surface'});
    expect(s, contains('libraryTexture(0, s.uv0 + Material_aaaa.scroll)'));
    expect(s, contains('libraryTexture(1, s.uv1).w * Material_aaaa.alpha'));
    // A field of the surface's output keeps its name.
    expect(s, contains('o.alpha = '));
    expect(s, isNot(contains('uv_aaaa')));
    expect(
      f.loader(),
      contains(
        'Material_aaaa.glow = uintBitsToFloat('
        'libraryRow(base + 2u).z);',
      ),
    );
  });

  test('dispatches on the entry', () {
    final surface = LibraryFile.parse('aaaa', _surface);
    final vertex = LibraryFile.parse('bbbb', _vertex);
    final entries = [
      LibraryEntry(surface, null),
      LibraryEntry(surface, vertex),
    ];
    final pixel = libraryText(entries, pixel: true);
    expect(
      pixel,
      contains(
        'case 1u: load_aaaa(libraryBase); '
        'surface_aaaa(s, o); return;',
      ),
    );
    expect(pixel, contains('uniform sampler s12;'));
    expect(pixel, isNot(contains('vertex_bbbb')));
    final vert = libraryText(entries, pixel: false);
    // The vertex function's block follows the surface's three rows.
    expect(
      vert,
      contains(
        'case 1u: load_bbbb(libraryBase + 3u); '
        'return vertex_bbbb(inPosition, inNormal, inColor);',
      ),
    );
    expect(vert, contains('return uv_aaaa('));
    expect(vert, isNot(contains('surface_aaaa')));
  });

  test('sets a sheen\'s colour where the form has LIBRARY_LOBE', () {
    final f = LibraryFile.parse(
      'dddd',
      'uniform sampler2D map;\n'
          'void surface_dddd(in SurfaceIn s, inout SurfaceOut o) {\n'
          '  o.albedo = texture(map, s.uv0).xyz;\n'
          '#ifdef LOBE_POWER\n'
          '  o.specular = texture(map, s.uv0).xxx * 0.5;\n'
          '#endif\n'
          '}\n',
    );
    expect(
      f.text({'surface'}),
      contains(
        '  if (LIBRARY_LOBE) {\n'
        '  o.specular = libraryTexture(0, s.uv0).xxx * 0.5;\n'
        '  }\n',
      ),
    );
    expect(f.text({'surface'}), isNot(contains('#ifdef')));
  });

  test('refuses a sampler read other than by texture', () {
    expect(
      () => LibraryFile.parse(
        'cccc',
        'uniform sampler2D map;\n'
            'void surface_cccc(in SurfaceIn s, inout SurfaceOut o) {\n'
            '  o.alpha = textureLod(map, s.uv0, 0.0).w;\n'
            '}\n',
      ),
      throwsFormatException,
    );
  });
}
