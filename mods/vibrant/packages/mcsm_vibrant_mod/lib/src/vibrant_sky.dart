// The haze of the distance in the colours of the look's sky. The sky itself is
// painted by the scene's own meshes of the dome, the clouds and the disc
// (mcsm_look's sky_paint.dart).
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';

/// The haze's block in one builder.
class VibrantSky {
  final _block = Float32List(3 * 4);
  late final _bytes = _block.buffer.asUint8List();

  /// Whether the sky of [f]'s scene has a haze.
  bool hazes(LookInputs f) =>
      f[FrameInput.depth] != null && (f.light.sky?.hazes ?? false);

  /// Returns the block `Sky` of `bodies/air.glsl` with the camera of [f].
  Uint8List blockOf(LookInputs f) {
    final c = f.view, b = _block;
    for (var i = 0; i < 3; i++) {
      b
        ..[i] = c.forward[i]
        ..[4 + i] = c.right[i] * c.tanX
        ..[8 + i] = c.up[i] * c.tanY;
    }
    b
      ..[3] = c.near
      ..[7] = c.far
      // alloc: the argument of dart:math's functions is a num
      ..[11] = math.exp(f.exposureStops * math.ln2);
    return f.block('vibrant sky', _bytes);
  }
}
