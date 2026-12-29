import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';

import '../../tool/effect_table.dart';

void main() {
  final body = File('$effectsDir/bodies/sunlit.glsl').readAsStringSync();
  final params = File(
    '$effectsDir/bodies/four_lights_params.glsl',
  ).readAsStringSync();
  final members = [
    for (final m in RegExp(r'const uint M_(\w+) =').allMatches(params))
      m[1]!.toLowerCase(),
  ];

  test('the values are in members that the shipped programs leave out', () {
    int at(String member, int part) => members.indexOf(member) * 4 + part;
    expect(SunlitMembers.first, at('fog_params', 2));
    expect(SunlitMembers.second, at('fog_params', 3));
    expect(SunlitMembers.dark, at('aux', 3));
    expect(SunlitMembers.bright, at('spec_color', 3));
    expect(SunlitMembers.third, at('diffuse_color', 3));
    for (final file in ['bodies/four_lights', 'bodies/four_lights_surface']) {
      final text = File('$effectsDir/$file.glsl').readAsStringSync();
      for (final (member, free) in [
        ('fog_params', 'zw'),
        ('aux', 'w'),
        ('spec_color', 'wa'),
        ('diffuse_color', 'wa'),
      ]) {
        final row = 'materialRow\\(M_${member.toUpperCase()}\\)';
        for (final m in RegExp('$row\\.(\\w+)').allMatches(text)) {
          expect(m[1], isNot(matches('[$free]')), reason: '$file ${m[0]}');
        }
      }
    }
    // The rows that the lighting of an object writes after the constants.
    final lit = members.sublist(
      members.indexOf('sh0'),
      members.indexOf('light_sb') + 1,
    );
    for (final at in [
      SunlitMembers.first,
      SunlitMembers.second,
      SunlitMembers.dark,
      SunlitMembers.bright,
      SunlitMembers.third,
    ]) {
      expect(lit, isNot(contains(members[at ~/ 4])));
    }
  });

  test('lava outshines its shadow and a lamp does not', () {
    bool of(double emissive) {
      final block = Float32List(members.length * 4);
      SunlitMembers.write(SurfaceValues(emissive: emissive), block);
      return SunlitMembers.outshines(block);
    }

    expect(of(0), isFalse);
    expect(of(1.8), isFalse);
    expect(of(2), isTrue);
    expect(of(SurfaceValues.mostEmissive), isTrue);
  });

  test('a number holds its values exactly', () {
    final block = Float32List(members.length * 4);
    SunlitMembers.write(
      const SurfaceValues(
        brightRoughness: 1,
        darkRoughness: 1,
        metalness: 1,
        subsurface: 1,
        emissive: SurfaceValues.mostEmissive,
        emissiveFrom: 1,
        relief: 1,
      ),
      block,
      range: (dark: 0.25, bright: 0.75),
      character: true,
    );
    expect(block[SunlitMembers.first], (1 << 23) - 1);
    expect(block[SunlitMembers.second], (1 << 20) - 1);
    expect(block[SunlitMembers.third], 1023);
    expect(block[SunlitMembers.dark], 0.25);
    expect(block[SunlitMembers.bright], 0.75);
    expect(block.where((v) => v != 0), hasLength(5));
    for (final part in [
      'float(a & 255u)',
      '(a >> 8u) & 255u',
      '(a >> 16u) & 127u',
      'float(b & 127u)',
      '(b >> 7u) & 255u',
      '(b >> 15u) & 31u',
      'float(c & 31u)',
      '(c & 32u)',
      '(c >> 6u) & 15u',
    ]) {
      expect(body, contains(part));
    }
  });

  test('the form follows what a set has beyond its base texture', () {
    SunlitForm of(
      SurfaceValues v, {
      bool character = false,
      Map<String, int> on = const {},
    }) {
      final block = Float32List(members.length * 4);
      SunlitMembers.write(v, block, character: character);
      for (final MapEntry(key: member, value: part) in on.entries) {
        block[members.indexOf(member) * 4 + part] = 1;
      }
      return SunlitMembers.formOf(block);
    }

    const stone = SurfaceValues(), leaves = SurfaceValues(subsurface: 0.6);
    expect(of(stone), SunlitForm.block);
    expect(of(stone, on: {'mode': 0}), SunlitForm.block);
    expect(of(const SurfaceValues(subsurface: 0.2)), SunlitForm.block);
    expect(of(leaves), SunlitForm.plant);
    expect(of(stone, character: true), SunlitForm.person);
    expect(of(stone, character: true, on: {'mode': 1}), SunlitForm.person);
    expect(of(stone, character: true, on: {'mode': 0}), SunlitForm.any);
    expect(of(const SurfaceValues(emissive: 1)), SunlitForm.any);
    for (final on in [
      {'mode': 1},
      {'aux': 0},
      {'detail_move': 3},
    ]) {
      expect(of(stone, on: on), SunlitForm.any, reason: '$on');
    }
    final text = File('$effectsDir/mesh/mesh_sunlit.frag').readAsStringSync();
    expect(text, contains('// static FORM 0 1 2 3'));
    expect(SunlitForm.values, hasLength(4));
  });

  test("the light's block has the rows that the builder writes", () {
    final block = body.split('uniform Sunlit {')[1].split('}')[0];
    var rows = 0;
    for (final m in RegExp(r'vec4 \w+(?:\[(\d)\])?;').allMatches(block)) {
      rows += int.parse(m[1] ?? '1');
    }
    expect(rows, 21);
  });

  group('what draws over the opaque sets', () {
    final over = File('$effectsDir/bodies/sunlit_over.glsl').readAsStringSync();

    test('water and glass have their values in the same members', () {
      final block = Float32List(members.length * 4);
      OverMembers.writeWater(
        const WaterValues(
          depth: 32,
          waves: 4,
          scale: 4,
          refraction: 1,
          glitter: 16,
          roughness: 1,
          texture: 1,
          deep: 1,
        ),
        block,
      );
      expect(block[SunlitMembers.first], (1 << 23) - 1);
      expect(block[SunlitMembers.second], (1 << 23) - 1);
      expect(block[SunlitMembers.third], (1 << 16) - 1);
      OverMembers.writeWater(
        const WaterValues(texture: 0, deep: 0, streams: true),
        block,
      );
      expect(block[SunlitMembers.third], 1 << 16);
      for (final part in [
        'float(a & 255u) / 255.0 * 32.0',
        '(a >> 8u) & 255u) / 255.0 * 4.0',
        '(a >> 16u) & 127u) / 127.0 * 4.0',
        'float(b & 255u) / 255.0;',
        '(b >> 8u) & 127u) / 127.0 * 16.0',
        '(b >> 15u) & 255u) / 255.0;',
        'float(c & 255u) / 255.0;',
        '(c >> 8u) & 255u) / 255.0;',
        '(c & 65536u) != 0u;',
      ]) {
        expect(over, contains(part));
      }
      block.fillRange(0, block.length, 0);
      OverMembers.writeGlass(
        const GlassValues(reflectance: 0.125, refraction: 5),
        block,
      );
      expect(block[SunlitMembers.dark], 0.125);
      expect(block[SunlitMembers.bright], 0);
      // The front of a gem is a pane without values of its own.
      OverMembers.writeGlass(null, block);
      expect(block[SunlitMembers.dark], inInclusiveRange(0.05, 0.25));
      expect(block[SunlitMembers.bright], isNegative);
      final pane = File(
        '$effectsDir/mesh/mesh_sunlit_over.frag',
      ).readAsStringSync();
      expect(pane, contains('f0 = materialRow(M_AUX).w'));
      expect(pane, contains('gem = materialRow(M_SPEC_COLOR).w < 0.0'));
      // The copy of the opaque scene is wrong at another place than that of the
      // pixel when a second pane is between them.
      expect(
        pane.split('#elif KIND == 1 ')[1].split('sunlitValues()')[0],
        isNot(contains('bent')),
      );
    });

    test('the block of the view has the rows that the builder writes', () {
      final block = over.split('uniform SunlitView {')[1].split('}')[0];
      expect(RegExp(r'vec4 \w+;').allMatches(block), hasLength(7));
    });
  });

  test('the triangles of a primitive come from its file', () {
    final json = utf8.encode(
      jsonEncode({
        'accessors': [
          {'bufferView': 0, 'componentType': 5126, 'count': 3, 'type': 'VEC3'},
          {
            'bufferView': 1,
            'componentType': 5123,
            'count': 3,
            'type': 'SCALAR',
          },
        ],
        'bufferViews': [
          {'buffer': 0, 'byteLength': 36},
          {'buffer': 0, 'byteOffset': 36, 'byteLength': 6},
        ],
        'meshes': [
          {
            'primitives': [
              {
                'attributes': {'POSITION': 0},
                'indices': 1,
              },
            ],
          },
        ],
      }),
    );
    final file = File('${Directory.systemTemp.createTempSync().path}/a.glb');
    addTearDown(() => file.parent.deleteSync(recursive: true));
    file.writeAsBytesSync([
      ...Uint32List.fromList([
        0x46546c67, 2, 0, json.length, 0x4e4f534a, //
      ]).buffer.asUint8List(),
      ...json,
      ...Uint32List.fromList([44, 0x004e4942]).buffer.asUint8List(),
      ...Float32List.fromList([0, 0, 0, 1, 0, 0, 0, 1, 0]).buffer.asUint8List(),
      ...Uint16List.fromList([2, 0, 1]).buffer.asUint8List(),
    ]);
    final glb = GlbSource.read(file.path);
    expect(glb.cornersOf(0), [0, 1, 0, 0, 0, 0, 1, 0, 0]);
    expect(glb.cornersOf(1), isNull);
  });
}
