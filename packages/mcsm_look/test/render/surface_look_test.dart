import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_look/src/render/builder/lit_effect.dart';
import 'package:test/test.dart';

import '../../tool/effect_table.dart';

LookMaterial _material({
  String shading = 'diffuse',
  String surface = 'standard',
  bool blended = false,
}) => readLookMaterial({
  if (blended) 'alphaMode': 'BLEND',
  'extensions': {
    'MCSM_material': {
      'effect': 'mesh_clustered',
      'surface': surface,
      'lightingModel': 'phong',
      'shading': shading,
    },
  },
}, {})!;

/// The rows of a uniform block with [members] in the std140 layout.
int _rows(String members) {
  var at = 0;
  for (final m in RegExp(
    r'^  (\w+) \w+(?:\[(\d+)\])?;',
    multiLine: true,
  ).allMatches(members)) {
    final n = int.tryParse(m[2] ?? '');
    final (size, align) = switch (m[1]!) {
      'float' || 'uint' => (4, 4),
      'vec2' => (8, 8),
      'vec3' => (12, 16),
      'vec4' => (16, 16),
      'mat4' => (64, 16),
      final t => throw StateError(t),
    };
    at = (at + align - 1) ~/ align * align + size * (n ?? 1);
  }
  return (at + 15) ~/ 16;
}

const _bits = [
  SurfaceBits.brightRoughness,
  SurfaceBits.metalness,
  SurfaceBits.subsurface,
  SurfaceBits.emissive,
  SurfaceBits.darkRoughness,
  SurfaceBits.relief,
  SurfaceBits.emissiveFrom,
];

