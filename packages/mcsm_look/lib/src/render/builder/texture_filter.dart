import 'package:prismarine_frame/prismarine_frame.dart';

// The filter of the textures of the corrections of the original games. Both
// games read them by the nearest texel of the nearest mip level.

/// The skins of figures in which every texel has a shade of its own, with the
/// first mip level to show. Their shapes are drawn in squares of two texels, thus
/// the second level has the same shapes with one shade for each square.
const _noisySkins = {'skM1_prismarineSoldier_skin': 1.0};

// alloc-cold: once per texture.
/// The sampler of the texture [stem] for which the game has [shipped].
SamplerState correctedSampler(String stem, SamplerState shipped) {
  final level = _noisySkins[stem];
  if (level == null || shipped.minLinear) return shipped;
  return SamplerState(
    minLinear: false,
    magLinear: false,
    mipLinear: false,
    address: shipped.address,
    minLod: level,
    maxLod: shipped.maxLod,
  );
}
