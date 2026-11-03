# S2 lighting: lightmaps, the light environment, shadows, HBAO, probes and shadow volumes

What S2's Mesh programs compute, read from the treasure room's shaders in `MC2_pc_Shaders_mem.t3fxpack` (indices are that pack's) and checked against the oracle.
Packs, programs and parameter ids are in [shaders](shaders.md), the passes in [frame](frame.md).
Tools: `research/2026-11-03/s2d1/` (`dxbc_disasm.py`, `probe_s2.py`).

## The interior's Mesh program [LOCAL dxbc_disasm.py, ps 3823, vs 110] [ORACLE2 ep201 Treasure Room Intro]

- The interior walls and floor (material CRC 0x6d31eeed94d31b31) draw with program 7114: LGT_TEXTURE, ALLOW_HBAO, ENV_LIGHTING, ENV_KEY_LIGHT, quality 0; vertex shader 110, pixel shader 3823.
- Pixel shader 3823 binds BufferCamera, BufferScene, BufferObject, BufferLightEnv, BufferLightEnvData_High, BufferLightAmbient, BufferMaterialBase and Main, the light-env depth parameters and shadow cascades (typed buffers), Sampler_HBAO, sLightGrid (a uint 3D texture), the gobo and moment-shadow arrays, sLightMap0 and two material textures.
- Its light, in order:
  1. HBAO: `ao = min(1 − bilinear(Sampler_HBAO), 1)`, the four texels fetched by hand at the pixel's position scaled by `cb0[10].xy·cb0[11].xy`.
  2. The key light (ENV_KEY_LIGHT): its shadow from the cascades (below), then `key = keyColour · sat(sat(N·L)·a + b) · lerp(shadow, min(ao, shadow), sKeyLightHBAOParam-like weight) · opacity`, from BufferLightEnv rows 0–4.
  3. Local lights from the light grid (below), each with its own colour, falloff, optional shadow and gobo, added to the key light.
  4. The lightmap (below), times `ao`.
  5. `light = (lightmap · ao + key + local) · s`, where `s` is a second factor the cascade loop leaves beside the key light's shadow (`r8.y`); its meaning is open. [INF]
  6. Three ambient lobes from BufferLightAmbient (one per colour channel: intensity and a direction whose length sets the lobe's width), times `ao` and BufferLightEnv's ambient-occlusion weight, added.
  7. `colour = light · (diffuseTexture + reflectionIntensity · environment(reflect(V, N).xy·0.5 + 0.5)) · materialColour + emissive`.
  8. Height fog from BufferLightEnv rows 5–6 (`exp` of a clamped height term, a minimum opacity, the fog colour).
  9. Desaturation toward the luminance (0.3, 0.59, 0.11) by BufferScene row 0.
  10. `× sExposure` (BufferCamera offset 24), clamped to 4.0, alpha 1, into the R11G11B10 scene colour.

## Lightmaps [LOCAL dxbc_disasm.py, ps 3816–3841, 10948–10959, 16013–16028, 25681–25732, vs 110] [LOCAL slice textures]

- The atlas is sLightMap0, the mesh's `MeshSceneLightmapData` page: a DXT5 2D array of three slices, sampled with its own sampler (clamp, linear) and no swizzle; its channels are used as stored.
- The UV is texture coordinate set 5 times BufferInstance's sLightmapTransform: `uv5 · zw + xy`, computed in the vertex shader.
- Slice 0 is the lightmap's colour as RGBM: `rgb · (a · 6)`, squared: `lm = (s0.rgb · s0.a · 6)²`; 6.0 is a literal in the shaders and every treasure-room atlas has `mHDRLightmapScale` 6.0.
- Slice 1 is its direction as normalised L1 spherical harmonics: `d = s1 · 2 − 1`, `f = max(dot((N · 2π/3, √π), d), 0)` with `d.w` the band-0 term; the lightmap's light is `lm · f`.
- Slice 2's alpha is the key light's baked visibility: programs with ENV_KEY_LIGHT_SHADOW sample it at LOD 0 (`sample_l`) and take `min(s2.a, dynamic shadow)` inside the cascades' range (pixel shader 25688); its RGB is unused (near white in the atlas).
- No Mesh program of the interior's material samples slice 2 without ENV_KEY_LIGHT_SHADOW.
- The treasure room's atlas 00 (2040 × 1344) decodes to a dim cyan where it is lit (mean `lm` over lit texels 0.03, 0.16, 0.15): the lightmap holds bounce and sky light, not the warm key light. [LOCAL]

## What lights the treasure-room view [ORACLE2 ep201 Treasure Room Intro, cs_Enter_1 3.567 s]

- Three cold launches of the same moment (frames repeat byte for byte across launches), one plain, one with `light_ENV_D_KEY`'s intensity at 0 and one with every other EnvLight's intensity at 0, each set one frame before the capture:
  - without the key light the floor loses its warm sun patch and turns blue-grey, and the pedestal's and wall's dark shadows vanish: those shadows are the key light's real-time moment shadow, and what remains in them is the cool fill of the ambient lights (type 3, such as `light_ENV_A_Fill`), the other local lights and the lightmap;
  - with only the key light (the ambient fills off too), the wall turns dark cyan (the lightmap) apart from the key light's diagonal band, the floor keeps its warm sun, and the shadows go nearly black: the wall's warm tone comes from the local point and spot lights (the lamps, sun bounces and sun strikes) and the shadows' blue from the ambient fill;
  - the glowing pedestal's light is unchanged in both: it is the material's own emissive and glow.
- Setting the intensities and stepping with dt 0 changes nothing: light changes show on the next frame with time advancing.

## The key light and its shadows [LOCAL dxbc_disasm.py, ps 3823, 25688] [ORACLE2 ep201 Treasure Room Intro]

- The key light is the scene's directional EnvLight (in the treasure room `light_ENV_D_KEY`: type 2, intensity 1.25, colour (1, 0.88, 0.58), shadow type 2). [ORACLE2 ep201 Treasure Room Intro]
- Its shadow is a four-cascade moment shadow map: up to four cascades, each tested by its clip-space box from the shadow-cascade buffer (13 rows each), sampled with explicit gradients from the 16-layer R16G16B16A16_UNORM moment array (layer from BufferLightEnv row 25, six bits per cascade).
- The four moments are de-quantised with the fixed 4 × 4 matrix of Hamburger moment shadow mapping (first row 0.222774, 0.077197, 0.792699, 0.031942, with −0.035956 subtracted from the first moment), biased toward 0.5 by BufferScene row 4's moment bias, and the visibility solved from the moment problem (a quadratic for the two candidate depths) with BufferScene row 4's depth bias.
- The visibility is raised to a power from BufferLightEnv row 2's `w` and clamped; the effect names it EVSM (`CS_EnvLightMakeEVSM_*`), the maths is four moments.
- Programs with ENV_KEY_LIGHT_SHADOW instead gather a 3 × 3 neighbourhood of the cascade depth array (`gather4` at four offsets, weights 1/9, sharpness 160) and fade it by distance.

## Local lights: the light grid [LOCAL dxbc_disasm.py, ps 3823]

- `CS_LightClustering` fills sLightGrid, a uint 3D texture of 32 × 32-pixel tiles and depth slices: slice = clamp(log(viewZ) · a + b, 0, 16) with (a, b) from the light-env depth-parameter buffer.
- A tile's texel is a four-word bit mask, ANDed with BufferLightEnv row 24 (the enabled lights); the shader walks the set bits (`firstbit_lo`).
- Each light's record is in BufferLightEnvData_High (768 rows): position and an f16 radius (negative for spot lights) at row i, direction and cone at row 128 + i, colour as three bytes, squared, and f16 falloff terms at row 256 + i, shadow and gobo data at rows 384 +.
- A light inside its radius adds `colour² · falloff · wrap(N·L)`, times its shadow from the moment array and its gobo when flagged (bit 256 of row 384 + i).
- The treasure room has 83 EnvLights: 65 point (type 0), 11 spot (1), 2 directional (2), 4 of type 3 (the ambient fills, such as `light_ENV_A_Fill`, colour (0.26, 0.70, 0.89)) and 1 of type 4. [ORACLE2 ep201 Treasure Room Intro]

## Glow output [LOCAL dxbc_disasm.py, ps 1581] [ORACLE2 ep201 Treasure Room Intro]

- Materials with a glow write a second target (the R8G8B8A8 glow mask): `o1 = (luminance(emissiveTexture · emissiveColour) · sExposedColorToBuffer, 0, 0, alpha)`.
- The glowing armour stand (`obj_glowArmorStandOrderHallTreasureRoom201`, CRC 0x2943cb6d7e307d61, program 2986, blend mode 2) takes `alpha = sat((1 − vertexColour.a) · materialBase[0]) · sObjectAlpha`: vertex alpha 0 at the base is full opacity there.
- With VAR_LINE_DEPTH_ALPHA_TEST it also fades where sAlphaMeshLinearDepth says another alpha mesh is in front (`alpha · (1 − line.a)`).
- Both targets blend source-alpha / one-minus-source-alpha; the glow chain (`FX_GlowPrepare`, the Gaussian blurs, `FX_Glow`) then spreads the mask into the scene colour.

## Light probes `.probe` [LOCAL probe_s2.py, all 18 files]

- `LightProbeData` (MSV6): `[b]String mName`, `i32 mVersion` (5), then a `TetrahedralMeshData` block: `i32 mVersion` (1), `i32 mTetrahedraCount` T, `i32 mVertexCount` V, T × 60-byte tetrahedra `{f32 M[3][3], i32 neighbour[4], u16 point[4]}`, V × `f32 position[3]`.
- Then three optional SH sets: each a bool (`'0'` or `'1'`) and, when set, a block of V × 24 bytes: `i16 × 12` per point, four coefficients per colour (L1).
- Every one of the 18 files reads to its end with this layout: 13 carry sets 1 and 3, the four `adv_caveWonders`/prison files all three, `adv_wonderlandRideC` none.
- Five files have a few outer cells, marked as in S1 by point 3 = 0xffff or 0xfffe (`adv_templeHub204` 33, `adv_underneathCliffs` 27, `adv_underneathRomeoTown` 8, `adv_underneathRoad` 4, `adv_underneathTower` 2); the others have none.
- S1's file holds one L2 set of `i16 × 27` per point and 72-byte tetrahedra ([shading](../telltale/visual/shading.md)).
- The treasure room has no probe file and no probe-lit object. In Enlighten scenes a probe-lit mesh walks this tetrahedral mesh in its draw and weights Enlighten's live probe solve, not these sets ([enlighten](enlighten.md) "Probe consumers"); what reads the files' own SH sets is open (the `sTetrahedralLookup` cube texture, parameter 86, is the only probe-related shader input). [INF]

## Static shadow volumes [LOCAL dxbc_disasm.py, ps 19162] [LOCAL every S2 texture]

- The three type-36 volume textures (`adv_beaconTownRebuilt_sv_{lq,mq}`, `adv_underneathAdminCabin_sv_lq`, RGBA8) are static shadow volumes, not SH volumes: the shaders sample them as Sampler_sStaticShadowVolume (id 80) with BufferShadowVolume's boxes (up to N world-to-volume matrices, the first box that holds the point wins, `sample_l` at LOD 0).
- They give dynamic receivers the baked visibility of the key light in those scenes; the treasure room has none.
