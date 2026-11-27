import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// The glow mask's MAX programs (look_post_plan.dart `_glowOver` and the
// prepare that reads its target) are in the glow bundle, and their samplers
// and blocks are the ones the plan binds, samplers in its order.
String _expanded(String file) => File(file).readAsStringSync().replaceAllMapped(
  RegExp(r'#include <(\w+\.glsl)>'),
  (m) => File('shaders/${m[1]}').readAsStringSync(),
);

List<String> _all(RegExp re, String src) => [
  for (final m in re.allMatches(src)) m[1]!,
];

void main() {
  final samplers = RegExp(r'uniform sampler2D (\w+);');
  final blocks = RegExp(r'uniform (\w+) \{');

  test('the glow bundle lists the MAX programs', () {
    final m =
        jsonDecode(File('tt_glow.shaderbundle.json').readAsStringSync())
            as Map<String, Object?>;
    expect(m['TtGlowEmissiveMaxFragment'], {
      'type': 'fragment',
      'file': 'shaders/tt_glow_emissive_max.frag',
    });
    expect(m['TtGlowPrepareOverFragment'], {
      'type': 'fragment',
      'file': 'shaders/tt_glow_prepare_over.frag',
    });
  });

  test('the alpha-path MAX draw: samplers and blocks', () {
    final src = _expanded('shaders/tt_glow_emissive_max.frag');
    expect(_all(samplers, src), [
      'emissive_map',
      'diffuse_map',
      'linear_depth',
    ]);
    expect(_all(blocks, src), ['GlowEmissiveInfo', 'GlowMaxInfo']);
    expect(src, contains('gl_FragDepth'));
  });

  test('the emissive mask draw keeps its samplers and block', () {
    final src = _expanded('shaders/tt_glow_emissive_mask.frag');
    expect(_all(samplers, src), ['emissive_map', 'diffuse_map']);
    expect(_all(blocks, src), ['GlowEmissiveInfo']);
  });

  test('the prepare over both masks: samplers', () {
    final src = _expanded('shaders/tt_glow_prepare_over.frag');
    expect(_all(samplers, src), ['rgbm_color', 'glow_mask', 'glow_over']);
    expect(_all(blocks, src), ['GlowPrepareInfo']);
  });
}
