import 'package:prismarine_frame/prismarine_frame.dart';

// The filter of the textures of the corrections of the original games. Both
// games read them by the nearest texel of the nearest mip level. Where a texel is
// smaller than a pixel, each step of the camera takes other texels, and the
// ground shimmers.

/// The skins of figures in which every texel has a shade of its own, with the
/// first mip level to show. Their shapes are drawn in squares of two texels, thus
/// the second level has the same shapes with one shade for each square.
const _noisySkins = {'skM1_prismarineSoldier_skin': 1.0};

/// Whether [stem] is the texture of a block. The skins of figures are not:
/// their parts lie beside each other in one texture.
bool isBlockTile(String stem) => stem.startsWith('tile_');

// alloc-cold: once per texture.
/// The sampler of the texture of a block with the [address] modes. A texel that
/// is larger than a pixel keeps its sharp edges. Smaller ones give their mean,
/// along the slope of the surface too.
SamplerState blockTileSampler(List<String> address) =>
    SamplerState(magLinear: false, address: address, anisotropy: 16);

// alloc-cold: once per texture.
/// The sampler of the texture [stem] for which the game has [shipped].
SamplerState correctedSampler(String stem, SamplerState shipped) {
  if (shipped.minLinear) return shipped;
  if (isBlockTile(stem)) return blockTileSampler(shipped.address);
  final level = _noisySkins[stem];
  if (level == null) return shipped;
  return SamplerState(
    minLinear: false,
    magLinear: false,
    mipLinear: false,
    address: shipped.address,
    minLod: level,
    maxLod: shipped.maxLod,
  );
}
