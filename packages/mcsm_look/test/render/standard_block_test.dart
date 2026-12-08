import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_look/src/render/builder/gbuffer_effect.dart'
    show gBufferAlphaMaterial;
import 'package:test/test.dart';

import '../../tool/effect_table.dart';

const _values = '''
uniform Material_03e21d6cf1595f5b {
  float alpha;
  float lightIntensity;
  vec3 pa137b0c8;
  float alphaRef;
};
vec3 baseColorFactor_03e21d6cf1595f5b;
float opacity_03e21d6cf1595f5b;
float alphaCutoff_03e21d6cf1595f5b;
void values_03e21d6cf1595f5b() {
  vec4 pre0 = vec4(lightIntensity);
  vec4 pre1 = vec4(pa137b0c8.x, pa137b0c8.y, pa137b0c8.z, 0.0);
  vec4 pre2 = pre1 * pre0;
  vec4 pre3 = vec4(alphaRef);
  vec4 pre4 = vec4(Object.sObjectMaterialTime);
  vec4 pre5 = pre4.x > pre3.x ? pre3 : pre0;
  baseColorFactor_03e21d6cf1595f5b = pre2.xyz;
  opacity_03e21d6cf1595f5b = alpha;
  alphaCutoff_03e21d6cf1595f5b = pre5.x;
}
''';

LookMaterial _material(Map<String, Object?> own, {Map<String, Object?>? m}) =>
    readLookMaterial(
      {
        'pbrMetallicRoughness': {
          'baseColorTexture': {
            'index': 0,
            'extensions': {
              'KHR_texture_transform': {
                'offset': [0.25, 0.5],
                'scale': [2.0, 4.0],
              },
            },
          },
          'baseColorFactor': [1.0, 1.0, 1.0, 0.75],
        },
        'alphaMode': 'MASK',
        'alphaCutoff': 0.5,
        ...?m,
        'extensions': {
          'MCSM_material': {
            'effect': 'mesh_clustered',
            'surface': 'standard',
            'lightingModel': 'diffuse',
            ...own,
          },
        },
      },
      {
        'textures': [
          {'source': 0},
        ],
        'images': [
          {'uri': '../textures/base.ktx2'},
        ],
      },
    )!;

