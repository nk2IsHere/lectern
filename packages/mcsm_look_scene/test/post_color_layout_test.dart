import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_look/mcsm_look.dart';

// tt_post_color.frag's PostColorInfo block must match PostColor.uniforms()
// (std140 vec4s) member for member.
void main() {
  test('PostColorInfo: the vec4 members in PostColor.uniforms() order', () {
    final src = File('shaders/tt_post_color.frag').readAsStringSync();
    final block = RegExp(
      r'uniform PostColorInfo \{([\s\S]*?)\}',
    ).firstMatch(src)![1]!;
    final members = [
      for (final m in RegExp(
        r'^\s*vec4 (\w+);',
        multiLine: true,
      ).allMatches(block))
        m[1]!,
    ];
    expect(members, [
      'flags',
      'flags2',
      'tonemap',
      'toe0',
      'toe1',
      'toe2',
      'toe3',
      'sh0',
      'sh1',
      'sh2',
      'sh3',
      'cutoff_white',
      'vig_tint',
      'vig',
      'levels',
      'filmic_toe',
      'filmic_sh',
      'filmic_cut',
    ]);
    expect(PostColor.of(PostKeys()).uniforms().length, members.length * 4);
  });

  test('the post bundle names its fragment', () {
    final json = File('tt_post.shaderbundle.json').readAsStringSync();
    expect(json, contains('"TtPostColorFragment"'));
    expect(json, contains('shaders/tt_post_color.frag'));
  });
}
