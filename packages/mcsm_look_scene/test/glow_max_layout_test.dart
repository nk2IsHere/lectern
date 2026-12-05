import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// The glow mask's MAX programs (look_post_plan.dart `_glowOver` and the
// prepare that reads its target) and the main pass of S1's meshes: their
// textures and blocks are the ones that the plan binds, the samplers' slots
// in the plan's order.
String _expanded(String file) =>
    File('shaders/effects/$file').readAsStringSync().replaceAllMapped(
      RegExp(r'#include "(bodies/[\w/]+\.glsl)"'),
      (m) => _expanded(m[1]!),
    );

List<String> _all(RegExp re, String src) => [
  for (final m in re.allMatches(src)) m[1]!,
];

void main() {
  final textures = RegExp(r'uniform texture2D(?:Array)? (\w+);');
  final blocks = RegExp(r'uniform (\w+) \{');

  test('the alpha-path MAX draw: textures and blocks', () {
    final src = _expanded('mesh/glow_emissive_max.frag');
    expect(_all(textures, src), [
      'emissive_map',
      'diffuse_map',
      'linear_depth',
    ]);
    expect(_all(blocks, src), ['GlowEmissiveInfo', 'GlowMaxInfo']);
    expect(src, contains('gl_FragDepth'));
  });

  test('the emissive mask draw keeps its textures and block', () {
    final src = _expanded('mesh/glow_emissive_mask.frag');
    expect(_all(textures, src), ['emissive_map', 'diffuse_map']);
    expect(_all(blocks, src), ['GlowEmissiveInfo']);
  });

  test('the prepare over both masks: textures', () {
    final src = _expanded('post/rgbm_glow_prepare.frag');
    expect(_all(textures, src), ['rgbm_color', 'glow_mask', 'glow_over']);
    expect(src, contains('#if OVER\nuniform texture2D glow_over;'));
    expect(_all(blocks, src), ['GlowPrepareInfo']);
  });

  test("the main pass's textures in the slots that the plan binds", () {
    final src = _expanded('mesh/mesh_four_lights.frag');
    expect(_all(textures, src), [
      'diffuse_map',
      'light_map',
      'emissive_map',
      'aux_map',
      'tt_occlusion',
    ]);
    expect(src, contains('#define tt_occlusion_S s4'));
  });
}
