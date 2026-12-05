import 'dart:convert';
import 'dart:typed_data';

import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_tool/src/slice/material_gltf.dart';
import 'package:mcsm_tool/src/slice/material_lanes.dart';
import 'package:mcsm_tool/src/slice/material_surface.dart';
import 'package:test/test.dart';

// The kinds of the material census (the one shader set design, "Materials in
// glTF") through the writer, each a Mesh body as the slicer prints it and a
// material record with its values.

const diffuse = '8648fa82d1dbee1a';
const environment = '257c2a45683f7d2f';
const specular = 'd5b57775db361670';
const emissive = 'b3022ea7fd418b40';
const normal = '1e3f6b9f2550389d';
const crc = '00000000000000aa';

/// A parameter of [key] at Base scalar [row] (Main with [main]) of
/// [width] scalars.
Map<String, Object?> parameter(
  String key,
  int row, {
  int width = 1,
  bool main = false,
  int input = -1,
}) => {
  'key': key,
  'property': -1,
  'value': width - 1,
  'flags': main ? 0 : 2,
  'row': row,
  'input': input,
};

/// A material record of slot 0 with [textures] by input, [parameters] and
/// pre-shaders, and its runtime names.
Map<String, Object?> record({
  Map<int, String> textures = const {},
  List<Map<String, Object?>> parameters = const [],
  List<Map<String, Object?>> preShaders = const [],
  String? preShaderCode,
  int inputs = 0,
  Map<String, String> runtime = const {},
  List<int> channels = const [0, 0],
}) => {
  'key': '__T3MaterialData__',
  'resource': '0000000000000001',
  'name': '0000000000000002',
  'runtime': runtime,
  'flags': 0,
  'slots': {
    '0': {
      'parameters': parameters,
      'textures': [
        for (final MapEntry(:key, :value) in textures.entries)
          {
            'key': value,
            'file': '${value.substring(0, 4)}.d3dtx',
            'input': key,
            'property': -1,
            'types': [value == normal ? 16 : 1],
          },
      ],
      'transforms': <Object?>[],
      'preShaders': preShaders,
      'preShaderCode': ?preShaderCode,
      'passes': [
        {'pass': 0, 'blend': 0, 'crc': crc},
      ],
      'channels': channels,
      'shaderInputs': [0, 0],
      'flags': 0,
      'rows': [16, 8],
      'inputs': inputs,
    },
  },
};

/// The Mesh body of [part] with the pre-shader [values] before it.
String body(String part, {String values = ''}) =>
    '$values// The Mesh effect: the lit surface of every S2 material.\n'
    '$part\n#ifndef SURF\n';

String surface(String code, {String flags = ''}) =>
    '$flags\nvoid surface(SurfaceIn s, inout SurfaceOut o) {\n$code\n}\n';

/// Writes [r] with the key values [keys], drawn by [part]. Each texture
/// file becomes the glTF texture of its order.
GltfMaterial write(
  Map<String, Object?> r,
  String part, {
  Map<String, Object?> keys = const {},
  String values = '',
  Map<String, int> uvSets = const {'uv0': 0, 'uv1': 1},
}) {
  final textures = <String>[];
  return gltfMaterial(
    MaterialSource(
      record: r,
      material: T3Material.fromRecord(r),
      chain: (k) => keys[k],
      body: (c) => c == crc ? body(part, values: values) : null,
      texture: (file) {
        if (!textures.contains(file)) textures.add(file);
        return textures.indexOf(file);
      },
      uvSets: uvSets,
    ),
  )!;
}

Map<String, Object?> own(GltfMaterial g) =>
    ((g.fields['extensions'] as Map)[ownMaterialExtension] as Map)
        .cast<String, Object?>();

Map<String, Object?> pbr(GltfMaterial g) =>
    (g.fields['pbrMetallicRoughness'] as Map).cast<String, Object?>();

/// mMaterialChannels of a material that may write the glow target (bit 9).
const glowChannels = [0x200, 0];

final _f = Float32List(1);
double f32(double v) => (_f..[0] = v)[0];

