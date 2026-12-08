import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_tool/src/slice/slice_material_gltf.dart';
import 'package:test/test.dart';

// The glTF fields of D3DMesh materials from S1's material classification,
// each a glb of a slice's meshes with the records that the converter writes.

/// A glb with the JSON chunk [json] and no binary chunk.
Uint8List glb(Map<String, Object?> json) {
  var text = utf8.encode(jsonEncode(json));
  text = Uint8List.fromList([...text, ...List.filled(-text.length & 3, 0x20)]);
  final out = Uint8List(20 + text.length);
  ByteData.sublistView(out)
    ..setUint32(0, 0x46546c67, Endian.little)
    ..setUint32(4, 2, Endian.little)
    ..setUint32(8, out.length, Endian.little)
    ..setUint32(12, text.length, Endian.little)
    ..setUint32(16, 0x4e4f534a, Endian.little);
  out.setRange(20, out.length, text);
  return out;
}

/// A mesh whose one primitive draws material 0, [telltale] and [textures]
/// its records and [attributes] its streams.
Map<String, Object?> mesh(
  Map<String, Object?> telltale, {
  Map<String, Object?> textures = const {},
  List<String> attributes = const ['POSITION', 'NORMAL', 'TEXCOORD_0'],
}) => {
  'asset': {'version': '2.0'},
  'images': [
    {'uri': '../textures/obj_wood.ktx2'},
  ],
  'samplers': [
    {'magFilter': 9728, 'minFilter': 9728, 'wrapS': 10497, 'wrapT': 10497},
  ],
  'textures': [
    {'source': 0, 'sampler': 0},
  ],
  'materials': [
    {
      'name': 'obj_wood.d3dmesh#0',
      'pbrMetallicRoughness': {
        'metallicFactor': 0.0,
        'roughnessFactor': 1.0,
        'baseColorTexture': {'index': 0},
      },
      'alphaMode': 'BLEND',
      'doubleSided': false,
      'extras': {'telltale': telltale, 'textures': textures},
    },
  ],
  'meshes': [
    {
      'name': 'obj_wood.d3dmesh',
      'primitives': [
        {
          'attributes': {for (final (i, a) in attributes.indexed) a: i},
          'material': 0,
        },
      ],
      'extras': {'uvSets': <String, Object?>{}},
    },
  ],
};

/// Writes the glTF fields of [json] as `meshes/obj_wood.glb` of a slice and
/// returns its material and the document.
(Map<String, Object?>, Map<String, Object?>) write(Map<String, Object?> json) {
  final dir = Directory.systemTemp.createTempSync('d3dmesh_material');
  addTearDown(() => dir.deleteSync(recursive: true));
  File('${dir.path}/meshes/obj_wood.glb')
    ..createSync(recursive: true)
    ..writeAsBytesSync(glb(json));
  final out = <String, List<int>>{};
  final s = writeD3dMeshGltfMaterials(
    dir.path,
    write: (rel, bytes) => out[rel] = bytes,
    samplerState: (_) => 0x111,
  );
  expect(s.files, 1);
  final doc = readGlbJson(Uint8List.fromList(out['meshes/obj_wood.glb']!));
  return (((doc['materials'] as List).single as Map).cast(), doc);
}

Map<String, Object?> own(Map<String, Object?> m) =>
    ((m['extensions'] as Map)['MCSM_material'] as Map).cast();

