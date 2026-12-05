import 'package:mcsm_tool/src/cook/glsl_flatten.dart';
import 'package:test/test.dart';

void main() {
  test('resolves the conditionals over the defines before them', () {
    const text = '''
#version 460 core
#define TANGENT 1
#define UV1 0
#define MESH_LIBRARY
#if TANGENT + UV1 == 1
in vec4 a;
#elif TANGENT
in vec4 b;
#else
in vec4 c;
#endif
#ifdef MESH_LIBRARY
#include "bodies/x.glsl"
#endif
#ifndef MESH_LIBRARY
in vec4 d;
#endif
#if !UV1 && (TANGENT || MISSING)
in vec4 e;
#endif
''';
    final out = flattenGlsl(
      text,
      (p) => p == 'bodies/x.glsl' ? 'in vec4 x;' : '',
    );
    expect(out, contains('in vec4 a;'));
    expect(out, isNot(contains('in vec4 b;')));
    expect(out, isNot(contains('in vec4 c;')));
    expect(out, contains('in vec4 x;'));
    expect(out, isNot(contains('in vec4 d;')));
    expect(out, contains('in vec4 e;'));
    expect(out, isNot(contains('#if')));
    expect(out, startsWith('#version 460 core\n'));
  });

  test('refuses a condition on a macro that is not a number', () {
    expect(
      () => flattenGlsl('#define A x\n#if A\n#endif\n', (_) => ''),
      throwsFormatException,
    );
  });
}
