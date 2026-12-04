import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_tool/src/slice/material_gltf.dart';
import 'package:test/test.dart';

// The switches of a draw that the writer takes from a material's chain and
// record, read back by readLookMaterial as the builder reads them.

String key(String name) => symbolConcat('0' * 16, name);

Map<String, Object?> record({
  List<int> channels = const [0, 0],
  Map<String, String> runtime = const {},
  String? legacyBlend,
}) => {
  'key': '__T3MaterialData__',
  'resource': '0000000000000001',
  'name': '0000000000000002',
  'runtime': runtime,
  'flags': 0,
  'legacyBlend': ?legacyBlend,
  'slots': {
    '0': {
      'parameters': <Object?>[],
      'textures': <Object?>[],
      'transforms': <Object?>[],
      'preShaders': <Object?>[],
      'passes': [
        {'pass': 0, 'blend': 0, 'crc': '00000000000000aa'},
      ],
      'channels': channels,
      'shaderInputs': [0, 0],
      'flags': 0,
      'rows': [4, 4],
      'inputs': 0,
    },
  },
};

/// [r] written with the chain [keys], no body (a translated program), and
/// read back.
LookMaterial written(
  Map<String, Object?> r,
  Map<String, Object?> keys, {
  bool backFaces = false,
}) {
  final g = gltfMaterial(
    MaterialSource(
      record: r,
      material: T3Material.fromRecord(r),
      chain: (k) => keys[k] ?? keys[key(k)],
      body: (_) => null,
      texture: (_) => null,
      name: (k) => k == key('Material - Visible') ? 'Material - Visible' : null,
      backFaces: (crc) => backFaces && crc == '00000000000000aa',
    ),
  )!;
  return readLookMaterial(g.fields, const {})!;
}

void main() {
  test('a material with the chain defaults', () {
    final m = written(record(), {});
    expect(m.surface, 'translated');
    expect(m.blendMode, 0);
    expect(m.lightModel, 3);
    expect(m.doubleSided, isFalse);
    expect(m.rimLight, isFalse);
    expect(m.visible, isTrue);
    expect(m.castsShadow, isTrue);
    expect(m.glows, isFalse);
    expect(m.runtime, isEmpty);
    expect(m.twoSidedLighting, isFalse);
  });

  test("a main pass whose programs read the face's side", () {
    expect(written(record(), {}, backFaces: true).twoSidedLighting, isTrue);
  });

  test('the chain switches and their runtime names', () {
    final m = written(
      record(
        runtime: {
          key('Material - Visible'): key('Material - Visible'),
          key('Material - Shadow Cast Enable'): '00000000000000c1',
        },
        legacyBlend: '00000000000000b1',
      ),
      {
        'Material - Blend Mode': 8,
        'Material - Light Model': 8,
        'Material - Double Sided': true,
        'Material - Light Rim Enable': true,
        'Material - Visible': false,
        'Material - Shadow Cast Enable': false,
      },
    );
    expect(m.blendMode, 8);
    expect(m.lightModel, 8);
    expect(m.doubleSided, isTrue);
    expect(m.rimLight, isTrue);
    expect(m.visible, isFalse);
    expect(m.castsShadow, isFalse);
    expect(m.runtimeOf('visible'), 'Material - Visible');
    expect(m.runtimeOf('shadowCast'), '00000000000000c1');
    expect(m.runtimeOf('blend'), '00000000000000b1');
  });

  test('the glow follows the compiled material', () {
    // Channel bit 9 lets the material write the glow target.
    expect(written(record(channels: [0x200, 0]), {}).glows, isTrue);
    expect(written(record(), {}).glows, isFalse);
  });
}