void main() {
  test('a plain set keeps what the converter wrote', () {
    final (m, doc) = write(
      mesh({
        'mDiffuseColor': [1.0, 0.5, 0.25, 1.0],
        'mSpecularColor': [0.0, 0.0, 0.0, 1.0],
        'mAlphaMode': 1,
      }),
    );
    expect(own(m), {
      'effect': 'mesh_four_lights',
      'surface': 'standard',
      'lightingModel': 'diffuse',
      'shading': 'diffuse',
    });
    expect(m['pbrMetallicRoughness'], {
      'metallicFactor': 0.0,
      'roughnessFactor': 1.0,
      'baseColorTexture': {'index': 0},
      'baseColorFactor': [1.0, 0.5, 0.25, 1.0],
    });
    expect(m['alphaMode'], 'BLEND');
    expect(m['name'], 'obj_wood.d3dmesh#0');
    expect((m['extras'] as Map)['telltale'], isNotNull);
    expect(doc['extensionsUsed'], ['MCSM_material']);
  });

  test('the specular lobe, a blend mode, the glow and the outline', () {
    final (m, doc) = write(
      mesh({
        'mDiffuseColor': [2.0, 1.0, 1.0, 1.0],
        'mSpecularColor': [0.5, 0.5, 0.5, 1.0],
        'mSpecularPower': 20.0,
        'mfReflectivity': 0.5,
        'mAlphaMode': 5,
        'mGlowIntensity': 0.25,
        'mFlags': 0x300000,
        'mToonOutlineColor': [0.0, 0.0, 0.0, 1.0],
        'mToonOutlineInvertColor': [1.0, 1.0, 1.0, 1.0],
        'mToonOutlineSize': 2.0,
        'mToonMinZConstOutlineSize': 1.0,
        'mToonMaxZConstOutlineSize': 8.0,
      }),
    );
    final o = own(m);
    expect(o['lightingModel'], 'phong');
    expect(o['shading'], 'specular');
    expect(o['lobePower'], 5.0);
    expect(o['blend'], 'add');
    expect(o['glow'], {'factor': 0.25});
    expect(o['outline'], {
      'size': 2.0,
      'color': [0.0, 0.0, 0.0, 1.0],
      'invertColor': [1.0, 1.0, 1.0, 1.0],
      'minZSize': 1.0,
      'maxZSize': 8.0,
    });
    expect(o['exact'], {
      'baseColorFactor': [2.0, 1.0, 1.0, 1.0],
    });
    expect((m['pbrMetallicRoughness'] as Map)['baseColorFactor'], [
      1.0,
      1.0,
      1.0,
      1.0,
    ]);
    expect((m['extensions'] as Map)['KHR_materials_specular'], {
      'specularFactor': 0.5,
      'specularColorFactor': [0.5, 0.5, 0.5],
    });
    expect(doc['extensionsUsed'], ['KHR_materials_specular', 'MCSM_material']);
  });

  test('a normal map with tangents drops the environment map', () {
    final (m, doc) = write(
      mesh(
        {'mfBumpHeight': 0.5, 'mfReflectivity': 0.5},
        textures: {
          'normal': '../textures/fx_water_nm.ktx2',
          'environment': '../textures/env_forest.ktx2',
          'emissive': '../textures/obj_wood_glow.ktx2',
        },
        attributes: ['POSITION', 'NORMAL', 'TANGENT', 'TEXCOORD_0'],
      ),
    );
    expect(m['normalTexture'], {
      'index': 1,
      'scale': 0.5 * 2.6,
      'extensions': {
        'MCSM_material': {'swizzle': 'zwy'},
      },
    });
    expect(own(m).containsKey('environment'), isFalse);
    expect(m['emissiveTexture'], {'index': 2});
    expect(m['emissiveFactor'], [1.0, 1.0, 1.0]);
    expect((m['extensions'] as Map)['KHR_materials_emissive_strength'], {
      'emissiveStrength': 2.0,
    });
    expect(
      [for (final i in doc['images'] as List) (i as Map)['uri']],
      [
        '../textures/obj_wood.ktx2',
        '../textures/fx_water_nm.ktx2',
        '../textures/obj_wood_glow.ktx2',
      ],
    );
  });

  test('an environment map without a normal map', () {
    final (m, _) = write(
      mesh(
        {'mfReflectivity': 0.75},
        textures: {'environment': '../textures/env_forest.ktx2'},
      ),
    );
    expect(own(m)['environment'], {
      'texture': {'index': 1},
      'intensity': 0.75,
      'mask': <String, Object?>{},
    });
    final look = readLookMaterial(m, {
      'images': [
        {'uri': '../textures/obj_wood.ktx2'},
        {'uri': '../textures/env_forest.ktx2'},
      ],
      'textures': [
        {'source': 0},
        {'source': 1},
      ],
    })!;
    expect(look.effect, 'mesh_four_lights');
    expect(look.environment!.texture!.stem, 'env_forest');
    expect(look.environment!.intensity, 0.75);
  });
}
