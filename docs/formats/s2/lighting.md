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

- CS_LightDepthParameters (one thread) writes the slices' (a, b) texel, then `CS_LightClustering` (4 × 4 × 4 groups over 40 × 23 tiles and 16 slices) fills sLightGrid; both bind BufferCamera filled for the grid's size and group 0's base BufferLightEnv (no key light, no slot mask: tile word 8) with BufferLightEnvData. Three more clustering dispatches after SMAA, before FinalResolve, are the UI scenes' views (cameras at (0, 0, 41), clip 0.06–600, each with its own light buffers). [ORACLE2 ep201 Treasure Room Intro, eids 2269, 2274, 2866–2882]
- `CS_LightClustering` fills sLightGrid, a uint 3D texture of 32 × 32-pixel tiles and depth slices: slice = clamp(log(viewZ) · a + b, 0, 16) with (a, b) from the light-env depth-parameter buffer.
- A tile's texel is a four-word bit mask of light slots, ANDed with BufferLightEnv's sLightEnvValidLightMask; the shader walks the set bits (`firstbit_lo`) and reads each slot's record from BufferLightEnvData (below).
- A light inside its radius adds `colour² · falloff · wrap(N·L)`, times its shadow from the moment array and its gobo when flagged.
- The treasure room has 83 EnvLights: 65 point (type 0), 11 spot (1), 2 directional (2), 4 of type 3 (the ambient fills, such as `light_ENV_A_Fill`, colour (0.26, 0.70, 0.89)) and 1 of type 4. [ORACLE2 ep201 Treasure Room Intro]

## The light block [EXE2 0x1407bdea0, 0x1407bd6b0, 0x140467be0, 0x1404690e0, 0x140466a20] [ORACLE2 ep201 Treasure Room Intro, cs_Enter_1 3.533 s]

- An EnvLight keeps its state in a block at light +0x50, which the frame's records copy; offsets here are the block's.
- +0x00 Type, +0x04 Mobility, +0x08 Shadow Type, +0x0c Shadow Quality, +0x10 LOD Behavior, +0x20 the world rotation (quaternion), +0x30 the world position, +0x48 Color (RGBA as stored), +0x58 Intensity, +0x5c Intensity Dimmer, +0x60 Intensity Diffuse, +0x64 Intensity Specular, +0x68 NPR Banding, +0x6c–0x74 NPR Band Thresholds, +0x78 Wrap, +0x7c Radius, +0x80 Opacity, +0x84 Distance Falloff, +0x88 / +0x8c the inner / outer spot angle (radians, clamped to 0.1°–179° by the setters), +0x90 Shadow Softness, +0x94 Shadow Modulated Intensity, +0x98 Shadow Near Clip, +0x9c Shadow Depth Bias, +0xa0 Priority, +0xa4 Groups, +0xa8 flags (bit 0 Enabled, bit 1 the agent's Runtime: Visible, bit 2 Enabled Group, bits 16–18 LOD Active), +0xac HBAO Participation Type, +0xb4 Enlighten Intensity.
- The field names come from the key values the treasure room's buffers show (wrap 0.25 as 1/(1 + w) = 0.8, the thresholds 0.1, 0.3, 0.6 as bytes, the 179° clamp of `light_SKY_horizonSpot`'s 180° outer angle).
- A light's direction is its rotation applied to (0, 0, 1), as t = 2 (q × v), v + w·t + q × t in float [EXE2 0x14038ca50], then normalised: the squared length summed y² + x², + z², the vector kept as it is below 1e-20.
- A light is active at quality level q when: flags & 7 is 7; a point or spot light's radius is above 1e-6; it has light (|Intensity| > 0, Dimmer > 0, luminance (0.3 R + 0.59 G) + 0.11 B of the stored colour > 0) or counts as shadowed; its LOD Active bit 16 + q is clear or its LOD Behavior is not 0; and, where Static lights are left out, it is not Static and not (LOD bit set with LOD Behavior 1).
- It counts as shadowed when its Shadow Type is 3 and it is not Static, or (for the frame list) bit 1 of its internal data's flags for level q is set.

## The frame's light list [EXE2 0x1403d6960, 0x1403db010, 0x1403d9110, 0x1403d8150, 0x1403d6fc0, 0x1403d71d0] [ORACLE2 ep201 Treasure Room Intro, cs_Enter_1 3.533 s]

