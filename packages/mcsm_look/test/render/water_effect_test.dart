import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_look/src/render/builder/water_effect.dart';
import 'package:test/test.dart';

import '../../tool/effect_table.dart';

LibraryLayout _water({List<String> samplers = _samplers}) =>
    LibraryLayout.fromJson({
      'members': [
        ['p4b8cc387', 0, 1],
        ['p30d9bbdd', 1, 1],
        ['pa28179b2', 2, 1],
        ['p70d8ec01', 4, 3],
        ['pf49625b5Uv0', 8, 4],
        ['pdeb20216Uv0', 12, 4],
        ['p91bb20a5Uv0', 16, 4],
      ],
      'samplers': samplers,
      'rows': 5,
      'needs': ['uv1'],
    });

const _samplers = ['pb9071b79', 'diffuseTexture'];

void main() {
  test('water is told by its textures and its two layers of waves', () {
    expect(waterSurface(_water()), isTrue);
    expect(waterSurface(_water(samplers: ['diffuseTexture'])), isFalse);
  });

  test("the block has the words of the surface's own members", () {
    final layout = _water();
    const values = WaterValues(depth: 5, glitter: 9);
    final block = waterBlock(layout, values);
    expect(waterBlock(layout, values), same(block));
    final words = Uint32List.sublistView(block);
    int word(String name) =>
        words[waterMembers.indexWhere((names) => names.contains(name))];
    expect(word('p7a0ec328'), 255);
    expect((word('p4b8cc387'), word('p30d9bbdd')), (0, 1));
    expect((word('pf49625b5Uv0'), word('p70d8ec01')), (8, 4));
    final floats = Float32List.sublistView(block);
    expect((floats[20], floats[27]), (5, 9));

    // The five rows of words, then the two of the look.
    final text = File('$effectsDir/bodies/look_water.glsl').readAsStringSync();
    expect(waterMembers.length, lessThanOrEqualTo(20));
    expect(
      [
        for (final m in RegExp(
          r'^  (uvec4|vec4) \w+;',
          multiLine: true,
        ).allMatches(text))
          m[1],
      ],
      [for (var i = 0; i < 5; i++) 'uvec4', 'vec4', 'vec4'],
    );
    expect(text, contains('uvec4 data[$waterRows]'));
  });
}