void main() {
  final glsl = File('$effectsDir/bodies/lit_material.glsl').readAsStringSync();

  test('the values take bits that the standard block leaves at zero', () {
    final used = {
      // The field word up to the environment's sphere mask.
      16: 0xffffff,
      // Two bits for the UV set of each of the five texture fields.
      17: 0x3ff,
      // Two slots of four bits and the overflow bit.
      19: 0x1ff,
    };
    void take(int word, int mask) {
      expect(used[word]! & mask, 0);
      used[word] = used[word]! | mask;
    }

    for (final (word, bit, count) in _bits) {
      expect(bit + count, lessThanOrEqualTo(32));
      take(word, ((1 << count) - 1) << bit);
    }
    take(16, SurfaceBits.inverted);
    take(16, SurfaceBits.noGlow);
    take(16, SurfaceBits.area);
    final (word, bit, count) = SurfaceBits.glassShadow;
    take(word, ((1 << count) - 1) << bit);
    take(16, SurfaceBits.glass);
  });

  test('lit_material.glsl reads the bits as they are packed', () {
    final reads = {
      for (final m in RegExp(
        r'litBits\((y|w), (\d+), (\d+)\)',
      ).allMatches(glsl))
        (m[1] == 'y' ? 17 : 19, int.parse(m[2]!), int.parse(m[3]!)),
    };
    expect(reads, _bits.toSet());
    expect(glsl, contains('LIT_INVERTED = ${SurfaceBits.inverted}u'));
    expect(glsl, contains('LIT_NO_GLOW = ${SurfaceBits.noGlow}u'));
    expect(glsl, contains('LIT_AREA = ${SurfaceBits.area}u'));
    expect(glsl, contains('LIT_GLASS = ${SurfaceBits.glass}u'));
    expect(glsl, contains('metal * ${GlassValues.mostReflectance}'));
    final draw = File('$effectsDir/mesh/mesh_lit.frag').readAsStringSync();
    expect(draw, contains('25, 7) * ${GlassValues.mostRefraction} / 1080.0'));
    expect(glsl, contains('* ${SurfaceValues.mostEmissive}'));
  });

  test('glass.vert reads the share of the shadow as it is packed', () {
    final (word, bit, count) = SurfaceBits.glassShadow;
    expect(word, 16);
    expect(
      File('$effectsDir/depth/glass.vert').readAsStringSync(),
      contains('bitfieldExtract(Standard.bits.x, $bit, $count)'),
    );
  });

  test('a block without values keeps its bytes', () {
    final block = Uint8List(standardBlockRows * 16);
    SurfaceBits.pack(
      const SurfaceValues(brightRoughness: 0, darkRoughness: 0),
      block,
    );
    expect(block, everyElement(0));
    SurfaceBits.pack(
      const SurfaceValues(
        brightRoughness: 1,
        darkRoughness: 0,
        inverted: true,
        emissiveArea: [0, 0.5, 1, 1],
      ),
      block,
    );
    final words = block.buffer.asUint32List();
    expect(words[17], 0xff << 10);
    expect(words[16], SurfaceBits.inverted | SurfaceBits.area);
    // The two numbers of 12 bits that litEmits reads.
    final floats = block.buffer.asFloat32List();
    final x = floats[SurfaceBits.areaX].toInt();
    final y = floats[SurfaceBits.areaY].toInt();
    expect((x & 4095, x >> 12), (0, 4095));
    expect((y & 4095, y >> 12), (2048, 4095));
  });

  test('a form of mesh_lit stands for a material without any more', () {
    final m = _material();
    expect(litFormOf(m, const SurfaceValues()), 1);
    expect(litFormOf(_material(blended: true), const SurfaceValues()), 0);
    expect(litFormOf(m, const SurfaceValues(metalness: 0.4)), 1);
    expect(litFormOf(m, const SurfaceValues(subsurface: 0.1)), 2);
    for (final v in const [
      SurfaceValues(mixed: true),
      SurfaceValues(inverted: true),
      SurfaceValues(emissive: 1),
      SurfaceValues(emissiveArea: [0, 0, 1, 1]),
      SurfaceValues(glass: GlassValues(reflectance: 0, refraction: 8)),
    ]) {
      expect(litFormOf(m, v), 0);
    }
    expect(
      File('$effectsDir/mesh/mesh_lit.frag').readAsStringSync(),
      contains('constant_id = 9) const float FORM = 0.0; // values 0 1 2'),
    );
  });

  test('the range of a texture is where the normal map leaves room', () {
    final block = Uint8List(standardBlockRows * 16);
    SurfaceBits.pack(
      const SurfaceValues(brightRoughness: 0, darkRoughness: 0),
      block,
      range: (dark: 0.25, bright: 0.75),
    );
    final floats = block.buffer.asFloat32List();
    // Four rows of values and one of bits come before the transforms, of two
    // rows for each field.
    const row = (5 + 1 * 2 + 1) * 4;
    expect((SurfaceBits.dark, SurfaceBits.bright), (row + 2, row + 3));
    expect((floats[row + 2], floats[row + 3]), (0.25, 0.75));
    // An atlas has no range of its own.
    block.fillRange(0, block.length, 0);
    SurfaceBits.pack(
      const SurfaceValues(brightRoughness: 0, darkRoughness: 0, mixed: true),
      block,
      range: (dark: 0.25, bright: 0.75),
    );
    expect((floats[row + 2], floats[row + 3]), (0, -1));
    expect(
      glsl,
      contains('standardTransform(STANDARD_FIELD_NORMAL * 2 + 1).zw'),
    );
  });

  test('glass has its values in the place of the metalness and the leaf', () {
    final block = Uint8List(standardBlockRows * 16);
    SurfaceBits.pack(
      const SurfaceValues(
        brightRoughness: 0,
        darkRoughness: 0,
        metalness: 1,
        subsurface: 1,
        glass: GlassValues(reflectance: 0, refraction: 8),
      ),
      block,
    );
    final words = block.buffer.asUint32List();
    expect(words[16], SurfaceBits.glass);
    expect(words[17], 0x7f << 25);
  });

  test("the light's rows are the members of look_values.glsl", () {
    final text = File('$effectsDir/bodies/look_values.glsl').readAsStringSync();
    final shipped = File(
      '$effectsDir/bodies/buffer_scene.glsl',
    ).readAsStringSync();
    String body(String s) =>
        s.substring(s.indexOf('{') + 1, s.lastIndexOf('}'));
    final own = body(text);
    expect(_rows(own), _rows(body(shipped)));
    final at = [
      for (final m in RegExp(r'vec4 look\w+;').allMatches(own))
        _rows(own.substring(0, m.start)),
    ];
    expect(at, SurfaceLight.rows);

    final scene = Float32List(_rows(own) * 4);
    (SurfaceLight()
          ..ambient = const [2, 3, 4]
          ..sun = 5
          ..cells = 16
          ..airEnd = 150
          ..airSky = 0.5
          ..caustics = 4
          ..causticCells = 8
          ..causticsBelow = 1
          ..water = const [2, 1, 0]
          ..waterDepth = 2
          ..bloomFrom = 7)
        .write(scene);
    expect(scene.sublist(4, 8), [2, 3, 4, 1]);
    expect(scene.sublist(76, 80), [5, 1, 1, 16]);
    expect(scene[93], 7);
    final last = own.substring(own.indexOf('float sMaterialSceneTime'));
    expect(
      [for (final m in RegExp(r'float (\w+);').allMatches(last)) m[1]],
      ['sMaterialSceneTime', 'lookAirEnd', 'lookAirSky', 'lookWaterDepth'],
    );
    expect(SurfaceLight.airAt, _rows(own) * 4 - 3);
    expect(scene.sublist(96), [0, 150, 0.5, 2]);
    final words = Uint32List.sublistView(scene);
    // The characters' shade of 0.35 in two levels, whose 63 stands for 1.
    expect(words[SurfaceLight.skinAt], 89 | 2 << 8 | 63 << 16 | 63 << 24);
    // The glowing blocks on characters are in the upper half of a byte.
    final blocks = Float32List(120);
    (SurfaceLight()..faceBlocks = 0.6).write(blocks);
    expect(
      Uint32List.sublistView(blocks)[SurfaceLight.skinAt] >> 8 & 255,
      2 | 9 << 4,
    );
    expect(
      _rows(own.substring(0, own.indexOf('float lookMirror;'))) * 4 - 1,
      SurfaceLight.skinAt,
    );
    expect(own, matches(r'vec3 sShadowColor;[^;]*uint lookSkin;'));
    expect(SurfaceLight.mirrorAt, SurfaceLight.skinAt + 1);
    // The key light's factors and the rigs', whose 63 stands for 1.
    expect(own, matches(r'float lookMirror;[^;]*uint lookSun;'));
    expect(words[SurfaceLight.sunAt], 0x3f808080);
    scene[SurfaceLight.skinAt] = 0;
    scene[SurfaceLight.sunAt] = 0;
    expect(scene.sublist(8, 70), everyElement(0));
    // The strength, the cells, the speed and the share under water.
    expect(words[SurfaceLight.waterAt], 0x7e4080ff);
    // The colour's factors and the occlusion, whose 63 stands for 1.
    expect(words[SurfaceLight.waterAt + 1], 0x3f0080ff);
    final water = own.indexOf('uint lookCaustics;');
    expect(own.indexOf('uint lookWater;'), greaterThan(water));
    expect(
      _rows('${own.substring(0, water)}\n  vec4 next;'),
      SurfaceLight.waterAt ~/ 4 + 2,
    );
    expect(scene.sublist(72, 76), everyElement(0));
  });

  test('a blended surface takes the air by its blend mode', () {
    const lit = ProgramKey(0, 0, envLighting, '', 0);
    final glass = _material(blended: true);
    expect(airDraws(lit, glass, 1), isTrue);
    expect(airDraws(lit, glass, 6), isFalse);
    expect(airDraws(const ProgramKey(0, 0, 0, '', 0), glass, 1), isFalse);
    expect(
      [
        for (final m in [1, 5, 8, 6]) airBlend(m),
      ],
      [1, 2, 2, 0],
    );
    expect(takesAir('mesh/mesh_lit.LIGHTMAP_1.AIR_1.frag'), isTrue);
    expect(takesAir('particle/particle.AIR_2.frag'), isTrue);
    expect(takesAir('mesh/mesh_lit.LIGHTMAP_1.frag'), isFalse);
    expect(takesAir(null), isFalse);
  });

  test('a look lights the standard surfaces under the local lights', () {
    const values = SurfaceValues();
    const lit = ProgramKey(0, lgtTexture, envLighting | envKeyLight, '', 0);
    bool draws(
      LookMaterial m, {
      ProgramKey key = lit,
      SurfaceValues v = values,
      int blend = 0,
    }) => litDraws(key, m, v, blend);
    expect(draws(_material()), isTrue);
    expect(draws(_material(shading: 'unlit')), isFalse);
    expect(draws(_material(surface: 'surfaces/a.glsl#a')), isFalse);
    expect(draws(_material(), v: const SurfaceValues(shipped: true)), isFalse);
    // A character in a cinematic rig, and one that no local light reaches.
    const rig = ProgramKey(
      0,
      skinningOn | skinningCompute,
      envLighting | cinLighting,
      '',
      0,
    );
    expect(draws(_material(), key: rig), isTrue);
    expect(
      draws(_material(), key: const ProgramKey(0, 0, cinLighting, '', 0)),
      isTrue,
    );
    expect(draws(_material(), key: const ProgramKey(0, 0, 0, '', 0)), isFalse);
    // A blended material needs an entry, an opaque one that fades none.
    expect(draws(_material(), blend: 1), isTrue);
    expect(draws(_material(), blend: 5), isFalse);
    final glass = _material(blended: true);
    expect(draws(glass, blend: 1), isFalse);
    expect(
      draws(glass, v: const SurfaceValues(listed: true), blend: 1),
      isTrue,
    );
  });
}
