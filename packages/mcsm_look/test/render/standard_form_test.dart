import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_look/src/render/builder/clustered_effect.dart';
import 'package:mcsm_look/src/render/builder/lit_effect.dart';
import 'package:mcsm_look/src/render/materials/standard_form.dart';
import 'package:test/test.dart';

const _doc = {
  'textures': [
    {'source': 0},
    {'source': 1},
    {'source': 2},
    {'source': 3},
  ],
  'images': [
    {'uri': '../textures/eyes.ktx2'},
    {'uri': '../textures/eyes_glow.ktx2'},
    {'uri': '../textures/room.ktx2'},
    {'uri': '../textures/eyes_changed.ktx2'},
  ],
};

LookMaterial _custom({
  required Map<String, int> textures,
  required Map<String, Object?> parameters,
  Map<String, String> runtime = const {},
  List<String> empty = const [],
  String? alphaMode,
}) => readLookMaterial({
  'alphaMode': ?alphaMode,
  'pbrMetallicRoughness': {
    'baseColorTexture': {'index': 0},
  },
  'extensions': {
    'MCSM_material': {
      'effect': 'mesh_clustered',
      'surface': 'surfaces/0123456789abcdef.glsl#surface_0123456789abcdef',
      'lightingModel': 'phongGloss',
      'glow': <String, Object?>{},
      'flags': ['reflects'],
      'parameters': parameters,
      'conversions': {'emissiveColor': 'gamma', 'pd08e4f69': 'gamma'},
      'textures': {
        for (final MapEntry(:key, :value) in textures.entries)
          key: {'index': value},
      },
      'emptyTextures': empty,
      'runtime': runtime,
    },
  },
}, _doc)!;

/// The set of a character's eyes.
LookMaterial _eyes({double intensity = 0, List<String> empty = const []}) =>
    _custom(
      textures: {
        'diffuseTexture': 0,
        if (empty.isEmpty) 'emissiveTexture': 1,
        'environmentMap': 2,
      },
      empty: empty,
      parameters: {
        'emissiveColor': [1.0, 0.5, 0.0],
        'emissiveIntensity': intensity,
        'pd08e4f69': [1.0, 1.0, 1.0],
        'pb3dfabd6': 0.0,
      },
      runtime: {
        'diffuseTexture': 'Eyes - Texture',
        'emissiveTexture': 'Eyes - Glow Texture',
        'emissiveIntensity': 'Eyes - Glow',
      },
    );

/// A character that changes to a second texture.
LookMaterial _changing(Map<String, double> values) => _custom(
  textures: {'diffuseTexture': 0, 'p603e2e34': 3, 'p448d5171': 2},
  parameters: {
    for (final name in [
      'pd73d8f11', 'p102cad2d', 'p52dc4cc6', 'p8f04ec23', 'p7df158bc', //
      'pbbb3676c', 'pa7b5b6b3', 'p97c53fe7', 'pc7732e83', 'pb056d5ca',
      'pd7ee326a', 'p7df158bcInput', 'p70b69e37', 'emissiveIntensity',
    ])
      name: values[name] ?? 0.0,
    'p069a457a': [0.0, 0.0, 1.0],
    'emissiveColor': [1.0, 1.0, 1.0],
    'pd08e4f69': [1.0, 1.0, 1.0],
  },
  runtime: {'pbbb3676c': 'Change', 'pd73d8f11': 'Change Red'},
);

Object? _none(String key) => null;

/// The standard block of [form] with the values of an agent.
Uint8List _block(StandardForm form, [Map<String, double> agent = const {}]) =>
    standardBlock(
      form.material,
      values: standardValues(
        form.material,
        form.values.run,
        agent: (member) => switch (agent[form.material.runtimeOf(member)]) {
          final v? => [v],
          null => null,
        },
      ),
    );

