// The brightness that a scene's shipped grading gives a middle grey. A look
// that grades in its place keeps it as the scene's own exposure.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:prismarine_frame/prismarine_frame.dart' show sameFloat32Bits;

import '../render/builder/post_color_draws.dart' show framePostVec4s;
import 'extended_range.dart' show rationalAt;

/// The linear light of a middle grey.
const middleGrey = 0.18;

// alloc-cold: a change of the scene's grading.
/// Returns the stops by which the grading of the `FramePost` block [post]
/// brightens [middleGrey], from [least] to −[least]. The grading works on
/// display values when [displayValues] is true. The vignette and the levels
/// of the frame's edges are left out.
double middleGreyStops(
  Uint8List post, {
  required bool displayValues,
  double least = -2,
}) {
  final f = Float32List.sublistView(post, 0, framePostVec4s * 16);
  double segment(
    double x,
    double cutoff,
    double white,
    List<double> toe,
    List<double> shoulder,
  ) {
    final c = math.min(x, white), upper = c >= cutoff;
    return rationalAt(c, [
      for (var i = 0; i < 4; i++) toe[i] + (upper ? shoulder[i] : 0),
    ]);
  }

  List<double> row(int at) => f.sublist(at * 4, at * 4 + 4);
  final flags = row(0), tonemap = row(2), levels = row(17);
  final grey = displayValues ? _display(middleGrey) : middleGrey;
  final c = [grey, grey, grey];
  if (flags[0] > 0.5) {
    final cut = row(11);
    for (var k = 0; k < 3; k++) {
      c[k] = segment(
        c[k],
        cut[k],
        cut[3],
        [for (var i = 0; i < 4; i++) f[(3 + i) * 4 + k]],
        [for (var i = 0; i < 4; i++) f[(7 + i) * 4 + k]],
      );
    }
  }
  double luminance() => c[0] * 0.3 + c[1] * 0.59 + c[2] * 0.11;
  final l = luminance();
  for (var k = 0; k < 3; k++) {
    c[k] = switch (flags[1].round()) {
      1 => c[k] * tonemap[3] + tonemap[k],
      2 => (c[k] * tonemap[0] + tonemap[1]) / (l + tonemap[3]),
      3 => segment(c[k], f[14 * 4], f[14 * 4 + 1], row(12), row(13)),
      _ => c[k],
    };
    if (flags[3] > 0.5) {
      final v = (c[k] * levels[0] + levels[1]).clamp(0.0, 1.0);
      c[k] = math.pow(v, levels[2]).toDouble();
    }
  }
  var out = math.max(luminance(), 0.0);
  if (displayValues) out = _linear(out);
  if (out <= 0) return least;
  final stops = math.log(out / middleGrey) / math.ln2;
  return stops.clamp(least, -least);
}

/// The [middleGreyStops] of the last `FramePost` block, for a caller that
/// makes the block anew each frame.
final class KeptGreyStops {
  Float32List? _post;
  double _stops = 0;

  /// Returns the stops of [post], worked out again when it changes. The
  /// caller must not write to [post] later.
  double stopsOf(Float32List post, {required bool displayValues}) {
    final had = _post;
    return sameFloat32Bits(had, post) ? _stops : _again(post, displayValues);
  }

  // alloc-cold: a change of the scene's grading.
  double _again(Float32List post, bool displayValues) {
    _post = post;
    return _stops = middleGreyStops(
      Uint8List.sublistView(post),
      displayValues: displayValues,
    );
  }
}

double _display(double x) =>
    x <= 0.0031308 ? x * 12.92 : 1.055 * math.pow(x, 1 / 2.4) - 0.055;

double _linear(double x) =>
    x <= 0.04045 ? x / 12.92 : math.pow((x + 0.055) / 1.055, 2.4).toDouble();
