// The grading of a build-time mod's look, which takes the place of the
// scene's shipped tone curves and vignette by a share. The program
// post_color.frag reads it from floats of its FramePost block that both
// games' gradings leave at zero.
import 'dart:math' as math;
import 'dart:typed_data';

import 'middle_grey.dart';

/// One look's grading for a scene. It keeps the brightness that the shipped
/// grading gives a middle grey.
final class LookGrade {
  const LookGrade({
    required this.share,
    this.contrast = 1,
    this.saturation = 1,
    this.shoulder = 0.5,
    this.lift = const [0, 0, 0],
  });

  /// The share of the shipped curves and vignette that the grading replaces,
  /// from 0 to 1. The shipped levels stay, as scenes fade with them.
  final double share;

  /// The power of the brightness around a middle grey and the factor of the
  /// colour.
  final double contrast, saturation;

  /// The brightness from which the curve bends towards white, which it never
  /// reaches.
  final double shoulder;

  /// The linear light of black for red, green and blue.
  final List<double> lift;

  /// The floats of the block that hold the values.
  static const shareAt = 18 * 4 + 3;
  static const factorAt = 17 * 4 + 3;
  static const saturationAt = 16 * 4 + 3;
  static const contrastAt = 6 * 4 + 3;
  static const shoulderAt = 7 * 4 + 3;
  static const liftAt = [8 * 4 + 3, 9 * 4 + 3, 10 * 4 + 3];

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
      ..[shareAt] = share
      ..[factorAt] = math.pow(2, stops).toDouble()
      ..[saturationAt] = saturation
      ..[contrastAt] = contrast
      ..[shoulderAt] = shoulder;
    for (var i = 0; i < 3; i++) {
      f[liftAt[i]] = lift[i];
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
