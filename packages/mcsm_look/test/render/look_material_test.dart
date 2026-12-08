import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';

// The glTF description of a material as readLookMaterial reads it, in the
// form of formats/port/material-extension.md.

Map<String, Object?> doc() => {
  'images': [
    {'uri': '../textures/obj_wood.ktx2'},
    {'uri': '../textures/obj_wood_n.ktx2'},
  ],
  'textures': [
    {'sampler': 0, 'source': 0},
    {'sampler': 0, 'source': 1},
  ],
};

void main() {
  test('a standard material with its fields and runtime names', () {
    final m = readLookMaterial({
      'pbrMetallicRoughness': {
        'baseColorTexture': {
          'index': 0,
          'texCoord': 1,
          'extensions': {
            'KHR_texture_transform': {
              'scale': [2.0, 2.0],
            },
          },
        },
        'baseColorFactor': [1.0, 0.5, 0.25, 1.0],
        'metallicFactor': 0.0,
      },
      'normalTexture': {
        'index': 1,
        'scale': 0.5,
        'extensions': {
          'MCSM_material': {'swizzle': 'wzy'},
        },
      },
      'emissiveFactor': [0.5, 1.0, 0.0],
      'alphaMode': 'MASK',
      'alphaCutoff': 0.25,
      'doubleSided': true,
      'extensions': {
        'KHR_materials_emissive_strength': {'emissiveStrength': 2.0},
        'MCSM_material': {
          'effect': 'mesh_clustered',
          'surface': 'standard',
          'lightingModel': 'diffuse',
          'shading': 'diffuse',
          'rimLight': true,
          'shadowCast': false,
          'glow': {'factor': 0.5},
          'exact': {
            'baseColorFactor': [1.5, 0.5, 0.25, 1.0],
          },
          'runtime': {
            'emissiveFactor': ['def06b8df797877c', 'e5be4ccc1ae16f5e'],
            'visible': 'Material - Visible',
            'blend': 'Legacy Blend',
          },
        },
      },
    }, doc())!;
    expect(m.surface, 'standard');
    expect(m.lightModel, 2);
    expect(m.blendMode, 3);
    expect(m.alphaCutoff, 0.25);
    expect(m.doubleSided, isTrue);
    expect(m.rimLight, isTrue);
    expect(m.visible, isTrue);
    expect(m.castsShadow, isFalse);
    expect(m.glows, isTrue);
    expect(m.base!.stem, 'obj_wood');
    expect(m.base!.texCoord, 1);
    expect(m.base!.transform, {
      'scale': [2.0, 2.0],
    });
    expect(m.normal!.swizzle, 'wzy');
    expect(m.normalScale, 0.5);
    expect(m.baseColorFactor, [1.5, 0.5, 0.25, 1.0]);
    expect(m.emissiveFactor, [1.0, 2.0, 0.0]);
    expect(m.runtimeOf('visible'), 'Material - Visible');
    expect(m.runtimeOf('blend'), 'Legacy Blend');
    // A field that several properties feed has no single override.
    expect(m.runtimeOf('emissiveFactor'), isNull);
    expect(m.runtime['emissiveFactor'], hasLength(2));
  });

  test('blend modes from the extension and alphaMode', () {
    int mode(Map<String, Object?> m, [String? blend]) => readLookMaterial({
      ...m,
      'extensions': {
        'MCSM_material': {
          'effect': 'mesh_clustered',
          'surface': 'translated',
          'lightingModel': 'phong',
          'blend': ?blend,
        },
      },
    }, doc())!.blendMode;
    expect(mode({}), 0);
    expect(mode({'alphaMode': 'BLEND'}), 1);
    expect(mode({'alphaMode': 'MASK'}), 3);
    expect(mode({'alphaMode': 'BLEND'}, 'add'), 5);
    expect(mode({}, 'default'), -1);
    expect(mode({'alphaMode': 'MASK'}, 'multiplyInverseAlphaTest'), 14);
  });

  test('a custom surface with its block and samplers', () {
    final m = readLookMaterial({
      'extensions': {
        'MCSM_material': {
          'effect': 'mesh_clustered',
          'surface': 'surfaces/9f5ea522a1b2c3d4.glsl#surface_9f5ea522a1b2c3d4',
          'lightingModel': 'phong',
          'flags': ['specular', 'normal'],
          'parameters': {
            'scrollSpeed': [0.0, 0.25],
            'sway': 0.4,
          },
          'textures': {
            'mask': {'index': 1},
          },
          'emptyTextures': ['detail'],
          'runtime': {'sway': 'Material - Sway Amount'},
        },
      },
    }, doc())!;
    expect(m.lightModel, 3);
    expect(m.glows, isFalse);
    expect(m.flags, {'specular', 'normal'});
    expect(m.parameters['sway'], 0.4);
    expect(m.textures['mask']!.stem, 'obj_wood_n');
    expect(m.emptyTextures, {'detail'});
    expect(m.runtimeOf('sway'), 'Material - Sway Amount');
  });

  test('a values function with its fields, block and runtime names', () {
    final m = readLookMaterial({
      'emissiveFactor': [1.0, 0.5, 0.0],
      'extensions': {
        'MCSM_material': {
          'effect': 'mesh_clustered',
          'surface': 'standard',
          'lightingModel': 'diffuse',
          'values': {
            'function':
                'surfaces/9a41c2d07be35f10.glsl#values_9a41c2d07be35f10',
            'fields': ['emissiveFactor'],
          },
          'parameters': {
            'emissiveColor': [1.0, 0.5, 0.0, 1.0],
            'emissiveIntensity': 2.0,
          },
          'runtime': {'emissiveIntensity': 'Material - Emissive Intensity'},
        },
      },
    }, doc())!;
    expect(m.values, 'surfaces/9a41c2d07be35f10.glsl#values_9a41c2d07be35f10');
    expect(m.valueFields, {'emissiveFactor'});
    expect(m.parameters['emissiveIntensity'], 2.0);
    expect(m.runtimeOf('emissiveIntensity'), 'Material - Emissive Intensity');
    expect(m.runtimeOf('emissiveFactor'), isNull);
  });

  test('a D3DMesh material with its lobe and outline', () {
    final m = readLookMaterial({
      'extensions': {
        'MCSM_material': {
          'effect': 'mesh_four_lights',
          'surface': 'standard',
          'lightingModel': 'phong',
          'lobePower': 5.0,
          'outline': {
            'size': 0.02,
            'color': [0.0, 0.0, 0.0, 1.0],
          },
        },
      },
    }, doc())!;
    expect(m.effect, 'mesh_four_lights');
    expect(m.lobePower, 5.0);
    expect(m.outline!['size'], 0.02);
    expect(m.values, isNull);
    expect(m.valueFields, isEmpty);
  });

  test('a material without the extension has no description', () {
    // An S1 mesh of today, whose material holds the base colour only.
    expect(
      readLookMaterial({
        'pbrMetallicRoughness': {
          'baseColorTexture': {'index': 0},
        },
        'alphaMode': 'MASK',
      }, doc()),
      isNull,
    );
  });

  test('an unknown lighting model is refused', () {
    expect(
      () => readLookMaterial({
        'extensions': {
          'MCSM_material': {
            'effect': 'mesh_clustered',
            'surface': 'standard',
            'lightingModel': 'lambert',
          },
        },
      }, doc()),
      throwsFormatException,
    );
  });
}
