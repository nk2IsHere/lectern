import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:test/test.dart';

/// A translated Mesh shader around [body]: the declarations the generator
/// reads, with r9 as light the framework fed from the Enlighten map.
String shader(String body, {String head = ''}) =>
    '''
uniform BufferCamera { uvec4 data[9]; } cb0;
uniform BufferObject { uvec4 data[9]; } cb2;
uniform BufferMaterialBase { uvec4 data[2]; } cb3;
uniform BufferMaterialMain { uvec4 data[2]; } cb4;
uniform BufferLightEnv { uvec4 data[7]; } cb5;
layout(location = 0) in vec4 psi0; // TEXCOORD0(r0)
layout(location = 6) in vec4 psi6; // TEXCOORD5(r6)
layout(location = 7) in vec4 psi7; // TEXCOORD6(r7)
$head
void shaderMain() {
  r9.xyz = floatBitsToUint((texture(sampler2DArray(Sampler_sEnlightenMap, s4), uintBitsToFloat(v0.xyz))).xyz);
$body
  return;
}
void main() {
}
''';

const tex3 =
    'r1.xyz = floatBitsToUint((texture(sampler2D(Sampler_sMaterialInput3, s0), uintBitsToFloat(v0.xy))).xyz);';
const tint =
    'r1.xyz = floatBitsToUint((uintBitsToFloat(r1.xyz) * uintBitsToFloat(cb2.data[8].xyz)));';
const fog =
    'r0.xyz = floatBitsToUint((uintBitsToFloat(r0.xyz) + (-uintBitsToFloat(cb5.data[5].xyz))));';

