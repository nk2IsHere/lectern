import 'dart:typed_data';

import '../frame_plan.dart';
import 'frame_builder.dart';
import 'frame_targets.dart';

/// The largest LOD every sampler the exe makes allows (its 8.8 fixed-point
/// maximum, 0xfff / 256). [ORACLE2 ep201 Treasure Room Intro]
const s2MaxLod = 15.99609375;

/// The sampler a texture's `.d3dtx` sampler state asks for: wrap U and V
/// from bits 0–3 and 4–7 (0 clamp, 1 wrap, 2 border), W clamped, bit 8
/// filtered (linear in all three, at [anisotropy] when filtered), else
/// point. Material textures filter at 16× anisotropy and lightmaps at 1×
/// at the oracle's texture settings. [ORACLE2 ep201 Treasure Room Intro]
/// (formats/telltale/visual/textures.md "sampler state")
S2SamplerState s2TextureSampler(int state, {int anisotropy = 16}) {
  String wrap(int v) => switch (v) {
    0 => 'clamp',
    2 => 'border',
    _ => 'wrap',
  };
  final filtered = state & 0x100 != 0;
  return S2SamplerState(
    minLinear: filtered,
    magLinear: filtered,
    mipLinear: filtered,
    address: [wrap(state & 0xf), wrap(state >> 4 & 0xf), 'clamp'],
    anisotropy: filtered ? anisotropy : 1,
    maxLod: s2MaxLod,
  );
}

/// The engine textures a mesh draw binds by the shader's parameter name,
/// with the sampler each takes: the light grid, the moment shadow atlas
/// (linear, clamped, 16×), the gobo array (none in the oracle's frames: a
/// white texel, linear, wrapped, 16×), HBAO, the alpha meshes' line depth
/// (a transparent texel, point), the linear depth (point, clamped) and the
/// light texel buffers the shadow
/// groups hand over. [ORACLE2 ep201 Treasure Room Intro]
/// Kept for the frame while the textures the shadow groups hand over stay
/// the same (they set them as the frame is built).
/// One map per set of handed-over textures for every frame (the shadow
/// groups hand over the same objects from frame to frame), so the mesh
/// passes' kept draws find the same map.
Map<String, (S2TextureRef, S2SamplerState?)> s2MeshEngineTextures(S2Frame f) {
  final had = f.engineTextures as _EngineTextures?;
  if (had != null &&
      identical(had.cin, f.cinShadow) &&
      identical(had.depth, f.lightDepthParameters) &&
      identical(had.cascades, f.shadowCascades)) {
    return had.map;
  }
  final m =
      (_engineMaps[f.memory] ??= {})[(
        f.cinShadow,
        f.lightDepthParameters,
        f.shadowCascades,
      )] ??= _engineTextures(
        f,
      );
  f.engineTextures = _EngineTextures(
    f.cinShadow,
    f.lightDepthParameters,
    f.shadowCascades,
    m,
  );
  return m;
}

/// The frame's engine textures with the handed-over textures they hold.
final class _EngineTextures {
  _EngineTextures(this.cin, this.depth, this.cascades, this.map);
  final S2TextureRef? cin, depth, cascades;
  final Map<String, (S2TextureRef, S2SamplerState?)> map;
}

final _engineMaps =
    Expando<
      Map<
        (S2TextureRef?, S2TextureRef?, S2TextureRef?),
        Map<String, (S2TextureRef, S2SamplerState?)>
      >
    >('s2 engine textures by input');

/// The gobo array's and the line depth's stand-in texels, one object each
/// so the runner's lookups by object hold across draws and frames.
final _gobo = S2ConstantTexture(
  'R8G8B8A8_UNORM',
  Uint8List.fromList(const [255, 255, 255, 255]),
  type: 'texture2DArray',
);
final _lineDepth = S2ConstantTexture(
  'R8G8B8A8_UNORM',
  Uint8List(4),
  type: 'texture2D',
);

Map<String, (S2TextureRef, S2SamplerState?)> _engineTextures(S2Frame f) => {
  'Sampler_sLightGrid': (
    const S2TargetTexture(S2Targets.lightGrid, layers: 0),
    null,
  ),
  'Sampler_sEVSMShadow0': (
    const S2TargetTexture(S2Targets.shadowAtlas, mips: 5, layers: 16),
    const S2SamplerState(
      address: ['clamp', 'clamp', 'clamp'],
      anisotropy: 16,
      maxLod: s2MaxLod,
    ),
  ),
  'Sampler_sLightEnvShadowGoboMap': (
    _gobo,
    const S2SamplerState(
      address: ['wrap', 'wrap', 'clamp'],
      anisotropy: 16,
      maxLod: s2MaxLod,
    ),
  ),
  'Sampler_HBAO': (const S2TargetTexture(S2Targets.hbao), null),
  if (f.cinShadow case final t?)
    'Sampler_sEVSMShadow1': (
      t,
      const S2SamplerState(
        address: ['clamp', 'clamp', 'clamp'],
        anisotropy: 16,
        maxLod: s2MaxLod,
      ),
    ),
  'Sampler_sAlphaMeshLinearDepth': (
    _lineDepth,
    const S2SamplerState(
      minLinear: false,
      magLinear: false,
      mipLinear: false,
      address: ['wrap', 'wrap', 'clamp'],
      maxLod: s2MaxLod,
    ),
  ),
  // The opaque view depth over the far plane (FX_CreateLinearDepth's R32
  // target, made before the main pass), which the soft particles and the
  // meshes that fade against the scene (the heckmouth's god rays) read;
  // unbound it read zero and faded them out. An R32 target samples
  // unfiltered. [ORACLE2 tag cwpit] [formats/s2/frame.md "Samplers"]
  'Sampler_sLinearDepthMap': (
    const S2TargetTexture(S2Targets.linearDepth),
    const S2SamplerState(
      minLinear: false,
      magLinear: false,
      mipLinear: false,
      address: ['clamp', 'clamp', 'clamp'],
      maxLod: s2MaxLod,
    ),
  ),
  if (f.lightDepthParameters case final t?)
    'sLightEnvDepthParameters': (t, null),
  if (f.shadowCascades case final t?) 'sBufferShadowCascades': (t, null),
};
