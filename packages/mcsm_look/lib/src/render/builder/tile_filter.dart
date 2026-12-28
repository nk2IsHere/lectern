import 'package:prismarine_frame/prismarine_frame.dart';

// The filter of the textures of blocks of the corrections of the original
// games. Both games read them by the nearest texel of the nearest mip level.
// Where a texel is smaller than a pixel, each step of the camera takes other
// texels, and the ground shimmers.

/// Whether [stem] is the texture of a block. The skins of figures are not:
/// their parts lie beside each other in one texture.
bool isBlockTile(String stem) => stem.startsWith('tile_');

// alloc-cold: once per texture.
/// The sampler of the texture of a block with the [address] modes. A texel that
/// is larger than a pixel keeps its sharp edges. Smaller ones give their mean,
/// along the slope of the surface too.
SamplerState blockTileSampler(List<String> address) =>
    SamplerState(magLinear: false, address: address, anisotropy: 16);
