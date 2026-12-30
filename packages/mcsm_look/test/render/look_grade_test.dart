import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_look/src/render/builder/post_color_draws.dart';
import 'package:test/test.dart';

/// A block of a linear curve that doubles the light, with levels.
Uint8List _post() =>
    (Float32List(framePostVec4s * 4)
          ..[1] = 1
          ..[3] = 1
          ..[11] = 2
          ..[17 * 4] = 1
          ..[17 * 4 + 2] = 0.5)
        .buffer
        .asUint8List();

void main() {
  const grade = LookGrade(
    share: 0.75,
    contrast: 1.1,
    saturation: 1.05,
    lift: [0.01, 0.02, 0.03],
  );

  test('the values take floats that the shipped grading leaves at zero', () {
    final had = Float32List.sublistView(_post());
    final post = _post();
    grade.write(post, displayValues: false);
    final f = Float32List.sublistView(post);
    final own = {
      GradeFloats.shareAt,
      GradeFloats.factorAt,
      GradeFloats.saturationAt,
      GradeFloats.contrastAt,
      GradeFloats.shoulderAt,
      ...GradeFloats.liftAt,
    };
    expect(own, hasLength(8));
    for (var i = 0; i < f.length; i++) {
      if (own.contains(i)) {
        expect(had[i], 0, reason: 'float $i');
      } else {
        expect(f[i], had[i], reason: 'float $i');
      }
    }
    expect(f[GradeFloats.shareAt], 0.75);
    // The curve doubles a middle grey. The levels come after the grading.
    expect(f[GradeFloats.factorAt], closeTo(2, 1e-4));
  });

  test('the program reads the values where the block holds them', () {
    final glsl = File(
      '../mcsm_look_scene/shaders/frame/Frame/post_color.frag',
    ).readAsStringSync();
    final block = glsl.substring(glsl.indexOf('uniform FramePost'));
    var row = 0;
    final at = <String, int>{};
    for (final m in RegExp(
      r'^  vec4 (\w+)(?:\[(\d)\])?;',
      multiLine: true,
    ).allMatches(block.substring(0, block.indexOf('}\ncb1')))) {
      at[m[1]!] = row;
      row += int.parse(m[2] ?? '1');
    }
    expect(row, framePostVec4s);
    expect(at['stages']! * 4 + 3, GradeFloats.shareAt);
    expect(at['levels']! * 4 + 3, GradeFloats.factorAt);
    expect(at['vignette']! * 4 + 3, GradeFloats.saturationAt);
    expect((at['rgbToe']! + 3) * 4 + 3, GradeFloats.contrastAt);
    expect(at['rgbShoulder']! * 4 + 3, GradeFloats.shoulderAt);
    expect([
      for (var i = 1; i < 4; i++) (at['rgbShoulder']! + i) * 4 + 3,
    ], GradeFloats.liftAt);
  });

  test('the curve keeps a middle grey, rises and stays below white', () {
    expect(grade.curve(0.18), closeTo(0.18, 1e-9));
    var last = 0.0;
    for (var x = 0.01; x < 4; x += 0.01) {
      final y = grade.curve(x);
      expect(y, greaterThan(last));
      expect(y, lessThan(1));
      last = y;
    }
  });
}