void main() {
  test('light times albedo plus emissive', () {
    final s = generateSurface(
      shader('''
  $tex3
  $tint
  r0.xyz = floatBitsToUint(fma(uintBitsToFloat(r9.xyz), uintBitsToFloat(r1.xyz), uintBitsToFloat(cb4.data[1].xyz)));
  $fog
'''),
    )!;
    expect(s, contains('o.albedo = TEX(3), s.uv0).xyz;'));
    expect(s, contains('o.emissive = MATERIAL_MAIN(1).xyz;'));
    expect(s, isNot(contains('SURFACE_UNLIT')));
  });

  test('fog fused into the combine leaves no emissive', () {
    final s = generateSurface(
      shader('''
  $tex3
  $tint
  r0.xyz = floatBitsToUint(fma(uintBitsToFloat(r9.xyz), uintBitsToFloat(r1.xyz), (-uintBitsToFloat(cb5.data[5].xyz))));
'''),
    )!;
    expect(s, contains('o.albedo = TEX(3), s.uv0).xyz;'));
    expect(s, isNot(contains('o.emissive')));
  });

  test('a colour without light is unlit', () {
    final s = generateSurface(
      shader('''
  r0.xyz = floatBitsToUint((texture(sampler2D(Sampler_sMaterialInput0, s0), uintBitsToFloat(v0.xy))).xyz);
  r0.xyz = floatBitsToUint((uintBitsToFloat(r0.xyz) * uintBitsToFloat(cb4.data[0].yyy)));
  $fog
'''),
    )!;
    expect(s, contains('#define SURFACE_UNLIT'));
    expect(
      s,
      contains('o.emissive = (TEX(0), s.uv0).xyz * MATERIAL_MAIN(0).y);'),
    );
  });

  test('an alpha test becomes a discard', () {
    final s = generateSurface(
      shader('''
  r2.w = floatBitsToUint((texture(sampler2D(Sampler_sMaterialInput3, s0), uintBitsToFloat(v0.xy))).w);
  r2.w = floatBitsToUint((uintBitsToFloat(r2.w) + (-uintBitsToFloat(cb3.data[0].x))));
  r2.w = ((0.0 >= uintBitsToFloat(r2.w)) ? 0xffffffffu : 0u);
  if (r2.w != 0u) discard;
  $tex3
  $tint
  r0.xyz = floatBitsToUint((uintBitsToFloat(r9.xyz) * uintBitsToFloat(r1.xyz)));
  $fog
'''),
    )!;
    expect(s, contains('discard;'));
    expect(s, contains('0.0 >='));
  });

  test('a framework UV that is not the sphere map is refused', () {
    final s = generateSurface(
      shader('''
  r1.xyz = floatBitsToUint((texture(sampler2D(Sampler_sMaterialInput3, s0), uintBitsToFloat(r9.xy))).xyz);
  $tint
  r0.xyz = floatBitsToUint((uintBitsToFloat(r9.xyz) * uintBitsToFloat(r1.xyz)));
  $fog
'''),
    );
    expect(s, isNull);
  });

  test('a sphere map reads the framework through a half scale', () {
    final s = generateSurface(
      shader('''
  r2.xy = floatBitsToUint(fma(uintBitsToFloat(r9.xy), vec2(0.5, 0.5), vec2(0.5, 0.5)));
  r1.xyz = floatBitsToUint((texture(sampler2D(Sampler_sMaterialInput4, s1), uintBitsToFloat(r2.xy))).xyz);
  $tint
  r0.xyz = floatBitsToUint((uintBitsToFloat(r9.xyz) * uintBitsToFloat(r1.xyz)));
  $fog
'''),
    )!;
    expect(s, contains('#define SURFACE_REFLECTS'));
    expect(s, contains('TEX(4), s.sphere).xyz'));
  });

  test('a texture the surface does not read is refused', () {
    final s = generateSurface(
      shader('''
  r5.xyz = floatBitsToUint((texture(sampler2D(Sampler_sMaterialInput1, s1), uintBitsToFloat(v0.xy))).xyz);
  r9.xyz = floatBitsToUint((uintBitsToFloat(r9.xyz) * uintBitsToFloat(r5.xyz)));
  r9.xyz = floatBitsToUint(dxSat(uintBitsToFloat(r9.xyz)));
  r5.xyz = uvec3(0u);
  $tex3
  $tint
  r0.xyz = floatBitsToUint((uintBitsToFloat(r9.xyz) * uintBitsToFloat(r1.xyz)));
  $fog
'''),
    );
    expect(s, isNull);
  });

  test('a pass shader prints its alpha test and outputs', () {
    final s = generatePassShader('''
uniform BufferMaterialBase { uvec4 data[1]; } cb0;
layout(location = 0) in vec4 psi0; // TEXCOORD0(r0)
uvec4 o0 = uvec4(0u);
void shaderMain() {
  r0.x = floatBitsToUint((texture(sampler2D(Sampler_sMaterialInput0, s0), uintBitsToFloat(v0.xy))).w);
  r0.x = floatBitsToUint((uintBitsToFloat(r0.x) + (-uintBitsToFloat(cb0.data[0].x))));
  r0.x = ((0.0 >= uintBitsToFloat(r0.x)) ? 0xffffffffu : 0u);
  if (r0.x != 0u) discard;
  o0.xyzw = v0.xyzw;
  return;
}
void main() {
}
''')!;
    expect(s, contains('discard;'));
    expect(s, contains('OUT(o0, IN_TEXCOORD0.xyzw);'));
  });

  test('a pass shader with control flow is refused', () {
    final s = generatePassShader('''
uvec4 o0 = uvec4(0u);
void shaderMain() {
  while (true) {
    break;
  }
  return;
}
void main() {
}
''');
    expect(s, isNull);
  });

  test('a vertex shader gives its UVs, keeping fused operations', () {
    final s = generateVertexUv('''
uniform BufferInstance { uvec4 data[2]; } cb0;
layout(location = 0) in vec2 vsi0; // TEXCOORD0(r0)
layout(location = 0) out vec4 vso0; // TEXCOORD0(r0)
uvec4 o0 = uvec4(0u);
void shaderMain() {
  o0.xy = floatBitsToUint(fma(uintBitsToFloat(v0.xy), uintBitsToFloat(cb0.data[1].zw), uintBitsToFloat(cb0.data[1].xy)));
  return;
}
void main() {
}
''')!;
    expect(s, contains('vec4 surfaceUv()'));
    expect(s, contains('fma('));
    expect(s, isNot(contains('SURFACE_ANIMATED')));
  });

  test('vector sin blocks, comparison masks and ceil read through', () {
    final s = generateSurface(
      shader('''
  r1.xy = floatBitsToUint(ceil(uintBitsToFloat(cb4.data[1].xy)));
  {
    vec2 ts = sin(uintBitsToFloat(r1.xy));
    r1.xy = floatBitsToUint(ts);
  }
  r2.xy = mix(uvec2(0u), uvec2(0xffffffffu), lessThan(vec2(0.0, 0.0), uintBitsToFloat(r1.xy)));
  r0.xy = (r2.xy & r1.xy);
  r0.z = cb4.data[1].z;
  $fog
'''),
    )!;
    expect(s, contains('SURFACE_UNLIT'));
    expect(s, contains('sin('));
    expect(s, contains('ceil('));
  });

  test('the drawn side reads as an input', () {
    final s = generateSurface(
      shader('''
  r0.xyz = cb4.data[1].xyz;
  $fog
  r3.x = ((v9.x != 0u) ? 0x3f800000u : 0xbf800000u);
  r3.y = floatBitsToUint((uintBitsToFloat(r3.x) * uintBitsToFloat(v6.z)));
  o0.w = r3.y;
''', head: '// v9 = uvec4(gl_FrontFacing ? 0xffffffffu : 0u);'),
    )!;
    expect(s, contains('IN_FRONT'));
  });

  test('no fog step is no surface', () {
    expect(generateSurface(shader('  $tex3\n')), isNull);
  });
}
