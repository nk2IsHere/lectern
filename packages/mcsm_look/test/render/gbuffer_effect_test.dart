import 'dart:io';

import 'package:mcsm_look/src/render/builder/card_effect.dart';
import 'package:mcsm_look/src/render/builder/gbuffer_effect.dart';
import 'package:mcsm_look/src/render/builder/linear_depth_effect.dart';
import 'package:mcsm_look/src/render/builder/prez_effect.dart';
import 'package:test/test.dart';

import '../../tool/effect_table.dart';

void main() {
  test("the builder's interface is depth/gbuffer.vert's", () {
    final vs = File('$effectsDir/depth/gbuffer.vert').readAsStringSync();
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
      for (final m in declared.allMatches(gBufferEffectInterface)) m[1],
    }, blocks);
    expect(RegExp(r'uniform \w*texture').hasMatch(vs), isFalse);
    expect(
      RegExp(
        r'layout\(location = (\d+)\) in (\w+) (vsi\w+);',
      ).allMatches(vs).map((m) => m[0]).toList(),
      [
        'layout(location = 0) in vec3 vsi0_TEXCOORD7;',
        'layout(location = 0) in vec4 vsi0_POSITION0;',
        'layout(location = 1) in vec3 vsi1_NORMAL0;',
        // The alpha form's base coordinates.
        'layout(location = 2) in vec2 vsi2_TEXCOORD0;',
      ],
    );
  });

  test("the alpha form's interface is its stages'", () {
    final body = File(
      '$effectsDir/bodies/standard_block.glsl',
    ).readAsStringSync();
    expect(
      RegExp(r'uniform (\w+) \{').firstMatch(body)![1],
      RegExp(r'uniform (\w+) \{').firstMatch(depthAlphaBlock)![1],
    );
    for (final stage in ['gbuffer.frag', 'prez.frag']) {
      final fs = File('$effectsDir/depth/$stage').readAsStringSync();
      for (final line in depthAlphaPixelInterface.trim().split('\n')) {
        expect(fs, contains(line));
      }
    }
  });

  test("the smooth card's interface is its stage's", () {
    final fs = File('$effectsDir/mesh/mesh_card.frag').readAsStringSync();
    final blocks = [
      for (final m in RegExp(
        r'#include "bodies/buffer_(\w+)\.glsl"',
      ).allMatches(fs))
        File(
          '$effectsDir/bodies/buffer_${m[1]}.glsl',
        ).readAsStringSync().split('uniform ')[1].split(' ').first,
    ];
    expect([
      for (final m in RegExp(
        r'uniform (\w+) \{\}',
      ).allMatches(cardPixelInterface))
        m[1],
    ], blocks);
    for (final line in depthAlphaPixelInterface.trim().split('\n')) {
      expect(fs, contains(line));
    }
    // The constants keep the order in which the builder gives their values.
    expect(
      [
        for (final m in RegExp(
          r'constant_id = (\d)\) const float (\w+) = 0\.0;',
        ).allMatches(fs))
          '${m[1]} ${m[2]}',
      ],
      ['0 STEPS', '1 BRIGHTNESS', '2 OPACITY', '3 RED', '4 GREEN', '5 BLUE'],
    );
  });

  test("the builder's interface is depth/prez.vert's", () {
    final vs = File('$effectsDir/depth/prez.vert').readAsStringSync();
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
      for (final m in declared.allMatches(preZEffectInterface)) m[1],
    }, blocks);
    expect(
      RegExp(
        r'layout\(location = (\d+)\) in (\w+) (vsi\w+);',
      ).allMatches(vs).map((m) => m[0]).toList(),
      [
        'layout(location = 0) in vec3 vsi0_TEXCOORD7;',
        'layout(location = 0) in vec4 vsi0_POSITION0;',
        'layout(location = 1) in vec2 vsi1_TEXCOORD0;',
      ],
    );
  });

  test("the builder's interface is depth/linear_depth's", () {
    final vs = File('$effectsDir/depth/linear_depth.vert').readAsStringSync();
    final fs = File('$effectsDir/depth/linear_depth.frag').readAsStringSync();
    String block(String body) => File(
      '$effectsDir/bodies/buffer_$body.glsl',
    ).readAsStringSync().split('uniform ')[1].split(' ').first;
    final include = RegExp(r'#include "bodies/buffer_(\w+)\.glsl"');
    final declared = RegExp(r'uniform (\w+) \{\}');
    // The object's block is the plain form's, which a skinned mesh lacks.
    expect(
      {for (final m in include.allMatches(vs)) block(m[1]!)},
      {
        for (final m in declared.allMatches(linearDepthVertexInterface)) m[1],
        'BufferObject',
      },
    );
    expect(
      {for (final m in include.allMatches(fs)) block(m[1]!)},
      {for (final m in declared.allMatches(linearDepthPixelInterface)) m[1]},
    );
    for (final line in linearDepthPixelInterface.trim().split('\n').skip(1)) {
      expect(fs, contains(line));
    }
    expect(
      RegExp(
        r'layout\(location = (\d+)\) in (\w+) (vsi\w+);',
      ).allMatches(vs).map((m) => m[0]).toList(),
      [
        'layout(location = 0) in vec3 vsi0_TEXCOORD7;',
        'layout(location = 0) in vec4 vsi0_POSITION0;',
        'layout(location = 1) in vec2 vsi1_TEXCOORD0;',
      ],
    );
  });
}
