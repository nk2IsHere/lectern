// The grading's tone curves continued past their white point, for a picture
// that keeps the range above 1 (RenderPrefs.extendedRange, the HDR output's
// design in docs/superpowers/specs, "The grading without its clip").
import 'dart:math' as math;
import 'dart:typed_data';

/// Returns the slope at [c] of the rational segment (a·c + b) / (d·c + e) of
/// the grading's tone curves, with the coefficients [abde].
double rationalSlope(double c, List<double> abde) {
  final [a, b, d, e] = abde;
  final den = math.max(c * d + e, 0.0001);
  return (a * e - b * d) / (den * den);
}

/// Returns the value at [c] of the rational segment with the coefficients
/// [abde].
double rationalAt(double c, List<double> abde) {
  final [a, b, d, e] = abde;
  return (a * c + b) / math.max(c * d + e, 0.0001);
}

/// Index of the vec4 rows of the `FramePost` block (post_color.frag).
const _rgbToe = 3, _rgbShoulder = 7, _rgbCutoffWhite = 11;
const _filmicToe = 12, _filmicShoulder = 13, _filmicCutoffWhite = 14;
const _stages = 18;

// alloc-cold: a grading block of the extended range, made with its draw.
/// Returns the coefficients a, b, d and e of one channel [k] of a curve whose
/// toe starts at row [toe] and whose shoulder starts at row [shoulder], at
/// the input [at] against the cutoff [cutoff]. The shoulder's coefficients
/// are added above the cutoff. [rows] tells whether the rows hold one
/// coefficient each, with a channel per lane, or all four in one row.
List<double> _segment(
  Float32List f,
  int toe,
  int shoulder,
  int k,
  double at,
  double cutoff, {
  required bool rows,
}) {
  final upper = at >= cutoff;
  double coefficient(int base, int i) =>
      rows ? f[(base + i) * 4 + k] : f[base * 4 + i];
  return [
    for (var i = 0; i < 4; i++)
      coefficient(toe, i) + (upper ? coefficient(shoulder, i) : 0),
  ];
}

// alloc-cold: a grading block of the extended range, made with its draw.
/// Returns a copy of the `FramePost` block [sdr] for the grading without its
/// clip. It sets the flag of the extended range and the slopes at the white
/// point that continue the per-channel and filmic curves on a straight line
/// above it.
Uint8List extendedFramePost(Uint8List sdr) {
  final f = Float32List.fromList(Float32List.sublistView(sdr));
  final white = f[_rgbCutoffWhite * 4 + 3];
  for (var k = 0; k < 3; k++) {
    final cutoff = f[_rgbCutoffWhite * 4 + k];
    final abde = _segment(
      f,
      _rgbToe,
      _rgbShoulder,
      k,
      white,
      cutoff,
      rows: true,
    );
    f[(_rgbToe + k) * 4 + 3] = rationalSlope(white, abde);
  }
  final filmicWhite = f[_filmicCutoffWhite * 4 + 1];
  final abde = _segment(
    f,
    _filmicToe,
    _filmicShoulder,
    0,
    filmicWhite,
    f[_filmicCutoffWhite * 4],
    rows: false,
  );
  f[_filmicCutoffWhite * 4 + 2] = rationalSlope(filmicWhite, abde);
  f[_stages * 4 + 2] = 1;
  return f.buffer.asUint8List();
}

/// Returns the value of the continued curve at [c] for the rational segment
/// [abde] at the white point [white] with the slope [slope] there, as
/// post_color.frag computes it for the extended range.
double continuedCurve(double c, double white, List<double> abde, double slope) {
  final w = math.min(c, white);
  return rationalAt(w, abde) + slope * math.max(c - white, 0);
}
