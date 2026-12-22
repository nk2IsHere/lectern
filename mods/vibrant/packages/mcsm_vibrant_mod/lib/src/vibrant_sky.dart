// The haze of the distance in the colours of the look's sky. The sky itself is
// painted by the scene's own meshes of the dome, the clouds and the disc
// (mcsm_look's sky_paint.dart).
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:prismarine_frame/prismarine_frame.dart';

/// The haze's draw in one builder. It runs before the fog.
class VibrantSky {
  final _block = Float32List(3 * 4);
  late final _bytes = _block.buffer.asUint8List();
  final _blocks = <String, Uint8List>{};
  final _textures = <String, TextureRef>{};

  /// Adds the haze of the sky of [f]'s scene.
  void add(LookInputs f) {
    final target = f[FrameInput.sceneColour], depth = f[FrameInput.depth];
    final sky = f.light.sky;
    if (sky == null ||
        !sky.hazes ||
        target is! TargetTexture ||
        depth == null) {
      return;
    }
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
    f.draw(
      'sky',
      'Vibrant/sky.frag',
      target: target,
      blocks: _blocks
        ..['Sky'] = f.block('vibrant sky', _bytes)
        ..['LookSky'] = SkyPaint.role.block,
      textures: _textures..['depth'] = depth,
      over: true,
    );
  }
}
