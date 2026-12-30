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
}