void main() {
  group('the standard surface', () {
    test('the interior: base, the sphere map in the albedo, an emissive', () {
      final g = write(
        record(
          textures: {0: normal, 1: specular, 3: diffuse, 4: environment},
          parameters: [
            parameter('0000000000000010', 0),
            parameter('0000000000000011', 4, width: 3),
          ],
        ),
        surface(
          '  o.albedo = (MATERIAL_BASE(0).x * TEX(4), s.sphere).xyz + '
          'TEX(3), s.uv0).xyz);\n'
          '  o.emissive = MATERIAL_BASE(1).xyz;',
          flags: '#define SURFACE_REFLECTS',
        ),
        keys: {
          '0000000000000010': 0.5,
          '0000000000000011': [0.25, 2.0, 0.0],
        },
      );
      expect(g.refusal, isNull);
      expect(pbr(g)['baseColorTexture'], {'index': 0});
      expect(pbr(g)['baseColorFactor'], [1.0, 1.0, 1.0, 1.0]);
      expect(own(g)['surface'], 'standard');
      expect(own(g)['shading'], 'diffuse');
      expect(own(g)['environment'], {
        'texture': {'index': 1},
        'intensity': 0.5,
      });
      // An emissive colour above 1 is a strength and a colour within 1.
      expect(g.fields['emissiveFactor'], [0.125, 1.0, 0.0]);
      expect(
        (g.fields['extensions'] as Map)['KHR_materials_emissive_strength'],
        {'emissiveStrength': 2.0},
      );
      expect(own(g).containsKey('exact'), isFalse);
      expect(g.used, contains('KHR_materials_emissive_strength'));
    });

    test('a colour factor above 1 keeps its exact value', () {
      final g = write(
        record(
          textures: {3: diffuse},
          parameters: [parameter('0000000000000010', 0, width: 3)],
        ),
        surface('  o.albedo = (TEX(3), s.uv0).xyz * MATERIAL_BASE(0).xyz);'),
        keys: {
          '0000000000000010': [1.5, 0.5, 0.25],
        },
      );
      expect(pbr(g)['baseColorFactor'], [1.0, 0.5, 0.25, 1.0]);
      expect(own(g)['exact'], {
        'baseColorFactor': [1.5, 0.5, 0.25, 1.0],
      });
    });

    test('an alpha test on the base alpha and a blended alpha', () {
      final g = write(
        record(
          textures: {3: diffuse},
          parameters: [
            parameter('0000000000000010', 0),
            parameter('0000000000000011', 1),
          ],
        ),
        surface(
          '  float t0 = (clamp((TEX(3), s.uv0).w * MATERIAL_BASE(0).x), 0.0, '
          '1.0) * Object.sObjectAlpha);\n'
          '  if (0.0 >= (TEX(3), s.uv0).w * MATERIAL_BASE(0).x + '
          '-(MATERIAL_BASE(0).y))) discard;\n'
          '  o.albedo = TEX(3), s.uv0).xyz;\n'
          '  o.alpha = t0;',
        ),
        keys: {'0000000000000010': 0.75, '0000000000000011': 0.5},
      );
      expect(g.refusal, isNull);
      expect(g.fields['alphaMode'], 'BLEND');
      expect(pbr(g)['baseColorFactor'], [1.0, 1.0, 1.0, 0.75]);
      // glTF's cutoff is for MASK alone: a blend's test is in the extension.
      expect(g.fields.containsKey('alphaCutoff'), isFalse);
      expect(own(g)['alphaCutoff'], 0.5);
    });

    test('a specular map, a constant colour and the gloss in its red', () {
      final g = write(
        record(textures: {1: specular, 3: diffuse}),
        surface(
          '  o.albedo = TEX(3), s.uv0).xyz;\n'
          '  o.specular = (TEX(1), s.uv0).xyz * vec3(1.0, 0.5, 0.25));\n'
          '  o.gloss = clamp(TEX(1), s.uv0).x, 0.0, 1.0);',
          flags: '#define SURFACE_SPECULAR',
        ),
      );
      expect(own(g)['shading'], 'specular');
      expect(own(g)['gloss'], 'specularRed');
      expect((g.fields['extensions'] as Map)['KHR_materials_specular'], {
        'specularColorFactor': [1.0, 0.5, 0.25],
        'specularColorTexture': {'index': 1},
      });
    });

    test('a gloss of the material gives the viewer a roughness', () {
      final g = write(
        record(
          textures: {3: diffuse},
          parameters: [parameter('0000000000000010', 0, width: 4, main: true)],
        ),
        surface(
          '  o.albedo = TEX(3), s.uv0).xyz;\n'
          '  o.specular = (MATERIAL_MAIN(0).yzw * 1.0);\n'
          '  o.gloss = clamp(MATERIAL_MAIN(0).x, 0.0, 1.0);',
          flags: '#define SURFACE_SPECULAR',
        ),
        keys: {
          '0000000000000010': [0.75, 0.5, 0.5, 0.5],
        },
      );
      expect(own(g)['gloss'], 0.75);
      expect(pbr(g)['roughnessFactor'], 0.25);
    });

    test('a scaled normal map with its channels swizzled', () {
      final g = write(
        record(
          textures: {0: normal, 3: diffuse},
          parameters: [parameter('0000000000000010', 0, main: true)],
        ),
        '#define SURFACE_NORMAL\n'
        'vec3 surfaceNormal(SurfaceIn s) {\n'
        '  float t0 = (TEX(0), s.uv0).y * 2.0 + -(1.0));\n'
        '  float t1 = ((TEX(0), s.uv0).z * 2.0 + -(1.0)) * MATERIAL_MAIN(0).x);\n'
        '  float t2 = ((TEX(0), s.uv0).w * 2.0 + -(1.0)) * MATERIAL_MAIN(0).x);\n'
        '  float t3 = inversesqrt((t0 * t0 + (t1 * t1 + (t2 * t2))));\n'
        '  return (t3 * vec3(t2, t1, t0));\n'
        '}\n${surface('  o.albedo = TEX(3), s.uv0).xyz;')}',
        keys: {'0000000000000010': 0.5},
      );
      expect(g.fields['normalTexture'], {
        'index': 1,
        'scale': 0.5,
        'extensions': {
          ownMaterialExtension: {'swizzle': 'wzy'},
        },
      });
    });

    test('cloth: a specular mask in the normal map\'s red', () {
      final g = write(
        record(textures: {0: normal, 3: diffuse}),
        surface(
          '  o.albedo = TEX(3), s.uv0).xyz;\n'
          '#ifdef LOBE_POWER\n'
          '  o.specular = ((TEX(0), s.uv0).x * vec3(1.0, 0.5, 0.25)) * '
          '1.0);\n'
          '#endif',
          flags: '#define SURFACE_SPECULAR\n#define SURFACE_SHEEN',
        ),
      );
      final ext = g.fields['extensions'] as Map;
      expect(g.refusal, isNull);
      expect(own(g)['shading'], 'cloth');
      expect(ext['KHR_materials_specular'], {
        'specularColorFactor': [1.0, 0.5, 0.25],
        'specularColorTexture': {
          'index': 1,
          'extensions': {
            ownMaterialExtension: {'swizzle': 'xxx'},
          },
        },
      });
      expect(ext['KHR_materials_sheen'], isNotNull);
    });

    test('a glow of the emissive colour\'s luminance, with a factor', () {
      final g = write(
        record(
          textures: {2: emissive, 3: diffuse},
          parameters: [parameter('0000000000000010', 0, main: true)],
          channels: glowChannels,
        ),
        surface(
          '  float t0 = (TEX(2), s.uv0).x * 1.0);\n'
          '  float t1 = (TEX(2), s.uv0).y * 1.0);\n'
          '  float t2 = (TEX(2), s.uv0).z * 1.0);\n'
          '  o.albedo = TEX(3), s.uv0).xyz;\n'
          '  o.emissive = vec3(t0, t1, t2);\n'
          '  o.glow = ((t2 * 0.11 + (t1 * 0.59 + (t0 * 0.3))) * '
          'MATERIAL_MAIN(0).x);',
        ),
        keys: {'0000000000000010': 2.0},
      );
      expect(g.fields['emissiveTexture'], {'index': 1});
      expect(own(g)['glow'], {'factor': 2.0, 'emissive': true});
    });

    test('a texture transform of the base on the second UV set', () {
      final g = write(
        record(
          textures: {3: diffuse},
          parameters: [parameter('0000000000000010', 4, width: 4)],
        ),
        surface(
          '  float t0 = (s.uv1.x * MATERIAL_BASE(1).x + MATERIAL_BASE(1).z);\n'
          '  float t1 = (s.uv1.y * MATERIAL_BASE(1).y + MATERIAL_BASE(1).w);\n'
          '  o.albedo = TEX(3), vec2(t0, t1)).xyz;',
        ),
        keys: {
          '0000000000000010': [2.0, 4.0, 0.5, 0.25],
        },
        uvSets: {'uv0': 0, 'uv1': 3},
      );
      expect(pbr(g)['baseColorTexture'], {
        'index': 0,
        'texCoord': 3,
        'extensions': {
          'KHR_texture_transform': {
            'offset': [0.5, 0.25],
            'scale': [2.0, 4.0],
          },
        },
      });
      expect(g.used, contains('KHR_texture_transform'));
    });

    test('an unlit surface', () {
      final g = write(
        record(textures: {3: diffuse}),
        surface(
          '  o.emissive = TEX(3), s.uv0).xyz;',
          flags: '#define SURFACE_UNLIT',
        ),
      );
      expect(own(g)['shading'], 'unlit');
      expect((g.fields['extensions'] as Map)['KHR_materials_unlit'], {});
    });

    test('an empty texture input is listed', () {
      final r = record(textures: {3: diffuse});
      final g = write(
        r,
        surface('  o.albedo = TEX(3), s.uv0).xyz;'),
        keys: {
          diffuse: {r'$handle': '0000000000000000'},
        },
      );
      expect(pbr(g).containsKey('baseColorTexture'), isFalse);
      expect(own(g)['emptyTextures'], ['baseColorTexture']);
    });

    test('a runtime name for the values it overrides', () {
      final g = write(
        record(
          textures: {3: diffuse},
          parameters: [parameter('0000000000000010', 0, width: 3)],
          runtime: {
            '0000000000000010': '00000000000000f0',
            diffuse: '00000000000000f1',
          },
        ),
        surface('  o.albedo = (TEX(3), s.uv0).xyz * MATERIAL_BASE(0).xyz);'),
        keys: {
          '0000000000000010': [0.5, 0.5, 0.5],
        },
      );
      // The colour that an agent overrides is computed by the values
      // function from its parameter, and the parameter has the runtime name.
      final v = g.values!;
      expect(own(g)['runtime'], {
        'baseColorTexture': '00000000000000f1',
        'p00000000': '00000000000000f0',
      });
      expect(own(g)['values'], {
        'function': 'surfaces/${v.hash}.glsl#values_${v.hash}',
        'fields': ['baseColorFactor'],
      });
      expect(own(g)['parameters'], {
        'p00000000': [0.5, 0.5, 0.5],
      });
      expect(pbr(g)['baseColorFactor'], [0.5, 0.5, 0.5, 1.0]);
      expect(
        v.text,
        'uniform Material_${v.hash} {\n'
        '  vec3 p00000000;\n'
        '};\n'
        'vec3 baseColorFactor_${v.hash};\n'
        'void values_${v.hash}() {\n'
        '  baseColorFactor_${v.hash} = p00000000.xyz;\n'
        '}\n',
      );
    });

    test('a runtime value that no parameter holds keeps its plain form', () {
      final g = write(
        record(
          textures: {3: diffuse},
          parameters: [parameter('0000000000000010', 0)],
          runtime: {'0000000000000010': '00000000000000f0'},
        ),
        surface(
          '  o.albedo = (TEX(3), s.uv0).xyz * '
          '(MATERIAL_BASE(0).x * MATERIAL_BASE(1).x));',
        ),
        keys: {'0000000000000010': 0.5},
      );
      expect(g.values, isNull);
      expect(g.valuesRefusal, 'B.4 reads no parameter');
      expect(own(g)['runtime'], {'baseColorFactor': '00000000000000f0'});
    });
  });

  group('pre-shader values', () {
    // One program: input 0 times 2, written to Main scalar 1.
    final code = Uint8List.fromList([0x06, 0, 0x0c]);
    final r = record(
      textures: {3: diffuse},
      parameters: [parameter('0000000000000010', -1, input: 0)],
      preShaders: [
        {'value': 0, 'flags': 0, 'at': 0, 'row': 1},
      ],
      preShaderCode: base64Encode(code),
      inputs: 1,
      channels: glowChannels,
    );
    final slot = ((r['slots'] as Map)['0'] as Map).cast<String, Object?>();

    test('stand for the scalars that the pre-shader writes', () {
      expect(preShaderScalars(slot), {'pre1.0': (1, 1)});
    });

    test('compare the body\'s pre-shader code with the material\'s', () {
      expect(
        sameValues(
          '  pre0 = vec4(uintBitsToFloat(cb4.data[2].x));\n'
          '  pre1 = pre0 * 2.0;\n',
          slot,
        ),
        isTrue,
      );
      expect(
        sameValues(
          '  pre0 = vec4(uintBitsToFloat(cb4.data[2].x));\n'
          '  pre1 = pre0 * 3.0;\n',
          slot,
        ),
        isFalse,
      );
    });

    test('give the glTF value of a field', () {
      final g = write(
        r,
        surface(
          '  o.albedo = TEX(3), s.uv0).xyz;\n'
          '  o.glow = pre1.x;',
        ),
        keys: {'0000000000000010': 0.375},
        values:
            'vec4 pre0, pre1;\nvoid materialValues() {\n'
            '  pre0 = vec4(uintBitsToFloat(cb4.data[2].x));\n'
            '  pre1 = pre0 * 2.0;\n}\n',
      );
      expect(own(g)['glow'], {'factor': 0.75});
      expect(g.ownValues, isTrue);
      expect(g.values, isNull);
    });

    test('compute a runtime field in the values function', () {
      final g = write(
        {
          ...r,
          'runtime': {'0000000000000010': '00000000000000f0'},
        },
        surface(
          '  o.albedo = TEX(3), s.uv0).xyz;\n'
          '  o.glow = pre1.x;',
        ),
        keys: {'0000000000000010': 0.375},
        values:
            'vec4 pre0, pre1, pre2;\nvoid materialValues() {\n'
            '  pre0 = vec4(uintBitsToFloat(cb4.data[2].x));\n'
            '  pre1 = pre0 * 2.0;\n'
            '  pre2 = vec4(Object.sObjectMaterialTime);\n}\n',
      );
      final v = g.values!;
      expect(own(g)['glow'], {'factor': 0.75});
      expect(own(g)['parameters'], {'p00000000': 0.375});
      expect(own(g)['runtime'], {'p00000000': '00000000000000f0'});
      // The value that no field reads is left out.
      expect(
        v.text,
        'uniform Material_${v.hash} {\n'
        '  float p00000000;\n'
        '};\n'
        'float glow_${v.hash};\n'
        'void values_${v.hash}() {\n'
        '  vec4 pre0 = vec4(p00000000);\n'
        '  vec4 pre1 = pre0 * 2.0;\n'
        '  glow_${v.hash} = pre1.x;\n'
        '}\n',
      );
    });
  });

  group('custom surfaces', () {
    test('a second texture blended by its alpha', () {
      final g = write(
        record(
          textures: {0: diffuse, 1: '00000000000000c1'},
          parameters: [parameter('0000000000000010', 0, width: 3)],
        ),
        surface(
          '  float t0 = TEX(1), s.uv1).w;\n'
          '  o.albedo = ((TEX(0), s.uv0).xyz * (1.0 - t0) + '
          'TEX(1), s.uv1).xyz * t0) * MATERIAL_BASE(0).xyz);',
        ),
        keys: {
          '0000000000000010': [0.5, 0.25, 1.0],
        },
      );
      expect(g.refusal, isNotNull);
      final s = g.surface!;
      expect(own(g)['surface'], s.uri);
      expect(s.uri, matches(RegExp(r'^surfaces/[0-9a-f]{16}\.glsl#surface_')));
      expect(s.text, contains('uniform Material_${s.hash} {'));
      expect(s.text, contains('vec3 p00000000;'));
      expect(s.text, contains('texture(p8648fa82, s.uv0)'));
      expect(s.text, contains('void surface_${s.hash}(in SurfaceIn s'));
      expect(own(g)['parameters'], {
        'p00000000': [0.5, 0.25, 1.0],
      });
      expect(
        (own(g)['textures'] as Map).keys,
        unorderedEquals(['p8648fa82', 'p00000000']),
      );
      // The viewer gets the diffuse texture.
      expect(pbr(g)['baseColorTexture'], {'index': 0});
    });

    test('names its members and samplers after the keys', () {
      final r = record(
        textures: {0: diffuse},
        parameters: [parameter('0000000000000010', 0, width: 3)],
      );
      final slot = ((r['slots'] as Map)['0'] as Map).cast<String, Object?>();
      final s = customSurface(
        '',
        surface(
          '  o.albedo = (TEX(0), vec2(s.uv0.x * s.uv0.y, 0.0)).xyz * '
          'MATERIAL_BASE(0).xyz);',
          flags: '#define SURFACE_UNTINTED',
        ),
        slot,
        (k) => {
          diffuse: 'Material - Diffuse Texture',
          '0000000000000010': 'Material - Diffuse Color',
        }[k],
      );
      expect(s.text, contains('vec3 diffuseColor;'));
      expect(s.text, contains('uniform sampler2D diffuseTexture;'));
      expect(s.flags, ['untinted']);
      // The same text has the same hash, a different one another.
      expect(
        customSurface(
          '',
          s.text.isEmpty
              ? ''
              : surface(
                  '  o.albedo = '
                  'TEX(0), s.uv0).xyz;',
                ),
          slot,
          (_) => null,
        ).hash,
        isNot(s.hash),
      );
    });

    test('takes the UV functions of the vertex stage', () {
      final r = record(
        textures: {0: diffuse},
        parameters: [
          parameter('0000000000000010', 0, width: 3),
          parameter('0000000000000020', 4, width: 1),
        ],
      );
      final slot = ((r['slots'] as Map)['0'] as Map).cast<String, Object?>();
      String vertex(String uv) =>
          'vec4 surfaceUv() {\n$uv\n}\n'
          'vec4 surfaceUv1() {\n  return IN_COLOR0;\n}\n';
      final s = customSurface(
        '',
        surface('  o.albedo = TEX(0), s.uv0).xyz * MATERIAL_BASE(0).xyz;'),
        slot,
        (_) => null,
        vertexBody: vertex(
          '  return vec4(IN_TEXCOORD1.x * MATERIAL_BASE(1).x, IN_TEXCOORD0.y, '
          '0.0, 0.0);',
        ),
      );
      expect(
        s.text,
        contains(
          'vec4 uv_${s.hash}(vec2 inTexcoord0, vec2 inTexcoord1, '
          'vec2 inTexcoord2, vec4 inColor) {\n'
          '  return vec4(inTexcoord1.x * p000000002, inTexcoord0.y, 0.0, 0.0);\n'
          '}',
        ),
      );
      expect(s.text, contains('vec4 uv1_${s.hash}('));
      expect(s.text, contains('  return inColor;'));
      // The vertex stage's scalar is a member of the block.
      expect(s.text, contains('float p000000002;'));
      expect(
        () => customSurface(
          '',
          surface('  o.albedo = TEX(0), s.uv0).xyz;'),
          slot,
          (_) => null,
          vertexBody: vertex('  return IN_POSITION0;'),
        ),
        throwsFormatException,
      );
    });

    test('a UV function that reads a pre-shader value computes the values '
        'first', () {
      final r = record(
        textures: {0: diffuse},
        parameters: [parameter('0000000000000010', 0, width: 1, input: 0)],
        inputs: 1,
      );
      final slot = ((r['slots'] as Map)['0'] as Map).cast<String, Object?>();
      final s = customSurface(
        'vec4 pre0, pre1;\nvoid materialValues() {\n'
        '  pre0 = vec4(uintBitsToFloat(cb4.data[4].x));\n'
        '  pre1 = 1.0 / pre0;\n}\n',
        surface('  o.albedo = TEX(0), s.uv0).xyz;'),
        slot,
        (_) => null,
        vertexBody:
            'vec4 surfaceUv() {\n  return vec4(IN_TEXCOORD0 * pre1.x, 0.0, '
            '0.0);\n}\n',
      );
      expect(
        s.text,
        contains(
          'vec4 uv_${s.hash}(vec2 inTexcoord0, vec2 inTexcoord1, '
          'vec2 inTexcoord2, vec4 inColor) {\n'
          '  values_${s.hash}();\n'
          '  return vec4(inTexcoord0 * pre1_${s.hash}.x, 0.0, 0.0);\n'
          '}',
        ),
      );
    });

    test('a material without a generated surface keeps its program', () {
      final r = record(textures: {3: diffuse});
      final g = gltfMaterial(
        MaterialSource(
          record: r,
          material: T3Material.fromRecord(r),
          chain: (_) => null,
          body: (_) => null,
          texture: (_) => 0,
        ),
      )!;
      expect(own(g)['surface'], 'translated');
      expect(g.refusal, 'no generated surface');
    });
  });

  group('texture transforms', () {
    test('a rotation by a quarter turn', () {
      final t = textureTransform([0, -1, 0, 1, 0, 0])!;
      expect(t['rotation'], closeTo(1.5707963, 1e-6));
      expect(t.containsKey('offset'), isFalse);
    });

    test('a shear has none', () {
      expect(textureTransform([1, 0.5, 0, 0, 1, 0]), isNull);
    });

    test("coordinates that read a transform's six scalars as they are", () {
      // m00, m01, m10, m11 at Main 4 to 7, m30 and m31 at Main 8 and 9.
      final main = <double>[0, 0, 0, 0, 2, 0, 0, 4, 0.25, 0.5];
      final m = MaterialScalars(const [], main, const {});
      Lane uv(int c) => LaneLeaf('s.uv0', c);
      Lane at(int i) => LaneLeaf('M', i);
      Lane sum(Lane a, Lane b) => LaneOp('+', [a, b]);
      Lane mul(Lane a, Lane b) => LaneOp('*', [a, b]);
      final lanes = [
        sum(sum(mul(uv(0), at(4)), mul(uv(1), at(6))), at(8)),
        sum(sum(mul(uv(0), at(5)), mul(uv(1), at(7))), at(9)),
      ];
      final a = uvAffine(lanes, m);
      expect(readsTransformRows(lanes, a, 'M', [4, 8], main), isTrue);
      expect(readsTransformRows(lanes, a, 'B', [4, 8], main), isFalse);
      expect(readsTransformRows(lanes, a, 'M', [4, 7], main), isFalse);
      // A coordinate that reads another scalar of the material.
      final other = [sum(lanes[0], at(0)), lanes[1]];
      expect(
        readsTransformRows(other, uvAffine(other, m), 'M', [4, 8], main),
        isFalse,
      );
    });
  });

  test('a lane in float32', () {
    final m = MaterialScalars([0.1], const [], const {});
    expect(
      m.value(LaneOp('*', [LaneLeaf('B', 0), LaneNum(3)])),
      f32(f32(0.1) * 3),
    );
  });
}