- Each frame the scene's point and spot lights are walked from three lists, Static, Stationary, Moveable, each in the scene's order; the Static list is skipped when the frame's flag (its sixth argument +0x62, set in the oracle's frames) is set, and Static lights are then not active either.
- A light enters the list when it is active and its bounding sphere (position, radius) reaches inside a render view's frustum: for every one of the view's six planes `(y·ny + x·nx) + z·nz + d ≥ −radius`, in float.
- The list is sorted with the exe's `std::sort` (MSVC: insertion sort up to 32 lights, else quicksort around a median of three or Tukey's ninther above 40, heap sort after 1.5 log₂ n levels), larger keys first; equal keys keep the scene's order below 33 lights.
- The key is (clamp(Priority + 0x7ff, 0, 0xfff) | 0x8000 when not Static) << 16 | min(trunc(luminance × (Dimmer × Intensity) × 255), 65535), the luminance of the stored colour as above. [EXE2 0x140467be0]
- In the High mode (BufferLightEnvData_High, light-env mode 0, also modes 2 and 3) a light's slot is its place in the sorted list and the list holds at most 128 lights; in the Medium mode spots take slots 0–31 and points 32–63 and the rest are dropped; lights past the capacity are logged and dropped.
- The treasure room's frame lists eight of its 76 point and spot lights, in this order: `light_CLD_Soluna`, `light_ENV_S_SunStrike01`, `light_ENV_S_SunStrike02`, `light_SKY_horizonSpot`, `light_ENV_P_propLight02`–`04`, `light_SKY_Soluna`; Static lights are left out, the lamps, rock fills and `light_ENV_S_MountainFill` by their LOD Active bit 16 (0x70000), and the rest of the room's fills by the frustum. [LOCAL s2_light_check.dart]
- Per light-env view and light group g < 8, two 128-bit masks of slots are kept: every listed light whose Groups has bit g, and those of them that are not Static; a Stationary light marks the view its node maps to (0x1403d3430), a light whose view index is out of range every view. The treasure room has one light-env view.

## Light groups [EXE2 0x1403d67b0, 0x1403d4800]

- A scene has 20 light groups (bits of `EnvLight - Groups`); groups 0–7 have key lights and slot masks, all 20 have ambient light, fog and an Enlighten intensity.
- Each group takes the highest-priority enabled EnvLightGroup covering it (the first among equal priorities), whose Enlighten Intensity is the group's, and likewise the highest-priority Environment agent that is enabled and enabled at the quality level (`Env - Enabled`, bit 0; `Env - Enabled on High` / `Medium` / `Low`, bits 16–18), whose fog is the group's.
- A group's key light is, per light-env view, the first active directional light in the scene's order whose Groups has the group's bit (Static ones included).
- A group's ambient light is a set of four RGBA spherical-harmonic coefficients (band 0, then y, z, x): each active type 3 light adds colour^2.2 × Intensity (powf with 2.2f; alpha × Intensity) to band 0 of each of its groups; a type 4 light adds a lobe toward −direction: band 0 += c · 4/17 · (1 + wrap/2), each band-1 coefficient += c · 12/17 · (2/3 − wrap/6) · d (constants 0x3e70f0f0, 0x3f34b4b4, 0x3f2aaaab, 0x3e2aaaac). [EXE2 0x1407d4de0]
- Each draw binds one group's buffers (by its tile word): in the treasure room the interior draws use group 0, the sky dome group 2, the glass group 1 and the clouds group 7; `obj_skydomeSoluna`'s tile word 0x18 reads as group 16 with view 0 (its ambient is white, as `light_AMB_0` in group 16 would give). [ORACLE2 ep201 Treasure Room Intro] [INF]

## BufferLightEnv [EXE2 0x1407bd6b0, 0x1403d5c3c] [LOCAL s2_light_check.dart]

