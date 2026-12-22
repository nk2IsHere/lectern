import 'dart:math' as math;
import 'dart:typed_data';

import 'package:prismarine_assets/prismarine_assets.dart';

import 'texture_texels.dart';

/// The brightness of the dark and of the bright texels of a texture as
/// the eye takes it, 0 to 1.
typedef BrightnessRange = ({double dark, double bright});

/// The most texels along a side of a texture that has one range.
const largestRange = 256;

/// The rows of a compressed texture that give its range, whole rows of blocks.
const _rows = 16;

/// The share of the texels of a large texture at each end of its range that
/// do not count.
const _rare = 0.05;

/// Returns the range of the texels that show in the texture file [bytes], or
/// null for a file that is no plain texture of a block.
// alloc-cold: once per texture of a block.
BrightnessRange? brightnessRange(Uint8List bytes) {
  final k = readKtx2(bytes);
  if (k.width > largestRange || k.height > largestRange) return null;
  final Uint8List rgba;
  switch (k.format) {
    // A large texture repeats its block with small changes, thus a strip of
    // it is enough.
    case Ktx2Format.bc1 || Ktx2Format.bc1Srgb:
      rgba = decodeBc1(k.levels[0], k.width, math.min(_rows, k.height));
    case Ktx2Format.bc3 || Ktx2Format.bc3Srgb:
      rgba = decodeBc3(k.levels[0], k.width, math.min(_rows, k.height));
    case Ktx2Format.rgba8 ||
        Ktx2Format.rgba8Srgb ||
        Ktx2Format.bgra8 ||
        Ktx2Format.bgra8Srgb:
      rgba = ktx2LevelRgba8(k, 0);
    default:
      return null;
  }
  final counts = Uint32List(256);
  var shown = 0;
  for (var i = 0; i + 3 < rgba.length; i += 4) {
    if (rgba[i + 3] < 128) continue;
    final light =
        0.3 * _linear[rgba[i]] +
        0.59 * _linear[rgba[i + 1]] +
        0.11 * _linear[rgba[i + 2]];
    counts[(math.sqrt(light) * 255).round()]++;
    shown++;
  }
  if (shown == 0) return null;
  // A few cracks or sparks in a large texture must not flatten the rest.
  final rare = shown > 1024 ? shown * _rare : 0.0;
  double end(int from, int step) {
    var at = from, seen = counts[from];
    while (seen <= rare) {
      seen += counts[at += step];
    }
    return at / 255;
  }

  return (dark: end(0, 1), bright: end(255, -1));
}

/// The linear light of the sRGB bytes.
// alloc-cold: once.
final _linear = Float64List.fromList([
  for (var i = 0; i < 256; i++)
    i <= 10
        ? i / 255 / 12.92
        : math.pow((i / 255 + 0.055) / 1.055, 2.4).toDouble(),
]);
