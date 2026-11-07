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

  test('no fog step is no surface', () {
    expect(generateSurface(shader('  $tex3\n')), isNull);
  });
}