- Per group the frame writes a base BufferLightEnv (no key light, no mask) and then, per light-env view, two: variant 1 with the slot mask of all listed lights in the group and bit 7 set in the tile word, variant 2 with the mask of those not Static; both carry the group's key light. The treasure room's interior draws use variant 1, its sky, glass and clouds variant 2.
- Key light (when the group has one whose flags & 7 is 7): sLightEnvKeyColor = Color^2.2 (powf); Diffuse / Specular Intensity = (Intensity × Dimmer) × Diffuse / Specular; sLightEnvKeyWrap = (a, a × Wrap) with a = 1/(Wrap + 1); Opacity = clamp(Opacity × Dimmer, 0, 1); Direction = −direction; Shadow Modulated Intensity = 10 × (2 in modes 2 and 3) Shadow Modulated Intensity when shadowed (Shadow Type 3, not Static), else 0; NPR Band Thresholds as stored, NPR Banding clamped to [0, 1].
- With the key light's shadow cascades (when it casts a shadow): per cascade j three rows of its 4 × 4 matrix (columns 0–2) at sLightEnvKeyShadowMatrices[3j…], its viewport as (scale, scale, offset x, offset y), its moment-array layer at 6j in sLightEnvKeyShadowArrayIndices (with bit 31 set); fade scale 1/(f − 0.9 f) and bias −(scale × 0.9 f) with f the fade distance over a camera distance, the range likewise; sKeyLightHBAOParam = 1 when the HBAO Participation Type is 1.
- Without cascades the matrices and the fade are zero and sKeyLightHBAOParam is 1 unless the HBAO Participation Type is 2; without a key light the key members, matrices and HBAO parameter are zero.
- The treasure room's key light (`light_ENV_D_KEY`, Shadow Type 2) has four cascades at identity, viewports (1, 1, 0, 0), layers 0–3 and no range (the scene's `LightEnv Shadow Max Distance` is 0), so its fade scale is +∞ and its bias the positive quiet NaN. [ORACLE2 ep201 Treasure Room Intro]
- Fog, when the group's Environment has `Env - Fog Enabled` (bit 1): Fog Color^2.2; Start Distance as stored; Min Opacity = clamp(1 − Max Opacity, 0, 1); Height Falloff = 0.01 × Fog Height Falloff; Density = 2^clamp(−(camera y − Fog Height) × that falloff, −110, 110) (powf) × (0.01 × Fog Density). Without fog: zeros, Min Opacity 1, Height Falloff 1e-4.
- sLightEnvEnlightenIntensity is the group's EnvLightGroup Enlighten Intensity (1 without one); sLightGroupTileIndices' first scalar is (((view + 1) × 8) & 0x78 | group | 0x80 for variant 1) × (1/255) as float (the base buffer uses view 0's value without bit 7); sLightEnvValidLightMask the variant's slot mask; sLightEnvCount the list's length; sLightEnvGridDepthSliceCount 16 and GridLog2TileSize 5 (globals).
- Scalars the fill does not write keep the upload buffer's earlier bytes: the tile word's last three; without a key light the modulated intensity, fade and range and the cascade viewports; with a key light but no cascades the range and viewports.
- BufferLightCin is bound by none of the treasure room's draws at 3.533 s [ORACLE2 ep201 Treasure Room Intro]; it lights the characters at the first choice (below).

## Cinematic light rigs and BufferLightCin [ORACLE2 ep201 Treasure Room Intro, first choice (cs_Enter_1 32.0 s + 27 frames)] [LOCAL s2_plan_check.dart] [INF]

- A character's `Render CinLight Rig` names a rig agent (`module_cin_lightRig.prop`, e.g. `lightrig_CC_jesse`) whose `CinRig - Light Agent Key`, `- Fill` and `- Rim` name its three lights (`module_cin_light.prop`, `CinLight - …` keys); the session's Lua and chores set their values per shot.
- A rig-lit draw asks for CIN_LIGHTING instead of the environment's bits (none at `CinRig - Intensity EnvLight` 0, Jesse's here) and binds BufferLightCin (parameter 7, 56 scalars) besides the environment's blocks.
- BufferLightCin holds three slots, key, rim, fill (12 scalars each): colour = `CinLight - Color`^2.2 (powf) × (Intensity × Dimmer) × the rig's `Intensity CinLight`; diffuse and specular intensity = `Intensity Diffuse` and `Intensity Specular`; wrap = (a, a · Wrap) with a = 1/(Wrap + 1); shadow intensity = `Shadow Intensity`; direction = minus the light's local +Z in world space, normalised as an EnvLight's; ambient occlusion 0 for the key light and 1 for the others (HBAO participation 0 for all three). Then sLightCinWorldToShadow (three rows of the rig shadow's camera, from the cinematic shadow map drawn first in the frame and blurred into a 504 moment map, Sampler_sEVSMShadow1), the shadow fade over `Shadow Max Distance` f (inverse 1/(f − 0.7f), minimum −0.7f/(f − 0.7f)), `Intensity EnvLight` and the Enlighten intensity and saturation. Jesse's block matches the exe's in every member but the shadow rows (not built) and directions within one float step.
- The G-buffer's stencil reference is 3 for batches lit by a key light or a rig and 1 for the rest (the sky dome and glass, environment-lit without a key light).

