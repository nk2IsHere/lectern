// The sky of the look. One full-screen draw lays the mood's colours over the
// painted sky, a glow around the disc of the sun or the moon and the colour
// of the horizon over things far away.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:prismarine_frame/prismarine_frame.dart';

import 'sky_values.dart';

/// The sky's draw in one builder. It runs before the fog.
class VibrantSky {
  final _block = Float32List(8 * 4);
  late final _bytes = _block.buffer.asUint8List();
  final _blocks = <String, Uint8List>{};
  final _textures = <String, TextureRef>{};

  /// Adds the sky of [v] over the scene of [f].
  void add(LookInputs f, SkyValues v) {
    final target = f[FrameInput.sceneColour], depth = f[FrameInput.depth];
    if (!v.draws || target is! TargetTexture || depth == null) return;
    final c = f.view, l = f.light, b = _block;
    final disc = l.disc;
    final shown = disc[0] != 0 || disc[1] != 0 || disc[2] != 0;
    // alloc: the argument of dart:math's functions is a num
    final exposed = math.exp(f.exposureStops * math.ln2);
    for (var i = 0; i < 3; i++) {
      b
        ..[i] = c.forward[i]
        ..[4 + i] = c.right[i] * c.tanX
        ..[8 + i] = c.up[i] * c.tanY
        ..[12 + i] = disc[i]
        ..[16 + i] = v.haloColour[i] * exposed
        ..[20 + i] = v.zenith[i] * exposed
        ..[24 + i] = v.horizon[i] * exposed;
    }
    b
      ..[3] = c.near
      ..[7] = c.far
      ..[11] = v.haloSize
      ..[15] = shown ? v.halo : 0
      ..[19] = v.share
      ..[23] = v.blend
      // alloc: as above
      ..[27] = v.haze < 1 ? -math.log(1 - v.haze) / 100 : 1
      ..[28] = v.hazeFrom;
    f.draw(
      'sky',
      'Vibrant/sky.frag',
      target: target,
      blocks: _blocks..['Sky'] = f.block('vibrant sky', _bytes),
      textures: _textures..['depth'] = depth,
      over: true,
    );
  }
}
