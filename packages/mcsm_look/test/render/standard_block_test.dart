import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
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
          {'uri': '../textures/base.png'},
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
}
