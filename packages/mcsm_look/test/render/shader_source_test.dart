import 'package:mcsm_look/mcsm_look.dart';
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:test/test.dart';

void main() {
  // A cascade caster's vertex stage as the slicer writes it (mcsm_convert's
  // GlslTranslator.clampDepth): the runner draws its depth-only draws with
  // the slice's depth-clamp pixel shader. [formats/s2/lighting.md "The key
  // light's cascades"]
  const clamped = '''#version 460 core
layout(location = 0) in vec4 vsi0; // POSITION0(r0)
invariant gl_Position;
layout(location = 15) noperspective out float mcsmDepth;
void main() {
  gl_Position = vec4(0.0);
  mcsmDepth = gl_Position.z / gl_Position.w;
  gl_Position.z = clamp(gl_Position.z, 0.0, gl_Position.w);
}
''';

  test('a depth-clamped vertex stage is marked for the per-pixel clamp', () {
    final s = ShaderRecord(shaderRecordFromSource(clamped, 'vertex'), null);
    expect(s.depthClamp, isTrue);
  });

  test('other vertex stages are not', () {
    final plain = clamped
        .replaceAll(RegExp(r'.*mcsmDepth.*\n'), '')
        .replaceAll(RegExp(r'.*clamp\(gl_Position.*\n'), '');
    final s = ShaderRecord(shaderRecordFromSource(plain, 'vertex'), null);
    expect(s.depthClamp, isFalse);
  });

  test("an own block's rows come from its members' std140 layout", () {
    final r = shaderRecordFromSource('''
uniform BufferMipLevel {
  ivec4 rect;
  vec4 size;
} level;
uniform BufferOdd {
  vec3 a;
  float b;
  vec2 c;
  vec4 d[2];
} odd;
''', 'compute');
    final blocks = {
      for (final b in r['blocks']! as List) (b as Map)['name']: b['rows'],
    };
    expect(blocks['BufferMipLevel'], 2);
    expect(blocks['BufferOdd'], 4);
  });

  test("S1's blocks: the instance name on the next line, matrices by "
      'column, precision qualifiers', () {
    final r = shaderRecordFromSource('''
uniform FrameInfo {
  mat4 camera_transform;
  vec3 camera_position;
  float depth_bias;
  vec4 depth_offset;
}
frame_info;
uniform MaterialParams {
  highp vec4 mode;
  highp vec4 lm;
}
material_params;
''', 'vertex');
    final blocks = {
      for (final b in r['blocks']! as List) (b as Map)['name']: b['rows'],
    };
    expect(blocks['FrameInfo'], 6);
    expect(blocks['MaterialParams'], 2);
  });

  test('reads the specialization constants of a form', () {
    final r = ShaderRecord(
      shaderRecordFromSource('''
layout(constant_id = 1) const float SHADING = 0.0; // values 0 1 2 3 4
layout(constant_id = 0) const float ENV_KEY_LIGHT = 0.0;
''', 'pixel'),
      null,
    );
    expect(r.constants.map((c) => '${c.name} ${c.id} ${c.values}'), [
      'SHADING 1 [0, 1, 2, 3, 4]',
      'ENV_KEY_LIGHT 0 [0, 1]',
    ]);
    expect(r.constantsDefined, isFalse);
  });
}
