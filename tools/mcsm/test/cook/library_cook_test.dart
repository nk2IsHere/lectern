import 'dart:io';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_tool/src/cook/library_cook.dart';
import 'package:mcsm_tool/src/cook/library_mesh.dart';
import 'package:test/test.dart';

const _surface = '''
uniform Material_aaaa {
  float alpha;
  vec3 tint;
  vec2 scroll;
  float fade;
};
uniform sampler2D diffuse;
void surface_aaaa(in SurfaceIn s, inout SurfaceOut o) {
  o.albedo = texture(diffuse, s.uv0 + scroll).xyz * tint;
  o.alpha = clamp((1.0 - s.vertexData.w) * fade, 0.0, 1.0) * alpha;
}
vec4 uv_aaaa(vec2 inTexcoord0, vec2 inTexcoord1, vec2 inTexcoord2, vec4 inColor) {
  return vec4(inTexcoord0 + scroll, 0.0, 0.0);
}
vec4 uv1_aaaa(vec2 inTexcoord0, vec2 inTexcoord1, vec2 inTexcoord2, vec4 inColor) {
  return inColor;
}
''';

void main() {
  depthLibrary();
  test('writes the forms with the interface that their draws bind', () {
    final surface = LibraryFile.parse('aaaa', _surface);
    final form = {
      for (final s in libraryStatics) s: 0,
      'ENV_LIGHTING': 1,
      'SURFACE': 1,
      'COLOR': 1,
      'DATA': 1,
    };
    final dir = Directory.systemTemp.createTempSync('library_cook');
    addTearDown(() => dir.deleteSync(recursive: true));
    final program = LibraryProgram(
      form,
      const ['aaaa|none'],
      [LibraryEntry(surface, null)],
    );
    writeLibraryPrograms([program], sceneEffectsDir(), dir);
    for (final suffix in const ['', '.pulled']) {
      final name = '${dir.path}/${program.name}$suffix';
      final pixel = shaderRecordFromSource(
        File('$name.frag').readAsStringSync(),
        'pixel',
      );
      final vertex = shaderRecordFromSource(
        File('$name.vert').readAsStringSync(),
        'vertex',
      );
      if (suffix.isEmpty) {
        // The surface's block is three rows, which an unpulled draw binds.
        final main = (pixel['blocks'] as List).cast<Map>().firstWhere(
          (b) => b['name'] == 'BufferMaterialMain',
        );
        expect(main['rows'], 3);
        expect(
          (vertex['attributes'] as List).cast<Map>().map(
            (a) => '${a['semantic']}${a['index']}',
          ),
          contains('COLOR0'),
        );
      }
    }
  });
}

const _vertex = '''
uniform Material_bbbb {
  vec3 offset;
};
vec3 vertex_bbbb(vec4 inPosition, vec3 inNormal, vec4 inColor) {
  return inPosition.xyz + offset * inColor.x + inNormal * Scene.sMaterialSceneTime;
}
''';

void depthLibrary() {
  test('writes the depth library forms with the inputs that their draws '
      'bind', () {
    final vertex = LibraryFile.parse('bbbb', _vertex);
    final dir = Directory.systemTemp.createTempSync('depth_library');
    addTearDown(() => dir.deleteSync(recursive: true));
    final programs = [
      for (final (effect, alpha) in const [
        ('depth/shadow', 0),
        ('depth/gbuffer', 1),
        ('depth/prez', 1),
      ])
        LibraryProgram(
          {'COLOR': 1, 'ALPHA': alpha, 'OUTPUT_DEPTH': 0},
          const ['standard|bbbb'],
          [LibraryEntry(null, vertex)],
          effect: effect,
        ),
    ];
    writeDepthLibraryPrograms(programs, sceneEffectsDir(), dir);
    for (final p in programs) {
      final vertexRecord = shaderRecordFromSource(
        File('${dir.path}/${p.name}.vert').readAsStringSync(),
        'vertex',
      );
      final inputs = (vertexRecord['attributes'] as List).cast<Map>().map(
        (a) => '${a['semantic']}${a['index']}',
      );
      expect(inputs, containsAll(['POSITION0', 'NORMAL0', 'COLOR0']));
      if (p.form['ALPHA'] == 1) expect(inputs, contains('TEXCOORD0'));
      final blocks = (vertexRecord['blocks'] as List).cast<Map>();
      // The block is one row, which an unpulled draw binds, and the
      // standard block holds the entry.
      expect(
        blocks.firstWhere((b) => b['name'] == 'BufferMaterialMain')['rows'],
        1,
      );
      expect(blocks.map((b) => b['name']), contains('BufferMaterialBase'));
      expect(
        File('${dir.path}/${p.name}.pulled.vert').existsSync(),
        p.effect != 'depth/prez',
      );
    }
  });
}