void main() {
  const key = ProgramKey(0, 0, envLighting | cinLighting, '', 0);

  test('the material of an eye takes the light of a look', () {
    final form = standardFormsOf(_eyes())!.formAt(0)!;
    final m = form.material;
    expect(litDraws(key, _eyes(), const SurfaceValues(), 0), isFalse);
    expect(litDraws(key, m, const SurfaceValues(), 0), isTrue);
    expect(clusteredMaterial(m), isTrue);
    expect(m.base!.stem, 'eyes');
    expect(m.runtimeOf('baseColorTexture'), 'Eyes - Texture');
    expect(m.runtimeOf('emissiveTexture'), 'Eyes - Glow Texture');
  });

  test('the light of an eye itself stays', () {
    final still = _block(standardFormsOf(_eyes())!.formAt(0)!);
    expect(still.buffer.asFloat32List(0, 11), [
      1, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, //
    ]);
    final form = standardFormsOf(_eyes(intensity: 2))!.formAt(0)!;
    final glowing = _block(form).buffer.asFloat32List();
    expect(glowing[8], 2);
    expect(glowing[9], 1);
    expect(glowing[10], 0);
    expect(form.material.emissive!.stem, 'eyes_glow');
    final bits = glowing.buffer.asUint32List()[16];
    expect(bits & StandardBits.emissive, isNot(0));
    expect(bits & StandardBits.glowEmissive, isNot(0));
    // The game makes an eye glow by a property of its agent.
    final played = _block(standardFormsOf(_eyes())!.formAt(0)!, {
      'Eyes - Glow': 3,
    });
    expect(played.buffer.asFloat32List()[8], 3);
  });

  test('an eye without a texture of its light reads black there', () {
    final m = standardFormsOf(
      _eyes(empty: ['emissiveTexture']),
    )!.formAt(0)!.material;
    expect(m.emissive!.stem, '');
    expect(clusteredMaterial(m), isTrue);
  });

  test('one alpha for a whole surface is the opacity of its form', () {
    final m = _custom(
      alphaMode: 'MASK',
      textures: {'diffuseTexture': 0, 'environmentMap': 2},
      parameters: {
        'alphaRef': 0.02,
        'pa5e58d3cInput': 1.0,
        'emissiveColor': [0.0, 0.0, 0.0],
        'emissiveIntensity': 0.0,
        'pb3dfabd6': 0.0,
      },
      runtime: {'pa5e58d3cInput': 'Opacity'},
    );
    final form = standardFormsOf(m)!.formAt(0)!;
    expect(litDraws(key, form.material, const SurfaceValues(), 3), isTrue);
    final block = _block(form, {'Opacity': 0.25});
    expect(block.buffer.asFloat32List()[3], 0.25);
    expect(block.buffer.asFloat32List()[12], closeTo(0.02, 1e-6));
    final bits = block.buffer.asUint32List()[16];
    expect(bits & StandardBits.alphaTest, isNot(0));
    expect(bits & StandardBits.alphaBase, 0);
  });

  test('a character has a form before and after it changes', () {
    final forms = standardFormsOf(_changing(const {}))!;
    expect(forms.keys, containsAll(['Change', 'Change Red']));
    int at(Map<String, double> agent) => forms.restAt((k) => agent[k]);
    expect(at({}), 0);
    expect(at({'Change': 1}), 1);
    expect(at({'Change': 0.5}), -1);
    expect(at({'Change Red': 0.5}), -1);
    expect(forms.formAt(0)!.material.base!.stem, 'eyes');
    expect(forms.formAt(1)!.material.base!.stem, 'eyes_changed');
    expect(forms.formAt(-1), isNull);
    final noise = standardFormsOf(_changing({'p8f04ec23': 0.1}))!;
    expect(noise.restAt(_none), -1);
  });

  test('another surface has no form', () {
    expect(
      standardFormsOf(
        _custom(
          textures: {'diffuseTexture': 0, 'environmentMap': 2},
          parameters: {'scrollSpeed': 1.0},
        ),
      ),
      isNull,
    );
    final standard = standardFormsOf(_eyes())!.formAt(0)!.material;
    expect(standardFormsOf(standard), isNull);
  });
}
