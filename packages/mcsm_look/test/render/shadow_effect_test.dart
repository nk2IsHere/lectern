import 'dart:io';

import 'package:mcsm_look/src/render/builder/shadow_effect.dart';
import 'package:test/test.dart';

import '../../tool/effect_table.dart';

void main() {
  test("the builder's interface is depth/shadow.vert's", () {
    final vs = File('$effectsDir/depth/shadow.vert').readAsStringSync();
    final blocks = {
      for (final m in RegExp(
        r'#include "bodies/buffer_(\w+)\.glsl"',
      ).allMatches(vs))
        File(
          '$effectsDir/bodies/buffer_${m[1]}.glsl',
        ).readAsStringSync().split('uniform ')[1].split(' ').first,
    };
    final declared = RegExp(r'uniform (\w+) \{\}');
    expect({
      for (final m in declared.allMatches(shadowEffectInterface)) m[1],
    }, blocks);
    final textures = RegExp(r'uniform (\w*texture\w*) (\w+);');
    expect(
      [for (final m in textures.allMatches(shadowEffectInterface)) m[0]],
      [for (final m in textures.allMatches(vs)) m[0]],
    );
    expect(
      RegExp(
        r'layout\(location = (\d+)\) in (\w+) (vsi\w+);',
      ).allMatches(vs).map((m) => m[0]).toList(),
      [
        'layout(location = 0) in vec3 vsi0_TEXCOORD7;',
        'layout(location = 0) in vec4 vsi0_POSITION0;',
      ],
    );
  });
}
