import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_look/mcsm_look.dart';

// Our grading program's FramePost block (post_color.frag) must match
// PostColor.framePost (std140 vec4s) member for member.
void main() {
  test('FramePost: the vec4 members in PostColor.framePost order', () {
    final src = File('shaders/frame/Frame/post_color.frag').readAsStringSync();
    final block = RegExp(
      r'uniform FramePost \{([\s\S]*?)\}',
    ).firstMatch(src)![1]!;
    final members = [
      for (final m in RegExp(
        r'^\s*vec4 (\w+)(?:\[(\d+)\])?;',
        multiLine: true,
      ).allMatches(block))
        for (var i = 0; i < int.parse(m[2] ?? '1'); i++) m[1]!,
    ];
    expect(members, [
      'flags',
      'modes',
      'tonemap',
      for (var i = 0; i < 4; i++) 'rgbToe',
      for (var i = 0; i < 4; i++) 'rgbShoulder',
      'rgbCutoffWhite',
      'filmicToe',
      'filmicShoulder',
      'filmicCutoffWhite',
      'vignetteTint',
      'vignette',
      'levels',
      'stages',
      'dof',
      'radial',
    ]);
    expect(
      PostColor.of(PostKeys()).framePost(carry: false).length,
      members.length * 4,
    );
  });
}
