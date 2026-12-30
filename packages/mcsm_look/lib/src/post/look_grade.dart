// The grading of a build-time mod's look, which takes the place of the
// scene's shipped tone curves and vignette by a share. The program
// post_color.frag reads it from floats of its FramePost block that both
// games' gradings leave at zero.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:lectern_mod/look.dart' show LookGrade;

import 'middle_grey.dart';

export 'package:lectern_mod/look.dart' show LookGrade;

/// The floats of the `FramePost` block that hold the values of a [LookGrade].
abstract final class GradeFloats {
  static const shareAt = 18 * 4 + 3;
  static const factorAt = 17 * 4 + 3;
  static const saturationAt = 16 * 4 + 3;
  static const contrastAt = 6 * 4 + 3;
  static const shoulderAt = 7 * 4 + 3;
  static const liftAt = [8 * 4 + 3, 9 * 4 + 3, 10 * 4 + 3];
}

/// The grading in the block of the frame.
extension LookGradeBlock on LookGrade {
  // alloc-cold: a grading block made when its inputs change.
  /// Writes the values into the `FramePost` block [post]. The scene's colour
  /// holds display values when [displayValues] is true.
  void write(Uint8List post, {required bool displayValues}) {
    final f = Float32List.sublistView(post);
    // The levels run after this grading, so they are no part of its factor.
    final curves = Float32List.fromList(f)..[3] = 0;
    final stops = middleGreyStops(
      curves.buffer.asUint8List(),
      displayValues: displayValues,
      least: -12,
    );
    f
      ..[GradeFloats.shareAt] = share
      ..[GradeFloats.factorAt] = math.pow(2, stops).toDouble()
      ..[GradeFloats.saturationAt] = saturation
      ..[GradeFloats.contrastAt] = contrast
      ..[GradeFloats.shoulderAt] = shoulder;
    for (var i = 0; i < 3; i++) {
      f[GradeFloats.liftAt[i]] = lift[i];
    }
  }

  /// Returns the brightness [x] in linear light after the grading, as
  /// post_color.frag works it out without the lift.
  double curve(double x) {
    final t = middleGrey * math.pow(x / middleGrey, contrast);
    if (t <= shoulder) return t;
    final room = 1 - shoulder;
    return shoulder + room * (1 - math.exp(-(t - shoulder) / room));
  }
}