## BufferLightAmbient [EXE2 0x1407bde20]

- sLightAmbientSHR, SHG and SHB are the group's ambient coefficients for one channel each, in the order band 0, x, y, z.
- The treasure room's interior (group 0) has only `light_ENV_A_Fill`: (0.2588, 0.702, 0.894)^2.2 × 0.09 in band 0. [ORACLE2 ep201 Treasure Room Intro]

## BufferLightEnvData [EXE2 0x1407bdea0, 0x1407bed80, 0x1408fe420, 0x1407becb0] [LOCAL s2_light_check.dart]

- Halves are converted by the exe's routine (DirectXMath's): round to nearest even, above 65504 to infinity, NaN to 0x7fff, and denormals by a shift whose count the CPU takes modulo 32.
- Row i (position): the world position, and in w the half 1/Radius (negative for a spot in the High mode) and, above it, the half Distance Falloff.
- Row 128 + i (direction, spots only; a point light's row keeps earlier bytes): the normalised direction, and in w the half cos(outer/2) (cosf; cos(inner/2) − 1e-6 if that is smaller) and above it the half 1/(cos(inner/2) − that).
- Row 256 + i (colour): x = bytes trunc(clamp(Color^1.1 × 255)) for R, G, B (powf with 1.1f) and Opacity × Dimmer above; y = the NPR thresholds and NPR Banding as bytes; z = halves (Intensity × Dimmer) × Diffuse and × Specular; w = halves a and a × Wrap with a = 1/(Wrap + 1). The shader squares the colour bytes, so a byte holds √(colour^2.2).
- Row 384 + i (shadow placement): x = the shadow viewport's scale as two u16 (trunc(clamp(s) × 65535)), y = its offset x, y as u16; z = the moment-array layer (0xff none) and the gobo layer above it (0xff none); w = the stationary shadow layer (internal data's mShadowLayer for level q, Stationary lights; 0xff otherwise), bit 8 the HBAO flag (HBAO Participation Type 1 for a shadowed light, not 2 otherwise) and above it the half of the modulated shadow intensity (as BufferLightEnv's).
- Rows 512 + 2i and + 2i + 1 (shadow matrices, only for a shadowed or gobo light), halves in pairs: a spot's 4 × 4 matrix by columns (0 and 1, then 2 and 3); a point light's depth column of its four tetrahedral faces (faces 0 and 1, then 2 and 3).
- The treasure room's spot matrices are the light's axes with 0.5 · cot(outer/2), 0.5 offsets, depth from max(Shadow Near Clip, 0.2) to the radius, relative to the light; its point lights' faces are the axis 27.37° off the horizontal turned about the vertical by 0, π, −π/2 and π/2 with float sine and cosine (cos(π/2) leaves the halves' subnormal −2⁻²⁴ residues). The exe builds both through its camera code (0x1407d74a0, 0x14052d550), not traced. [INF]
- Checked against the treasure room's frame (eids 2301–2514, seven draws over groups 0, 1, 2 and 7): every member of BufferLightEnv and BufferLightAmbient, and every row of the eight records, bit for bit, apart from `light_SKY_horizonSpot`'s direction, where the exe's float world rotation leaves z = −1.19e-7 and the session's (composed in double, from a local quaternion one ulp off the scene's 0x3f3504f4) gives 0. [LOCAL s2_light_check.dart]

## BufferShadow [EXE2 0x14053e100, 0x1401ed260, 0x1407d6c50, 0x1407d8ab0, 0x140328e60, 0x140329c40] [LOCAL s2_scene_check.dart]

- One fill writes every member from a shadow view: the frame's camera (its view matrix V and far plane), four shadow matrices, the light's view, the light's colour, intensity, radius and cone, the map's side, and the cascade parameters. The view's constructor gives identity matrices, viewport (1, 1, 0, 0), texture matrix (1, 0, 0, 1) and (0, 0), light colour (0, 0, 0, 1), zeros elsewhere, and leaves the depth range unset (stack bytes; NaN in the oracle's frames).
- sShadowMatrix0–3: the view's matrices as given when its world flag is set, else each `inverse(V) · M` with the exe's own 4×4 inverse and product (cofactors with one reciprocal of the determinant, identity for a zero determinant; sums left to right). sShadowViewMatrix: the light's view. sShadowPosition and sShadowDirection: given (direction negated) under the world flag, else the position through V and the negated direction through V's 3×3 (each row `(y·V[4+c] + x·V[c]) + z·V[8+c]`, plus V[12+c] for the position).
- sShadowFilterRadius: the view's filter radius clamped to [0, 4.5]. sShadowInvRadius: 1/radius when positive, else 0. sShadowDistanceScale and Bias: with d = (1/far)·distance and n = 0.9·d, scale 1/(d − n) and bias −scale·n (∞ and the SSE default NaN, sign flipped, for a view without a distance). sShadowCascadeCount, sShadowLightGroupMask: the integers as floats; sShadowLightTileIndex: tile index + 1; sShadowMapResolution, sShadowArrayIndex: unsigned.
- sShadowPCFKernel: rows 0–1 a fixed four-tap disc, tap k at angle k·π/2 and radius 0.375·(k + 1) texels of a 1024 map, (sin·r·−1/1024, cos·r/1024); rows 2–3 zero.
- The local lights' moment blurs (CS_EnvLightMakeEVSM_Blur*, the 504 × 504 shadows): the default view with the frame's camera, the light's filter radius (4.5 after the clamp in the treasure room) and the map's side; all four of the frame's blocks match bit for bit.
- The key light's cascades (CS_ShadowCascades_Auto): the default view with the cascade camera's view, the scene box, the light's Shadow Softness, the split lambda and cascade count of its Shadow Quality, the depth range and the cell's side (1024); see "The key light's cascades".

