// The light that a scene has baked into maps, on the places of its floors.
import 'dart:typed_data';

import 'space_floors.dart';

/// The baked light on each place of a scene's floors. A thing that is made while
/// the game runs has no light map and can take the light of the ground on which
/// it stands.
final class SpaceLight {
  SpaceLight(this.bytes);

  /// Three bytes for each place, the roots of red, green and blue as shares of
  /// that of [most]. A place without baked light has three times 0.
  final Uint8List bytes;
  static const most = 4.0;

  /// The mean of red, green and blue on the floors under a block whose lowest
  /// corner is at [x], [z], at or below the height [y], into [out]. A light of 1
  /// shows a texture as it is. False without any.
  bool under(
    SpaceFloors floors,
    double x,
    double y,
    double z,
    Float64List out,
  ) {
    out[0] = out[1] = out[2] = 0;
    final steps = (1 / floors.spacing + 0.5).floor();
    var n = 0;
    for (var k = 0; k <= steps; k++) {
      for (var i = 0; i <= steps; i++) {
        final c = floors.columnAt(
          x + (i + 0.0) * floors.spacing,
          z + (k + 0.0) * floors.spacing,
        );
        final p = c < 0 ? -1 : floors.below(c, y) * 3;
        if (p < 0 || bytes[p] + bytes[p + 1] + bytes[p + 2] == 0) continue;
        for (var a = 0; a < 3; a++) {
          final v = bytes[p + a] / 255;
          out[a] += v * v * most;
        }
        n++;
      }
    }
    if (n == 0) return false;
    for (var a = 0; a < 3; a++) {
      out[a] /= n + 0.0;
    }
    return true;
  }
}