void main() {
  test("the block's layout and bits are standard_block.glsl's", () {
    final glsl = File(
      '$effectsDir/bodies/standard_block.glsl',
    ).readAsStringSync();
    final block = RegExp(
      r'uniform BufferMaterialBase \{([^}]*)\}',
    ).firstMatch(glsl)![1]!;
    var rows = 0;
    for (final m in RegExp(r'vec4 \w+(?:\[(\d+)\])?;').allMatches(block)) {
      rows += m[1] == null ? 1 : int.parse(m[1]!);
    }
    expect(rows, standardBlockRows);
    final bits = {
      for (final m in RegExp(
        r'const uint STANDARD_(\w+) = (\d+)u;',
      ).allMatches(glsl))
        m[1]!: int.parse(m[2]!),
    };
    expect(bits['BASE'], StandardBits.base);
    expect(bits['ALPHA_BASE'], StandardBits.alphaBase);
    expect(bits['ALPHA_TEST'], StandardBits.alphaTest);
    expect(bits['ALPHA_BLEND'], StandardBits.alphaBlend);
    expect(bits['NORMAL'], StandardBits.normal);
    expect(bits['SPECULAR'], StandardBits.specular);
    expect(bits['SPECULAR_RED'], StandardBits.specularRed);
    expect(bits['GLOSS'], StandardBits.gloss);
    expect(bits['GLOSS_RED'], StandardBits.glossRed);
    expect(bits['EMISSIVE'], StandardBits.emissive);
    expect(bits['ENVIRONMENT'], StandardBits.environment);
    expect(bits['ENVIRONMENT_MASK'], StandardBits.environmentMask);
    expect(bits['ENVIRONMENT_EMISSIVE'], StandardBits.environmentEmissive);
    expect(bits['GLOW'], StandardBits.glow);
    expect(bits['GLOW_EMISSIVE'], StandardBits.glowEmissive);
    expect(bits['GLOW_ALPHA'], StandardBits.glowAlpha);
    expect(bits['UNTINTED'], StandardBits.untinted);
    expect(bits['NORMALIZED'], StandardBits.normalized);
    expect(bits['TRANSFORMED'], StandardBits.transformed);
    expect(bits['ENVIRONMENT_SPHERE_MASK'], StandardBits.environmentSphereMask);
    expect(bits['TWO_SIDED'], StandardDraw.twoSided);
    expect(bits['NO_CLAMP'], StandardDraw.noClamp);
    expect(bits['HBAO'], StandardDraw.hbao);
    expect(bits['ALPHA_LAYER'], StandardDraw.alphaLayer);
  });

  test('the coordinate slots, the draw bits and the lobe power', () {
    final m = _material(
      {'lobePower': 12.5},
      m: {
        'emissiveTexture': {'index': 0, 'texCoord': 1},
        'normalTexture': {
          'index': 0,
          'extensions': {
            'KHR_texture_transform': {
              'offset': [0.25, 0.5],
              'scale': [2.0, 4.0],
            },
          },
        },
      },
    );
    final u = standardBlock(m, draw: StandardDraw.hbao).buffer.asUint32List();
    final f = u.buffer.asFloat32List();
    expect(f[15], 12.5);
    // The base and the normal map share the first slot, the emissive map on
    // the second UV set takes the second.
    expect(u[18], 1 << 3 | StandardDraw.hbao);
    expect(u[19], 0 | 3 << 4);
    expect(u[17], 1 << 6);
  });

  test('a third set of coordinates overflows the slots', () {
    final m = _material(
      {},
      m: {
        'emissiveTexture': {'index': 0, 'texCoord': 1},
        'normalTexture': {'index': 0},
      },
    );
    final u = standardBlock(m).buffer.asUint32List();
    expect(u[19] & standardSlotsOverflow, standardSlotsOverflow);
  });

  test('a block of the description alone', () {
    final b = standardBlock(_material({})).buffer;
    final f = b.asFloat32List(), u = b.asUint32List();
    expect(f.sublist(0, 4), [1, 1, 1, 0.75]);
    expect(f[12], 0.5);
    expect(
      u[16],
      StandardBits.base |
          StandardBits.alphaBase |
          StandardBits.alphaTest |
          StandardBits.transformed,
    );
    expect(f.sublist(20, 26), [2, 0, 0, 4, 0.25, 0.5]);
  });

  test("a block with its values function and an agent's member", () {
    final fn = ValuesProgram.parse(_values);
    expect(fn.members, {
      'alpha': 1,
      'lightIntensity': 1,
      'pa137b0c8': 3,
      'alphaRef': 1,
    });
    final m = _material({
      'alphaFromBase': false,
      'parameters': {
        'alpha': 0.5,
        'lightIntensity': 2.0,
        'pa137b0c8': [0.1, 0.2, 0.3],
        'alphaRef': 0.25,
      },
      'values': {
        'function': 'surfaces/03e21d6cf1595f5b.glsl#values_03e21d6cf1595f5b',
        'fields': ['baseColorFactor', 'opacity', 'alphaCutoff'],
      },
    });
    final values = standardValues(
      m,
      fn.run,
      agent: (n) => n == 'lightIntensity' ? [4.0] : null,
      time: 1,
    )!;
    final f = standardBlock(m, values: values).buffer.asFloat32List();
    expect(
      f.sublist(0, 4),
      Float32List.fromList([0.4, 0.8, 1.2, 0.5]).toList(),
    );
    // The time is above the reference and the select takes it.
    expect(f[12], 0.25);
    expect(f.buffer.asUint32List()[16] & StandardBits.alphaBase, 0);
  });

  test("an agent's member takes the member's conversion", () {
    final fn = ValuesProgram.parse(_values);
    final m = _material({
      'parameters': {
        'alpha': 0.5,
        'lightIntensity': 2.0,
        'pa137b0c8': [0.1, 0.2, 0.3],
        'alphaRef': 0.25,
      },
      'conversions': {'pa137b0c8': 'gamma', 'lightIntensity': 'power'},
      'values': {
        'function': 'surfaces/03e21d6cf1595f5b.glsl#values_03e21d6cf1595f5b',
        'fields': ['baseColorFactor', 'opacity', 'alphaCutoff'],
      },
    });
    List<double>? agent(String n) => switch (n) {
      'pa137b0c8' => [0.5, 0.25, 1.0],
      'lightIntensity' => [1.0],
      _ => null,
    };
    final converted = [
      ...convertedParameter('gamma', [0.5, 0.25, 1.0]),
    ];
    expect(converted[0], closeTo(0.2176, 1e-4));
    expect(convertedParameter('power', [1.0])[0], closeTo(3.3219, 1e-4));
    final values = standardValues(m, fn.run, agent: agent)!;
    final plain = fn.run(
      (n) => agent(n) == null
          ? switch (m.parameters[n]) {
              final num v => [v.toDouble()],
              final List v => [for (final x in v) (x as num).toDouble()],
              _ => null,
            }
          : convertedParameter(m.conversions[n], agent(n)!),
      0,
    );
    expect(values['baseColorFactor'], plain['baseColorFactor']);
    expect(
      values['baseColorFactor'],
      isNot(
        fn.run(
          (n) =>
              agent(n) ??
              switch (m.parameters[n]) {
                final num v => [v.toDouble()],
                final List v => [for (final x in v) (x as num).toDouble()],
                _ => null,
              },
          0,
        )['baseColorFactor'],
      ),
    );
  });

  test("a transform that an agent moves takes the agent's parts", () {
    final m = _material(
      {},
      m: {
        'pbrMetallicRoughness': {
          'baseColorTexture': {
            'index': 0,
            'extensions': {
              'KHR_texture_transform': {
                'offset': [0.25, 0.5],
              },
              'MCSM_material': {
                'transform': {
                  'parts': {'Move U': 0.25, 'Move V': 0.5, 'Scale U': 1.0},
                  'runtime': {'Move U': 'Scroll U', 'Rotate': 'Spin'},
                },
              },
            },
          },
          'baseColorFactor': [1.0, 1.0, 1.0, 0.75],
        },
      },
    );
    final t = m.base!.moved!;
    expect(t.parts, {'Move U': 0.25, 'Move V': 0.5, 'Scale U': 1.0});
    expect(t.runtime, {'Move U': 'Scroll U', 'Rotate': 'Spin'});
    final agent = {'Scroll U': 0.75, 'Spin': 90.0};
    final moved = movedTransform(t, (p) => agent[p])!;
    final parts = Float32List(13)
      ..[0] = 0.75
      ..[1] = 0.5
      ..[2] = 1
      ..[12] = 90;
    expect(moved, uvTransform(parts));
    final f = standardBlock(m, moved: [moved]).buffer.asFloat32List();
    expect(f.sublist(20, 24), moved.sublist(0, 4));
    expect(f.sublist(24, 26), moved.sublist(4, 6));
    // Without an agent's value the material's own parts make it.
    final own = movedTransform(t, (_) => null)!;
    expect(own.sublist(4, 6), [0.25, 0.5]);
    // No part with a value keeps the field's own transform.
    expect(
      movedTransform(const MovedTransform({}, {'Move U': 'x'}), (_) => null),
      isNull,
    );
    final plain = standardBlock(m).buffer.asFloat32List();
    expect(plain.sublist(20, 26), [1, 0, 0, 1, 0.25, 0.5]);
  });

  test('an empty base input reads the black that the draw binds', () {
    final m = readLookMaterial({
      'pbrMetallicRoughness': {
        'baseColorFactor': [1.0, 1.0, 1.0, 0.75],
      },
      'alphaMode': 'MASK',
      'alphaCutoff': 0.5,
      'extensions': {
        'MCSM_material': {
          'effect': 'mesh_clustered',
          'surface': 'standard',
          'lightingModel': 'diffuse',
          'emptyTextures': ['baseColorTexture'],
        },
      },
    }, const {})!;
    expect(m.emptyBase, isTrue);
    expect(gBufferAlphaMaterial(m), isTrue);
    final u = standardBlock(m).buffer.asUint32List();
    expect(
      u[16],
      StandardBits.base | StandardBits.alphaBase | StandardBits.alphaTest,
    );
  });
}
