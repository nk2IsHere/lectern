import 'dart:typed_data';

import 'package:prismarine_frame/prismarine_frame.dart';

import 'effect_passes.dart';
import 'frame_context.dart' show linearClamp;
import 'frame_targets.dart';
import 'look_mirror.dart' show mirrorMips, reflectOf;
import 'mesh_draws.dart' show textureNotRead;

/// The largest LOD every sampler the exe makes allows (its 8.8 fixed-point
/// maximum, 0xfff / 256). [ORACLE2 ep201 Treasure Room Intro]
const maxLod = 15.99609375;

/// The sampler a texture's `.d3dtx` sampler state asks for: wrap U and V
/// from bits 0–3 and 4–7 (0 clamp, 1 wrap, 2 border), W clamped, bit 8
/// filtered (linear in all three, at [anisotropy] when filtered), else
/// point. Material textures filter at 16× anisotropy and lightmaps at 1×
/// at the oracle's texture settings. [ORACLE2 ep201 Treasure Room Intro]
/// (formats/telltale/visual/textures.md "sampler state")
/// [nearestUp] magnifies by the nearest texel.
SamplerState textureSampler(
  int state, {
  int anisotropy = 16,
  bool nearestUp = false,
}) {
  String wrap(int v) => switch (v) {
    0 => 'clamp',
    2 => 'border',
    _ => 'wrap',
  };
  final filtered = state & 0x100 != 0;
  return SamplerState(
    minLinear: filtered,
    magLinear: filtered && !nearestUp,
    mipLinear: filtered,
    address: [wrap(state & 0xf), wrap(state >> 4 & 0xf), 'clamp'],
    anisotropy: filtered ? anisotropy : 1,
    maxLod: maxLod,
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
Map<String, (TextureRef, SamplerState?)> meshEngineTextures(BuildFrame f) {
  final had = f.engineTextures as _EngineTextures?;
  final mirrors = reflectOf(f.surfaces) > 0;
  if (had != null &&
      identical(had.depth, f.lightDepthParameters) &&
      identical(had.cascades, f.shadowCascades) &&
      identical(had.glass, f.glassShadow) &&
      had.mirrors == mirrors) {
    return had.map;
  }
  final m =
      (_engineMaps[f.memory] ??= {})[(
        f.lightDepthParameters,
        f.shadowCascades,
        f.glassShadow,
        mirrors,
      )] ??= _engineTextures(
        f,
        mirrors,
      );
  f.engineTextures = _EngineTextures(
    f.lightDepthParameters,
    f.shadowCascades,
    f.glassShadow,
    mirrors,
    m,
  );
  return m;
}

/// The frame's engine textures with the handed-over textures they hold.
final class _EngineTextures {
  _EngineTextures(
    this.depth,
    this.cascades,
    this.glass,
    this.mirrors,
    this.map,
  );
  final TextureRef? depth, cascades, glass;
  final bool mirrors;
  final Map<String, (TextureRef, SamplerState?)> map;
}

final _engineMaps =
    Expando<
      Map<
        (TextureRef?, TextureRef?, TextureRef?, bool),
        Map<String, (TextureRef, SamplerState?)>
      >
    >('s2 engine textures by input');

/// The gobo array's and the line depth's stand-in texels, one object each
/// so the runner's lookups by object hold across draws and frames.
final _gobo = ConstantTexture(
  'R8G8B8A8_UNORM',
  Uint8List.fromList(const [255, 255, 255, 255]),
  type: 'texture2DArray',
);
final _lineDepth = ConstantTexture(
  'R8G8B8A8_UNORM',
  Uint8List(4),
  type: 'texture2D',
);
final _noGlass = ConstantTexture(
  'R8G8B8A8_UNORM',
  Uint8List.fromList(const [255, 255, 255, 255]),
  type: 'texture2D',
);
final _noRigShadow = ConstantTexture(
  'R8G8B8A8_UNORM',
  Uint8List(4),
  type: 'texture2D',
);

/// Returns the texture a mesh draw binds for the material input [name] when
/// no texture fills it, or null for a name that is not one of
/// `Sampler_sMaterialInput0` to `Sampler_sMaterialInput15`. The exe binds
/// its static black texture, RGBA (0, 0, 0, 0), to every such input. An
/// input is empty when its property holds an empty handle or when the
/// material has no texture for it. [formats/s2/materials.md "Empty texture
/// inputs"]
(TextureRef, SamplerState?)? materialInputDefault(String name) =>
    _materialInputs.contains(name) ? _materialInputBlack : null;

// alloc: once
final _materialInputs = {
  for (var i = 0; i < 16; i++) 'Sampler_sMaterialInput$i',
};

final _materialInputBlack = (
  ConstantTexture('R8G8B8A8_UNORM', Uint8List(4), type: 'texture2D'),
  // The engine's default textures wrap. [formats/s2/frame.md "Samplers"]
  const SamplerState(
    address: ['wrap', 'wrap', 'clamp'],
    anisotropy: 16,
    maxLod: maxLod,
  ),
);

const _lookAir = (TargetTexture(TargetNames.lookAir), linearClamp);
const _lookMirror = (
  TargetTexture(TargetNames.lookMirror, mips: mirrorMips),
  linearClamp,
);
const _lookBehind = (TargetTexture(TargetNames.lookBehind), linearClamp);

// alloc-cold: a draw made anew, which a kept draw's frame does not make.
/// The texture [name] of the light of the surroundings of [f]'s look, or null for another name.
(TextureRef, SamplerState?)? bounceTexture(BuildFrame f, String name) =>
    switch (f.builder.surfaceLight?.bounce) {
      final b? when name == 'giProbes' => (b.probes, null),
      final b? when name == 'giIrradiance' => (b.irradiance, linearClamp),
      final b? when name == 'giDistance' => (b.distance, linearClamp),
      final b? when name == 'giCells' => (b.cells, null),
      final b? when name == 'giSides' => (b.sides, null),
      final b? when name == 'giSidesLamps' => (b.sidesLamps, null),
      _ => null,
    };

Map<String, (TextureRef, SamplerState?)> _engineTextures(
  BuildFrame f,
  bool mirrors,
) => {
  'Sampler_sLightGrid': (
    const TargetTexture(TargetNames.lightGrid, layers: 0),
    null,
  ),
  'Sampler_sEVSMShadow0': (
    const TargetTexture(TargetNames.shadowAtlas, mips: 5, layers: 16),
    const SamplerState(
      address: ['clamp', 'clamp', 'clamp'],
      anisotropy: 16,
      maxLod: maxLod,
    ),
  ),
  'Sampler_sLightEnvShadowGoboMap': (
    _gobo,
    const SamplerState(
      address: ['wrap', 'wrap', 'clamp'],
      anisotropy: 16,
      maxLod: maxLod,
    ),
  ),
  'Sampler_HBAO': (const TargetTexture(TargetNames.hbao), null),
  // A draw of a program that names the texture outside a drawn rig binds
  // the frame's first rig's map in its place (meshDrawPlan), as
  // BeaconTown's crowd beyond `CinRig - Shadow Max Distance` does. Every
  // pixel of such a rig is past the fade's end, where cinShadow gives the
  // sample no weight (mesh.glsl), so what is bound does not reach the
  // picture. These zeros go when no rig draws, as an unbound Direct3D 11
  // view reads. [formats/s2/lighting.md "Cinematic rig shadows"] [INF]
  'Sampler_sEVSMShadow1': (
    _noRigShadow,
    const SamplerState(
      address: ['clamp', 'clamp', 'clamp'],
      anisotropy: 16,
      maxLod: maxLod,
    ),
  ),
  'Sampler_sAlphaMeshLinearDepth': (
    _lineDepth,
    const SamplerState(
      minLinear: false,
      magLinear: false,
      mipLinear: false,
      address: ['wrap', 'wrap', 'clamp'],
      maxLod: maxLod,
    ),
  ),
  // The opaque view depth over the far plane (FX_CreateLinearDepth's R32
  // target, made before the main pass), which the soft particles and the
  // meshes that fade against the scene (the heckmouth's god rays) read;
  // unbound it read zero and faded them out. An R32 target samples
  // unfiltered. [ORACLE2 tag cwpit] [formats/s2/frame.md "Samplers"]
  'Sampler_sLinearDepthMap': (
    const TargetTexture(TargetNames.linearDepth),
    const SamplerState(
      minLinear: false,
      magLinear: false,
      mipLinear: false,
      address: ['clamp', 'clamp', 'clamp'],
      maxLod: maxLod,
    ),
  ),
  // Only the forms of a look with air read it.
  'Sampler_sLookAir': _lookAir,
  // Only the water and the glass of a look read it.
  'Sampler_sLookBehind': _lookBehind,
  // A look without reflections has neither rays nor a copy of the scene.
  // alloc: once per map
  'Sampler_sLookTrace': (
    mirrors ? const TargetTexture(TargetNames.lookTrace) : _noGlass,
    null,
  ),
  // alloc: once per map
  'Sampler_sLookTraceOther': (
    mirrors ? const TargetTexture(TargetNames.lookTraceOther) : _noGlass,
    null,
  ),
  // alloc: once per map
  'Sampler_sLookMirror': mirrors ? _lookMirror : (_noGlass, linearClamp),
  if (f.lightDepthParameters case final t?)
    'sLightEnvDepthParameters': (t, null),
  // Without cascades in the frame no key light has shadow layers, and the
  // programs' cascade loop runs only for one that has (formats/s2/
  // lighting.md): the buffer is declared and never read (the cave recap's
  // clouds under their own unshadowed key light).
  // Only a look's programs read it, and a look's frame with cascades makes
  // it (cascade_passes.dart).
  // alloc: once per map
  'Sampler_sCascadeDepth': (
    f.shadowCascades == null
        ? _lineDepth
        : const TargetTexture(TargetNames.cascadeDepth),
    null,
  ),
  // One white texel at the far end stands for a frame without glass.
  // alloc: once per map
  'Sampler_sGlassShadow': (f.glassShadow ?? _noGlass, null),
  'sBufferShadowCascades': switch (f.shadowCascades) {
    final t? => (t, null),
    null => textureNotRead,
  },
};