## The key light's cascades [EXE2 0x1407d8ab0, 0x1407dbf80, 0x1403d4800, data 0x141031770–0x141031790] [ORACLE2 ep201 Treasure Room Intro, eids 1619–2263] [LOCAL s2_plan_check.dart]

- Each key light with a shadow type gets cascades from its `EnvLight - Shadow Quality`: 0 two cascades with split lambda 0.3, 1 three with 0.4, 2 four with 0.6 (the treasure room's `light_ENV_D_KEY`), other values none; the softness is the light block's +0x90.
- The scene box is the union of the world boxes (T3MeshData's box, eight corners through the world matrix) of the light environment's drawn meshes that have shadow batches: in the treasure room the slowly turning skydome's (±996.69, ±750, ±996.69); the clouds have no shadow batches and stay out.
- The cascade camera sits at the box's centre moved back along the light's direction by 0.7 × the box's diagonal ((r · d) × 0.7, float), turned as the light; its view is the light view. The depth range is the camera's clip planes, narrowed by the scene's `LightEnv Shadow Min Distance` / `Max Distance` when positive (each kept 0.01 inside the other end).
- CS_ShadowCascades_Auto splits from max(near + marked nearest · span, the BufferShadow min depth) to min(near + marked farthest · span, the max depth), the marked range of the depth reduction ([frame](frame.md) "How the post passes bind"); with no marked pixel the split runs from the far plane to the near one, so the nearest cascade spans tens of metres from the camera and moves with it: the recap's plaza drew a false, blurred shadow over the foreground that came and went as the camera moved (cs_Enter_16 45.0–45.6 s), which the exe does not draw. [ORACLE2 ep201 recap, cs_Enter_16 45.222 s, tag shplaza] [LOCAL s2_plan_check.dart, mcsm_player --s2-replay]
- CS_ShadowCascades_Auto runs one thread per cascade: it reads the view's depth range texel and writes the cascades buffer (one header row and 13 rows per cascade: matrices, viewport, six frustum planes at rows 8–13) and 24 uints per cascade of dispatch arguments, eight (x, y, z) triples for Blur1–4's horizontal (1, side, 1) and vertical (side, 1, 1) passes, zero for the blurs the cascade's filter width does not pick.
- CS_CullShadowCasters runs per caster mesh, one thread per shadow batch: the mesh's T3MeshData sphere through the agent's world rows against each cascade's six planes gives the first and last cascade; it writes the batch's DrawIndexedIndirect arguments (index count, cascade count as instances, first index, base vertex 0, first instance 0) and its first cascade, which the draw reads as sBufferStartInstance. The bounds texel buffer holds per batch the mesh's sphere and (first index, triangle count, 0, 0); two of the capture's fourteen show other spheres, likely ring-buffer bytes overwritten before RenderDoc read them.
- The cascade map is D16, 2 samples, 1024 × count wide; each caster's shadow batches draw last first, instanced over their cascades, with depth clamp on: near and far clipping off and each pixel's depth clamped to [0, 1], so a caster in front of the near plane lies at 0 and a large triangle crossing the far plane keeps its own depth up to it.
  - The engine has no depth clamp: the cascade vertex stages clamp z to [0, w] (no clipping) and pass the unclamped z / w as a noperspective varying, which the depth-only draws' pixel stage (`mcsm/depth_clamp.frag`) clamps per pixel. A per-vertex clamp alone pulls a terrain triangle that runs past the far plane nearer the light over its whole extent: the recap's BeaconTown pool and its right rim fell into that false shadow and drew dark and grey where the exe's are sunlit and teal. [ORACLE2 ep201 recap, cs_Enter_16 49.277 s: cascade 0's moments (eid 10907) and the scene colour (eid 13435)] [LOCAL s2_plan_check.dart, mcsm_player --s2-replay]
- The casters come from the light environment's object list (the scene's render objects newest first, so the agents' reverse order, those with shadow batches): an object casts when its group is one the key light lights (`Render EnvLight Group` among the light's Groups), `Render EnvLight Shadow Cast Enable` is not off, and its world box overlaps the cascade camera's sides, the light-space x, y rectangle of the view frustum from the near to the far plane (0x1407dbf80 fits it; its depth reaches the scene box clipped to it, 0x14052bf00; 0x14037d930 tests the box). On the treasure-room frame this gives the exe's fourteen casters and 25 draws in its order (the capture's "prismarineShard1" mesh is agent `obj_prismarineShard3`). [EXE2 0x1403d4800, 0x1407d8ab0] [LOCAL s2_plan_check.dart]
- Per cascade c the eight blur dispatches go indirect from argument (c · 24 + j · 3) · 4: horizontal from the cascade map into a 1024 temporary, vertical into the atlas through an array view from layer 0 (the layer by BufferSimple's sIndex = c, copy offset (c · 1024, 0)).

## Local lights' shadows [EXE2 0x1407d5b90, 0x1407d74a0, 0x14052d550, data 0x14102b458–0x14102b46c] [ORACLE2 ep201 Treasure Room Intro, passes 3–14]

- Listed lights with Shadow Type 2 draw a dynamic map each frame; Shadow Type 3 lights (the sun strikes) have only their stationary layer. In the treasure room `light_ENV_P_propLight02`–`04` each draw one pedestal object (the skull, the dragon head, the glass block): moving casters (not `Render Static`) in a light group the light lights.
- A point light's map is 504 × 504, D16, 2 samples, with four tetrahedral faces: faces 0 and 1 tilt 27.37° down looking along +z and −z with a 128.05° field of view, faces 2 and 3 tilt up looking along −x and +x with 145.98°, aspects the ratio of the half-angle tangents; viewports the bottom, top, right and left halves; standard depth from max(Shadow Near Clip, 0.2) to the radius; each face's draws clip to its region with three world planes through the light. A spot light's one camera takes its outer cone (× 57.2958 × 4/3 into the camera's units), aspect 1. The camera fill turns units into radians as units × (π/240 as float).
- Its draws are SceneShadowMap programs with VAR_CAMERA_CLIP_PLANES; then CS_EnvLightMakeEVSM_BlurN_H (SHADOW_INPUT_2x, SHADOW_RESOLUTION_MED) into a 504 temporary with face 0's camera over the map, and Blur4_V (POST_TEXTURE_ARRAY) into the light's atlas cell, its camera filled for a 1024 target with the cell's viewport (504 × 504 at 0 or 520 in x and y; four cells to a layer from layer 4). Cells come from the shadow atlas (below).
- Shadow cameras have no last frame: their previous view is an unturned camera's at the origin; their sInvGameSize and HBAO size stay the game's.
- Pass 3 is a cinematic rig's self-shadow ("Cinematic rig shadows" below).

## Cinematic rig shadows [EXE2 0x1403d4800, 0x1407da6d0, 0x140190430, 0x14038d0c0, 0x14038cca0, 0x14018fd70, 0x14052d310, 0x140466ce0] [ORACLE2 ep201 Treasure Room Intro, A2 pass 3; first choice passes 3–5, eids 509–603, 2533–2575] [LOCAL s2_plan_check.dart]

- The light environment groups the shadow-casting objects by their `Render CinLight Rig`; each group keeps the union of its members' world boxes. A rig draws its self-shadow while its box's bounding sphere is inside a view and its distance along the view (minus the radius) is under `CinRig - Shadow Max Distance`; the treasure room's first choice draws three (the props and Jesse, Axel, Olivia), A2 one.
- The camera sits at the box centre moved back along the rig's key light direction by twice the half-diagonal and looks at the centre: yaw atan2f(x, z), pitch −asinf(y) of the unit direction, no roll, the quaternion's products in double from float cosf/sinf, normalised. Its orthographic projection (Direct3D right-handed, off-centre) is fitted to the members' box corners in its view (near −max z, far −min z); the other camera fields are a new camera's: field of view −1 unit (tan −0.01309), the game's aspect, no last frame.
- The members' default batches draw with the pre-Z (ScenePreZ) programs into the local lights' 2-sample 504 map, then CS_EnvLightMakeEVSM_BlurN_H/V (SHADOW_RESOLUTION_MED, single-sample variants reading the 2-sample map as a 2D MS texture) write the rig's own 504² moment texture, read by its members' main-pass draws as Sampler_sEVSMShadow1.
- BufferLightCin's world-to-shadow rows are the camera's view-projection columns: x as 0.5·c₀ (+0.5 on w), y as −0.5·c₁ (+0.5), depth c₂ as it is.
- The blur's filter radius, local lights and rigs alike, is softness × 0.5 × side / √area (BufferShadow clamps it to 4.5): a local light's lit area (4πr², or π(r·tan(θ/2))² for a spot) and Shadow Softness, a rig's ortho box width × height and `CinRig - Shadow Softness`; the radius picks Blur1–4 by rounding up (4.5 → Blur4, the first choice's SunBounce12 at 2.67 → Blur3). [INF for the rounding]
- A member's world box is a box in its agent's root space through the object's scale and node (0x14035d460), each of its eight corners taken into the rig's box and fit.
- For a skinned member that box is posed: every mesh of the agent's `D3D Mesh List` counts, hidden ones too, and each T3MeshBoneEntry of each mesh adds its bind-pose bounding sphere moved through its bone's skinning matrix as posed this frame (bind pose to the agent's root), as the box centre ± radius; the union of those boxes is the volume. Reuben's is a cube of radius 1.921 about his hidden dragon costume's body bone, so his self-shadow covers far more than his visible meshes. [ORACLE2 ep201 recap, cs_Enter_16 at 13.733, 16.033, 36.296 and 40.083 s, tags mbgroup, recap16, shpig, mbjesse: the rig passes' BufferCamera] [LOCAL s2_plan_check.dart, research/2026-11-09/rigvol]
- The rule gives the exe's rig camera (ortho width and height, near and far, position) to 0.001 for all fourteen rig passes of those captures (Jesse, Reuben, Axel, Lukas, Olivia, Petra), the last Jesse to 0.03 (the session's pose a frame off); rest-pose mesh boxes, visible meshes only, and posed bone boxes instead of spheres all miss.
- The static path traced so far does not explain it: the render object's box is set once as the union of its mesh instances' boxes (0x140366150 over instances whose byte +0x19b is set, each instance's box copied from its D3DMesh's T3MeshData box at 0x140366b60), which is what a rigid member's volume is taken to be [INF]; where the posed spheres are written is untraced. [EXE2 0x14035d460, 0x140366150, 0x14036668a, 0x140366b60]
- In the treasure room at the first choice (cs_Enter_1 32.0 s + 27 frames, tag dlg) neither the posed rule nor rest boxes give Axel's and Olivia's rig cameras (Axel's is a column 3.6 tall beside him), with their placements equal to the exe's; the session's poses there are not the exe's, and that frame is open. [ORACLE2 ep201 Treasure Room Intro, tag dlg, passes 4–5]

## The shadow atlas [EXE2 0x1401dfa50, 0x1401dfd30, 0x1401e0430, 0x1401e02e0, 0x1401e01d0, 0x1401dfcb0, 0x1404668c0, 0x1403d72ad, 0x1407daf80]

- The moment atlas (1024², 16 layers) is a global cache kept across frames: each layer is a 4 × 4 grid of cells; a level-0 shadow takes the whole layer (1024), level 1 a 2 × 2 block (504 texels, cells 520 apart), level 2 one cell (244); side = (1024 − (2^level − 1) · 16) / 2^level.
- Each frame the key light's cascades ask first (level 0 each; cascades past the set's count give theirs back), then each listed point or spot light with a per-light shadow and casters, in list order. A local light's level is the coarsest whose side reaches its resolution: √(lit area) × 16, 32 or 64 by Shadow Quality, the area 4πr² for a point light and π(r·tan(θ/2))² for a spot (the treasure room's prop lights: 340 → level 1).
- A shadow asked for again at its level keeps its cell and moves to the front of the cache's list; otherwise the first free block is taken by layer, then row, then column. When none is free, the least recently asked-for shadows not asked for this frame are evicted, enough for the request and at most twice it (none when too few). A light gives its cell back when it is destroyed.
- The dynamic maps then draw layer by layer, later-listed lights first within a layer (each layer's list is built by prepending), each layer's mips after its lights.
- The capture's cells (propLight02 L4 (520, 520), propLight04 L5 (520, 0), propLight03 L5 (0, 0)) mean three other shadows held L4's first cells; the port's session lists only propLight01–04 before the frame (L4 (0, 0) to (520, 520)), so which other lights asked for shadows earlier in the exe's intro is open.

## Moment mips [EXE2 0x1401a0d30] [ORACLE2 ep201 Treasure Room Intro, passes 5–8, 11–14, 49–64]

- MakeMipLevel_Array redraws mips 1–4 of each finished atlas layer over the cells drawn (whole layers for cascades), quads of (clip xy, uv) in 16-byte vertices; each pass samples a one-mip view of level n − 1 (view slice, one slice, mip n − 1, one mip; the capture reports mip 1 for every pass after the first, a stale view in RenderDoc's reading); the vertex stage binds BufferCamera filled for the mip's size.

## Normal maps and specular [LOCAL research/2026-11-07/s2native/diff, CRC 0206c2340fcb1d29 and 248 others against mesh.glsl]

- A normal map reads as `.wzy * 2 - 1`, normalised, over the frame `T = normalize(TEXCOORD3)`, `B = cross(N, T) * TEXCOORD3.w`, `N = normalize(TEXCOORD5)`; the result is not normalised again.
- Key shadows (both the key light's and a local light's key strength) fade on the geometric normal, every other term on the mapped one.
- A shader normalises TEXCOORD5 only when something needs it, a sphere map or a normal map; then all its light terms share that normal, otherwise they read the interpolated one as is.
- `gloss` is a saturated material value; `rough = max(1 - gloss, 0.02)`, `a2 = rough²`.
- Baked light has a GGX lobe: `D = a2 / (π (NdH² (a2 - 1) + 1)²)`, `F = 0.96 * exp2(LdH (LdH * -5.55473 - 6.98316))` with no base reflectance, and `1 / (NdV (1 - a2) + a2)`.
  - Enlighten's direction is pushed up to the horizon first (`l = d + N max(-d·N, 0)`), adds `NdL / (NdL (1 - a2) + a2)` and scales by `|l|` and the same bounce as its diffuse, zero where `NdL` is zero.
  - A lightmap's direction is the raw SH vector, scaled `|sh| * 1.829114`, with `max((sh.w * 2 - |sh| * 1.5256567) * 0.886227, 0)` of the map reflecting the environment.
- Direct lights have a cheap lobe, the same for the key, local and rig lights: `exp2(p (sat(L·R) - 1))` with `p = exp2(gloss⁴ * 10 + 1.528766)`, times the light's visibility and a strength (`LightEnv[1].z`, a local light's high half of `.z`, a rig light's `.z` of its second row).
- Environment reflection is `max(c.x * min(exp2(NdV * -9.28), c.y) + c.z, 0)` with `c = gloss * (1.0416666, 0.475, 0.018229166) + (0, 0, -0.015625)`; it scales ambient at the reflection vector, vertex specular (COLOR1) and the cube map.
- `MESH_SPECULAR_ENVIRONMENT` reads `sEnvironmentMap` at LOD `(1 - gloss) * Object[9].w`; `rgb * Object[9].xyz * a`, squared, is the sky, kept to `Object[11].w` of itself where the summed visibility of every direct light is low.
- Scene lights' specular and visibility take the key shadow and the rig's balance as their diffuse does; the rig's own are added after.
- Water's forms add a base reflectance: `F = 0.96 * exp2(…) + 0.04`, and the environment term becomes `e + (gloss * 0.25 + 0.75 - e) * 0.04` before its `max`.
- A material may read its mapped normal for itself, as a rim term; two blended normal maps are one tangent-space vector over the same frame.
- A glow target's alpha, where a material writes it, is its colour alpha, faded by the transparent layer in front the same way.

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
