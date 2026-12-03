import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:test/test.dart';

// The kinds of the material census (the one shader set design, "Materials in
// glTF"), as generateSurface prints them, with records of their textures.

const diffuse = '8648fa82d1dbee1a';
const environment = '257c2a45683f7d2f';
const specular = 'd5b57775db361670';
const emissive = 'b3022ea7fd418b40';
const normal = '1e3f6b9f2550389d';

/// A compiled slot with the textures [inputs] by input and [parameters]. A
/// normal map has texture type 16.
Map<String, Object?> slot(
  Map<int, String> inputs, {
  List<Map<String, Object?>> parameters = const [],
}) => {
  'textures': [
    for (final MapEntry(:key, :value) in inputs.entries)
      {
        'key': value,
        'input': key,
        'types': [value == normal ? 16 : 1],
      },
  ],
  'parameters': parameters,
};

final interior = slot({0: normal, 1: specular, 3: diffuse, 4: environment});

String surface(String body, {String flags = ''}) =>
    '$flags\nvoid surface(SurfaceIn s, inout SurfaceOut o) {\n$body\n}\n';

/// The fields of [part] over [s], failing with the refusal.
StandardFields fields(String part, Map<String, Object?> s) {
  final fit = standardFields(part, s);
  expect(fit.refusal, isNull);
  return fit.fields!;
}

