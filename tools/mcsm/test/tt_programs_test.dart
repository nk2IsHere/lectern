// S1's programs in the effect form (the renderer merge's M1a): the emitted
// text with its includes inlined, conditionals resolved but the backend's,
// textures paired with samplers, indexed vertex inputs and the instance
// attributes from a block.
import 'dart:io';

import 'package:mcsm_tool/src/cook/look_programs.dart';
import 'package:test/test.dart';

void main() {
  test('an emitted vertex stage in the effect form', () {
    final dir = Directory.systemTemp.createTempSync('s1_programs');
    addTearDown(() => dir.deleteSync(recursive: true));
    File('${dir.path}/body.glsl').writeAsStringSync('''
#ifndef BODY_GLSL_
#define BODY_GLSL_
in vec3 position;
in vec4 color;
in vec4 model_transform_0;
in vec4 instance_color;
uniform VertexKeepAlive { vec4 keep_alive; }
vertex_keep_alive;
#ifdef FLUTTER_SCENE_MORPH_TARGETS
uniform Morph { vec4 m; } morph;
#endif
#if defined(IMPELLER_TARGET_METAL)
float backend = 1.0;
#else
float backend = 0.0;
#endif
void main() {
  vertex.color = color * instance_color;
  gl_Position = vec4(position, 1.0) + vertex_keep_alive.keep_alive.x * model_transform_0;
}
#endif
''');
    final out = ttProgram(
      vertex: true,
      '''
uniform sampler2D diffuse_map;
#include <body.glsl>
#include <body.glsl>
vec4 f() { return texture(diffuse_map, vec2(0.0)); }
''',
      includeDirs: [dir.path],
    );
    expect(out, contains('uniform texture2D diffuse_map;'));
    expect(out, contains('#define diffuse_map_S s0'));
    expect(out, contains('texture(sampler2D(diffuse_map, diffuse_map_S),'));
    expect(out, contains('layout(location = 0) in vec3 vsi0_POSITION0;'));
    expect(out, contains('layout(location = 1) in vec4 vsi1_COLOR0;'));
    expect(out, contains('  position = vsi0_POSITION0;'));
    expect(out, contains('vertex.color = color * instance_color;'));
    expect(out, contains('uniform S1Object {'));
    expect(out, contains('#define instance_color s1_object.instance_color'));
    expect(out, isNot(contains('in vec4 model_transform_0;')));
    expect(out, isNot(contains('KeepAlive')));
    expect(
      out,
      contains('(gl_VertexIndex < 0 ? 1.0 : 0.0) * model_transform_0'),
    );
    expect(out, isNot(contains('Morph')));
    expect(out, contains('#if defined(IMPELLER_TARGET_METAL)'));
    expect(out, contains('float backend = 0.0;'));
    expect('void main()'.allMatches(out).length, 1, reason: 'inlined once');
  });
}
