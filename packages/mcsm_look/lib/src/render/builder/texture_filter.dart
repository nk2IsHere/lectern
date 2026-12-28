import 'package:prismarine_frame/prismarine_frame.dart';

// The filters of textures that differ from the original games. Both games read
// them by the nearest texel of the nearest mip level.

/// Whether the texture [stem] belongs to the world. A skin has its parts side
/// by side, which a mean of texels would mix, and the interface has one size.
bool _ofWorld(String stem) => !stem.startsWith('sk') && !stem.startsWith('ui_');

// alloc-cold: once per texture and setting.
/// The sampler [shipped] of the texture [stem] with smooth texels in the
/// distance ([RenderPrefs.smoothFar]). A surface far away or at a flat angle
/// has several texels in a pixel, and the nearest one is another with each
/// move of the camera, which flickers. Close by, the texels keep their edges.
SamplerState farSampler(String stem, SamplerState shipped) =>
    shipped.minLinear || !_ofWorld(stem)
    ? shipped
    : SamplerState(
        magLinear: false,
        address: shipped.address,
        anisotropy: 16,
        minLod: shipped.minLod,
        maxLod: shipped.maxLod,
      );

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