void main() {
  group('standardFields', () {
    test('the interior: base, the environment in the albedo, emissive', () {
      final f = fields(
        surface(
          '  o.albedo = (MATERIAL_BASE(0).x * TEX(4), s.sphere).xyz + '
          'TEX(3), s.uv0).xyz);\n'
          '  o.emissive = vec3(pre2.x, pre2.y, pre2.z);',
          flags: '#define SURFACE_REFLECTS',
        ),
        interior,
      );
      expect(f.lighting, 'diffuse');
      expect(f.textures, {'base': 3, 'environment': 4});
      expect(f.defines, contains('#define STANDARD_BASE_UV s.uv0'));
      expect(
        f.defines,
        contains('#define STANDARD_ENVIRONMENT_FACTOR MATERIAL_BASE(0).x'),
      );
      expect(
        f.defines,
        contains(
          '#define STANDARD_EMISSIVE_FACTOR vec3(pre2.x, pre2.y, pre2.z)',
        ),
      );
      expect(f.defines, isNot(contains('#define STANDARD_NORMALIZED')));
    });

    test('a colour factor and the environment in the emissive', () {
      final f = fields(
        surface(
          '  o.albedo = (TEX(3), s.uv0).xyz * MATERIAL_BASE(0).xyz);\n'
          '  o.emissive = (MATERIAL_MAIN(0).y * TEX(4), s.sphere).xyz + '
          'vec3(pre2.x, pre2.y, pre2.z));',
          flags: '#define SURFACE_REFLECTS',
        ),
        interior,
      );
      expect(f.defines, contains('#define STANDARD_ENVIRONMENT_EMISSIVE'));
      expect(
        f.defines,
        contains(
          '#define STANDARD_BASE_FACTOR vec3(MATERIAL_BASE(0).x, '
          'MATERIAL_BASE(0).y, MATERIAL_BASE(0).z)',
        ),
      );
    });

    test('the environment alone, with no base', () {
      final f = fields(
        surface(
          '  o.albedo = (TEX(4), s.sphere).xyz * MATERIAL_BASE(0).x);',
          flags: '#define SURFACE_REFLECTS',
        ),
        interior,
      );
      expect(f.textures, {'environment': 4});
    });

    test('an alpha test on the base alpha and a blended alpha', () {
      final f = fields(
        surface(
          '  float t0 = (clamp((TEX(3), s.uv0).w * MATERIAL_BASE(0).x), 0.0, '
          '1.0) * Object.sObjectAlpha);\n'
          '  if (0.0 >= (TEX(3), s.uv0).w * MATERIAL_BASE(0).x + -(pre4.x))) '
          'discard;\n'
          '  o.albedo = TEX(3), s.uv0).xyz;\n'
          '  o.alpha = t0;\n'
          '  o.glow = MATERIAL_MAIN(1).z;\n'
          '  o.glowAlpha = t0;',
        ),
        interior,
      );
      expect(
        f.defines,
        containsAll([
          '#define STANDARD_ALPHA_BLEND',
          '#define STANDARD_ALPHA_TEST',
          '#define STANDARD_ALPHA_BASE',
          '#define STANDARD_ALPHA_REF pre4.x',
          '#define STANDARD_OPACITY MATERIAL_BASE(0).x',
          '#define STANDARD_GLOW MATERIAL_MAIN(1).z',
          '#define STANDARD_GLOW_ALPHA',
        ]),
      );
    });

    test('a specular map, a constant colour and the gloss in its red', () {
      final f = fields(
        surface(
          '  o.albedo = TEX(3), s.uv0).xyz;\n'
          '  o.specular = (TEX(1), s.uv0).xyz * vec3(1.0, 0.5, 0.25));\n'
          '  o.gloss = clamp(TEX(1), s.uv0).x, 0.0, 1.0);',
          flags: '#define SURFACE_SPECULAR',
        ),
        interior,
      );
      expect(f.lighting, 'specular');
      expect(f.textures['specular'], 1);
      expect(
        f.defines,
        containsAll([
          '#define STANDARD_SPECULAR_FACTOR vec3(1.0, 0.5, 0.25)',
          '#define STANDARD_GLOSS STANDARD_SPECULAR(STANDARD_SPECULAR_UV).x',
        ]),
      );
    });

    test('a specular colour and a gloss of the material', () {
      final f = fields(
        surface(
          '  o.albedo = TEX(3), s.uv0).xyz;\n'
          '  o.specular = (MATERIAL_MAIN(0).yzw * 1.0);\n'
          '  o.gloss = clamp(MATERIAL_MAIN(0).x, 0.0, 1.0);',
          flags: '#define SURFACE_SPECULAR',
        ),
        interior,
      );
      expect(f.textures.containsKey('specular'), isFalse);
      expect(f.defines, contains('#define STANDARD_GLOSS MATERIAL_MAIN(0).x'));
    });

    test('a scaled normal map', () {
      final f = fields(
        '#define SURFACE_NORMAL\n'
        'vec3 surfaceNormal(SurfaceIn s) {\n'
        '  float t0 = (TEX(0), s.uv0).y * 2.0 + -(1.0));\n'
        '  float t1 = ((TEX(0), s.uv0).z * 2.0 + -(1.0)) * MATERIAL_MAIN(0).x);\n'
        '  float t2 = ((TEX(0), s.uv0).w * 2.0 + -(1.0)) * MATERIAL_MAIN(0).x);\n'
        '  float t3 = inversesqrt((t0 * t0 + (t1 * t1 + (t2 * t2))));\n'
        '  return (t3 * vec3(t2, t1, t0));\n'
        '}\n${surface('  o.albedo = TEX(3), s.uv0).xyz;')}',
        interior,
      );
      expect(f.textures['normal'], 0);
      expect(
        f.defines,
        contains('#define STANDARD_NORMAL_SCALE MATERIAL_MAIN(0).x'),
      );
    });

    test('cloth: a specular mask in the normal map\'s red', () {
      final f = fields(
        surface(
          '  o.albedo = (TEX(3), s.uv0).xyz * vec3(pre11.x, pre11.y, pre11.z));\n'
          '#ifdef LOBE_POWER\n'
          '  o.specular = ((TEX(0), s.uv0).x * vec3(pre14.x, pre14.y, '
          'pre14.z)) * 1.0);\n'
          '#endif',
          flags: '#define SURFACE_SPECULAR\n#define SURFACE_SHEEN',
        ),
        interior,
      );
      expect(f.lighting, 'cloth');
      expect(f.textures['specularMask'], 0);
      expect(f.defines, contains('#define STANDARD_SPECULAR_RED'));
    });

    test('a glow of the emissive colour\'s luminance, with a factor', () {
      final f = fields(
        surface(
          '  float t0 = (TEX(2), s.uv0).x * pre2.x);\n'
          '  float t1 = (TEX(2), s.uv0).y * pre2.y);\n'
          '  float t2 = (TEX(2), s.uv0).z * pre2.z);\n'
          '  o.albedo = TEX(3), s.uv0).xyz;\n'
          '  o.emissive = vec3(t0, t1, t2);\n'
          '  o.glow = ((t2 * 0.11 + (t1 * 0.59 + (t0 * 0.3))) * '
          'MATERIAL_MAIN(0).x);',
        ),
        slot({2: emissive, 3: diffuse}),
      );
      expect(f.textures, {'base': 3, 'emissive': 2});
      expect(
        f.defines,
        containsAll([
          '#define STANDARD_GLOW_EMISSIVE',
          '#define STANDARD_GLOW MATERIAL_MAIN(0).x',
        ]),
      );
    });

    test('a texture transform of the base', () {
      final f = fields(
        surface(
          '  float t0 = (((s.uv0.y * MATERIAL_BASE(1).z) + (s.uv0.x * '
          'MATERIAL_BASE(1).x)) + MATERIAL_BASE(2).x);\n'
          '  float t1 = (((s.uv0.y * MATERIAL_BASE(1).w) + (s.uv0.x * '
          'MATERIAL_BASE(1).y)) + MATERIAL_BASE(2).y);\n'
          '  o.albedo = TEX(3), vec2(t0, t1)).xyz;',
        ),
        interior,
      );
      expect(
        f.defines.any((d) => d.startsWith('#define STANDARD_BASE_UV vec2(')),
        isTrue,
      );
    });

    test('an unlit surface', () {
      final f = fields(
        surface(
          '  o.emissive = (TEX(3), s.uv0).xyz * MATERIAL_MAIN(0).y);',
          flags: '#define SURFACE_UNLIT',
        ),
        interior,
      );
      expect(f.lighting, 'unlit');
      expect(f.defines, contains('#define STANDARD_UNLIT'));
    });

    for (final (why, part) in [
      (
        'base coordinates',
        surface(
          '  o.albedo = TEX(3), vec2((Scene.sMaterialSceneTime * '
          'MATERIAL_MAIN(0).x + s.uv0.x), s.uv0.y)).xyz;',
        ),
      ),
      (
        'albedo terms',
        surface('  o.albedo = (TEX(3), s.uv0).xyz + TEX(1), s.uv1).xyz);'),
      ),
      (
        'emissiveFactor is not a constant',
        surface(
          '  o.albedo = TEX(3), s.uv0).xyz;\n'
          '  o.emissive = (vec3(pre2.x, pre2.y, pre2.z) * s.vertexData.xyz);',
        ),
      ),
      ('base reads $specular', surface('  o.albedo = TEX(1), s.uv0).xyz;')),
      ('name IN_FRAGCOORD', surface('  o.albedo = vec3(IN_FRAGCOORD.x);')),
    ]) {
      test('refuses: $why', () {
        expect(standardFields(part, interior).refusal, why);
      });
    }
  });

  test('parameterKeys finds rows and pre-shader inputs', () {
    final s = slot(
      {},
      parameters: [
        {'key': 'aa', 'value': 2, 'flags': 2, 'row': 0, 'input': -1},
        {'key': 'bb', 'value': 2, 'flags': 1, 'row': -1, 'input': 0},
        {'key': 'cc', 'value': 0, 'flags': 0, 'row': -1, 'input': 3},
      ],
    );
    final pre = preShaderInputs(
      '  pre0 = vec4(uintBitsToFloat(cb4.data[2].x), '
      'uintBitsToFloat(cb4.data[2].y), uintBitsToFloat(cb4.data[2].z), 0.0);\n'
      '  pre1 = vec4(uintBitsToFloat(cb4.data[2].w));\n'
      '  pre2 = pre1 * pre0;\n',
      2,
    );
    expect(pre['pre2'], {0, 1, 2, 3});
    final lanes = SurfaceLanes.parse(
      surface(
        '  o.albedo = TEX(3), s.uv0).xyz * MATERIAL_BASE(0).xyz;\n'
        '  o.emissive = vec3(pre2.x, pre2.y, pre2.z);',
      ),
    ).outputs;
    expect(parameterKeys(s, lanes['albedo']!, pre), {'aa'});
    expect(parameterKeys(s, lanes['emissive']!, pre), {'bb', 'cc'});
  });
}
