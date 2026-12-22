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
    for (final m in RegExp(r'highp vec4 (\w+);').allMatches(params)) m[1]!,
  ];

  test('the values are in members that the shipped programs leave out', () {
    int at(String member, int part) => members.indexOf(member) * 4 + part;
    expect(SunlitMembers.first, at('fog_params', 2));
    expect(SunlitMembers.second, at('fog_params', 3));
    expect(SunlitMembers.dark, at('cc_params', 1));
    expect(SunlitMembers.bright, at('cc_params', 2));
    expect(SunlitMembers.third, at('cc_params', 3));
    for (final file in ['bodies/four_lights', 'bodies/four_lights_surface']) {
      final text = File('$effectsDir/$file.glsl').readAsStringSync();
      expect(
        RegExp(r'fog_params\.(\w+)').allMatches(text).map((m) => m[1]),
        everyElement(anyOf('x', 'y')),
      );
      expect(
        RegExp(r'cc_params\.(\w+)').allMatches(text).map((m) => m[1]),
        everyElement('x'),
      );
    }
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
    expect(block[SunlitMembers.third], 63);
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
    ]) {
      expect(body, contains(part));
    }
  });

  test("the light's block has the rows that the builder writes", () {
    final block = body.split('uniform Sunlit {')[1].split('}')[0];
    var rows = 0;
    for (final m in RegExp(r'vec4 \w+(?:\[(\d)\])?;').allMatches(block)) {
      rows += int.parse(m[1] ?? '1');
    }
    expect(rows, 13);
  });
}
