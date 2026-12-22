import 'dart:io';

import 'package:mcsm_look/src/render/builder/gbuffer_effect.dart';
import 'package:mcsm_look/src/render/builder/glass_shadow.dart';
import 'package:mcsm_look/src/render/builder/shadow_effect.dart';
import 'package:test/test.dart';

import '../../tool/effect_table.dart';

void main() {
  test("the glass draw's interface is its stages'", () {
    final vs = File('$effectsDir/depth/glass.vert').readAsStringSync();
    final fs = File('$effectsDir/depth/glass.frag').readAsStringSync();
    final declared = RegExp(r'uniform (\w+) \{');
    expect(
      {for (final m in declared.allMatches(glassVertexInterface)) m[1]},
      {
        for (final m in RegExp(r'#include "bodies/(\w+)\.glsl"').allMatches(vs))
          ...declared
              .allMatches(
                File('$effectsDir/bodies/${m[1]}.glsl').readAsStringSync(),
              )
              .map((m) => m[1]),
      },
    );
    for (final line in glassVertexInterface.split('\n').skip(3)) {
      expect(vs, contains(line));
    }
    for (final line in depthAlphaPixelInterface.trim().split('\n')) {
      expect(fs, contains(line));
    }
    expect(glassEffect.program.vertex, 'depth/glass.vert');
  });

  test("the builder's interface is depth/shadow.vert's", () {
    final vs = File('$effectsDir/depth/shadow.vert').readAsStringSync();
    Set<String?> blocks(String text) => {
      for (final m in RegExp(
        r'#include "bodies/buffer_(\w+)\.glsl"',
      ).allMatches(text))
        File(
          '$effectsDir/bodies/buffer_${m[1]}.glsl',
        ).readAsStringSync().split('uniform ')[1].split(' ').first,
    };
    final declared = RegExp(r'uniform (\w+) \{\}');
    Set<String?> interface(bool skinned) => {
      for (final m in declared.allMatches(
        shadowEffectInterface(skinned: skinned),
      ))
        m[1],
    };
    // The skinned forms leave out the includes behind `#if !SKINNED`.
    final notSkinned = RegExp(r'#if !SKINNED\n(.*?)#endif\n', dotAll: true);
    expect(interface(false), blocks(vs));
    expect(interface(true), blocks(vs.replaceAll(notSkinned, '')));
    final textures = RegExp(r'uniform (\w*texture\w*) (\w+);');
    expect(
      [
        for (final m in textures.allMatches(
          shadowEffectInterface(skinned: false),
        ))
          m[0],
      ],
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
