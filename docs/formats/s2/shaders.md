# S2 shaders: effect packs, programs and how a material picks its shaders

S2's renderer is D3D11 with Shader Model 5.0 shaders compiled offline and shipped in five effect packs.
A material's compiled data names a CRC per pass; the renderer looks the program up in the packs by effect, features, CRC and quality.
This file covers the packs, the effect and feature tables, program keys and the parameter (constant buffer and texture) bindings; what the shaders compute is in [lighting](lighting.md), the passes of a frame in [frame](frame.md), the material class in [materials](materials.md).
Tools: `research/2026-11-03/s2d1/` (`fxpack_s2.py`, `dxbc_disasm.py`, `exe_tables.py`).

## The packs [LOCAL fxpack_s2.py] [EXE2 0x14040d310, 0x1408ecb80]

- S2 ships `MC2_pc_Shaders_mem.t3fxpack` and `MC2_pc_Shaders02.t3fxpack` to `05`, each alone in its own ZCTT archive; the exe lists them by the pattern `*.t3fxpack` (0x14040d310).
- Inflated, a pack is: `u32 magic 0x844ff3c8, u32 version 157, u32 programCount, u32 shaderCount, u32 headerSize`, the shader table, the program table, then the shader blobs up to the end.
- The loader 0x1408ecb80 checks the magic and that the version equals the exe's own (0x1408ec7c0), then reads `headerSize − 20` bytes and parses both tables from them.
- A shader record is 28 bytes: `u32 type` (0 vertex, 1 pixel, 2 geometry, 3 compute), `u32 usage[4]`, `u32 offset`, `u32 size`; every type-3 blob holds a `cs_5_0` program and every type-2 one a geometry shader with an `OSG5` signature. [LOCAL t3_fxpack_test.dart]
- `usage` is a 128-bit set of the parameter ids the shader binds (see "Parameters"); the loader ORs it into the pass's and the program's sets.
- A program record (0x1408ec9b0) is `u32 effect, u32 features[3], u64 materialCrc, u32 quality, u32 passCount, u32 samplerCount`, then `samplerCount × u32[3]`, then per pass either `u32 state[3], u32 stateMask[3], i32 shader[3]` (vertex, pixel, geometry; −1 for none) or, for effects of kind 5, `u32 state[3], i32 shader` (compute).
- Shader indices out of range are ignored; a shader object is created once per index and shared by every program that names it.
- A program whose quality bit is not enabled is skipped as a whole (0x1408ecfa4).
- All five packs parse to exactly their header size:

| pack | programs | shaders | material CRCs |
|---|---|---|---|
| `_mem` | 86,439 | 35,320 | 269 |
| `02` | 91,031 | 32,669 | 245 |
| `03` | 82,351 | 27,539 | 218 |
| `04` | 85,751 | 29,574 | 228 |
| `05` | 115,087 | 46,186 | 321 |

- Over all packs: 171,288 shader blobs (157,874 pixel, 12,779 vertex, 625 compute, 10 geometry) and 486 distinct material CRCs; packs 02–05 add 74–162 CRCs each to `_mem`'s.
- The 129 shaders the oracle compiled over the whole treasure-room intro all come from `_mem`. [ORACLE2 ep201 Treasure Room Intro]
- A material CRC's programs can be spread over the packs: `_mem` holds the snow golem's pumpkin face (`9f5ea5221dd5788d`) unskinned only (static 0x100, 0x110) and `02` and `03` hold its skinned 0x108 too, and Minecraft2.exe draws the golem's skinned face carved and lit, so the exe finds a program by its key in any pack; the packs agree on every key they share (448 keys of the face and its side material, shader for shader). Ep201's and Ep202's slices have 12 such CRCs (Jesse's female arms, the Wither Storm's heads, the beacon beam, the sky dome, the golem's face). [ORACLE2 ep202 Ride B shooting gallery debug start, `$MCSM_DATA/evidence/ep202p/oracle/golem3`] [LOCAL fxpack_s2.py]

### A shader blob [LOCAL fxpack_s2.py, dxbc_disasm.py]

- A blob starts with Telltale's binding table: `u32 n, u32 dxbcSize`, for vertex shaders 8 more bytes (the vertex inputs it reads, as a 64-bit set), then `n` records of 7 bytes `{u8 parameter, u8 0, u16 size, u8 slot, u8 samplerSlot or 0xff, u8 0}`.
- `size` is the parameter's size in 32-bit scalars for constant buffers and 0 for textures; `slot` is the register (`cb#` or `t#`), `samplerSlot` the `s#` that samples the texture.
- The DXBC container that follows holds only `ISGN`, `OSGN` and `SHEX` chunks: no reflection (`RDEF`), so names come from the binding table and the exe's parameter tables.
- Every shader is SM 5.0; the 171,288 blobs use 109 distinct opcodes, dominated by `mul`, `mad`, `mov`, `add`, `dp3`, `f16tof32`, `dp4`, `max`, `div`, `if`.
- Ten blobs are geometry shaders, two in each pack; none is in the treasure room's programs. [LOCAL dxbc_gamedata_test.dart]

### Geometry shaders [LOCAL dxbc_disasm.py, glsl_geometry.dart]

- Both of a pack's geometry shaders serve FX_BokehRaster (effect 173, `ScreenSpaceFX/RasterizeBokeh.fx`, a post effect of kind 3 despite its id among the compute effects) with static feature `BOKEH_GS`; `_mem`'s are 35307 (with `BOKEH_ABERRATION`, `BOKEH_SCALE_OCCLUSION`) and 35312 (with `BOKEH_ZTEST`).
- Each takes one point (input `TEXCOORD0.x` the sprite size, `TEXCOORD1`, `COLOR0`, `SV_Position.xy` its centre) and emits one four-vertex triangle strip unconditionally (`maxout 4`, one `cut`): corners centre ± size·(1, colour.w), with `TEXCOORD1` = (0,0), (1,0), (0,1), (1,1) and `SV_Position.zw` = (1, 1); it binds no resources.
- The vertex stage before it (35306, 35311, 35315, 35317) reads a `POSITION` (a point's UV), samples the depth-of-field input at level 0 for the sprite's colour and size, and is drawn as a point list; a camera's `Use Bokeh` (module_camera.prop) and the `Render - Bokeh Quality` pref turn the effect on.
- With `Use Bokeh` on, the exe draws the sprite path (CS_BokehSprites 35302, then 35309/35310) at `Render - Bokeh Quality` 1, 2 and 3 on the oracle; no capture draws with a geometry stage, so the geometry form is checked by compiling only. [ORACLE2 ep201 Treasure Room Intro, cmp-bokeh, cmp-bokeh1, cmp-bokeh2]
- Operand modifiers appear on `add`, `mad`, `dp2`–`dp4`, `mul`, `mov`, `lt`, `exp`, `max`, `ge`, `movc`, `frc`, `min`, `div`, `sqrt` (float) and `iadd` (integer); a negated `mov` source is a float sign flip. [LOCAL research/2026-11-03/s2d2] [ORACLE2 ep201 Treasure Room Intro]

## Effects [EXE2 0x140127f50] [ORACLE2 tables dump]

- The exe registers 186 effects in a table of 0xa8-byte records at 0x1410d3e30 (name, `.fx` file, defines, kind at +0x24; lookup 0x14012de10).
- Kinds: 0 scene (material) passes, 1 particles, 2 shadow application, 3 full-screen post, 4 simple, 5 compute.
- The scene effects: 0 `Mesh` (SCENE_PASS_MAIN), 7/8 the NPR line rasterisers (compute-generated lines), 9 `ScenePreZ`, 10 `ScenePreZLines`, 11 `SceneForceLinearDepth`, 12 `SceneShadowMap`, 13 `SceneGBuffer`, 14 `SceneGBufferLines`, 15–17 toon outlines, 27 `DynamicLightMap`.
- Post effects include 18–19 glow, 20–24 depth of field, 25 motion blur, 26 `FX_PostColor`, 29 FXAA, 30–32 SMAA, 33 `FX_CreateBufferRGBM`, 34–36 linear depth and down-sampling, 51–70 MSAA line resolves, 71 `FX_FinalResolve`, 88–119 separable Gaussian glow (`FX_NewGlowH/V`, 16 widths each), 120 `FX_NewGlowPresent`, 121–131 the new depth of field, 132–148 HBAO (five qualities, deinterleave, atlas, reinterleave, four blur widths), 173 `FX_BokehRaster`.
- Shadows: 76–79 directional and projected shadows, 80–85 light-environment shadow mark and apply, 86 `ShadowVolumeApply`.
- Compute (kind 5): 151–172 and 174–176: skinning, line generation, light depth parameters, light clustering, shadow cascades, caster culling, EVSM blurs (`CS_EnvLightMakeEVSM_*`), depth reduction, Bokeh sprites, Enlighten dusters; 181–185 are tool-only.
- The full table is written by `exe_tables.py` from the oracle's memory dump (`oracle/tables.gdb`).

## Features [EXE2 0x140127f50, 0x1408ecff0] [ORACLE2 tables dump]

- 83 features in 0x48-byte records at 0x1410d2680 (define, description, short name); a program's 96 feature bits split into bits 0–51, the static features, and bits 52–82, the dynamic ones (0x1408ecff0, 0x1408ed060).
- Static: 0 TELLTALE_TOOL, 1 SKINNING_ON, 2 SKINNING_SINGLE, 3 SKINNING_COMPUTE, 4 LGT_TEXTURE (lightmapped), 5 STATIC_SHADOW_TEXTURE, 6 VERTEX_COLOR, 7 SOFT_DEPTH_TEST, 8 ALLOW_HBAO, 9–15 particle options, 16–31 post options (levels, radial blur, tonemaps, vignette, depth of field), 32–36 Bokeh, 37 DEBUG_HBAO, 38 DOF_VIGNETTE, 39–40 brush, 41 POST_TEXTURE_ARRAY, 42 SHADOW_INPUT_2x, 43 POST_SHADOW_SDSM, 44–45 shadow resolution, 46–47 shadow apply, 48–51 HBAO options.
- Dynamic: 52 VAR_RIM_LIGHT, 53 MESH_SPECULAR_ENVIRONMENT, 54 VAR_SHADOW, 55 ENV_LIGHTING, 56 CIN_LIGHTING, 57 ENV_KEY_LIGHT, 58 ENV_KEY_LIGHT_SHADOW, 59 ENV_LIGHT_2X, 60 ENV_LIGHT_3X, 61 ENL_TEXTURE, 62 GLOW_OUTPUT, 63 GBUFFER_OUTPUT, 64 VAR_CLIP_PLANE, 65 VAR_CAMERA_CLIP_PLANES, 66 MESH_SHADOW_CASCADE, 67 MESH_SHADOW_DEPTH2, 68 MESH_SHADOW_OUTPUT_COLOR, 69 ALPHA_TEST, 70 VAR_ALPHA, 71 VAR_SHARP_SHADOWS, 72 VAR_OUTPUT_DEPTH, 73–75 depth/frame-buffer fetches, 76–81 NPR line options, 82 VAR_DEBUG.
- Quality is a separate field, 0–3; the exe's technique names are T3_TECH_HIGH, MEDIUM, LOWPLUS, LOW (`_QHI`, `_QMD`, `_QLP`, `_QLO`). [INF]
- Every Mesh program the oracle used in the treasure room has quality 0. [ORACLE2 ep201 Treasure Room Intro]

## How a draw picks its program [EXE2 0x14036a3b0, 0x14040dc20, 0x14040ff60, 0x14012efd0] [ORACLE2 ep201 Treasure Room Intro]

The port is `packages/mcsm_look/lib/src/render/materials/program_choice.dart`; its rule tables are generated from the oracle's dump of the exe's tables (`research/2026-11-04/s2r/program_tables.py`).

### Families [LOCAL material_sweep, fxpack_s2.py, program_select.dart]

- The loader files each program under (effect, static features, material CRC) through 0x14040fbc0 and then under its dynamic features (0x14040fe90); engine effects carry the CRC 0x01ca05dd487b6523, which the packs store as 0 on every engine-effect program.
- A material's `T3MaterialPassData.mMaterialCrc` is that CRC; its pass type picks the effect:

| pass type | effect |
|---|---|
| 0 | 0 Mesh |
| 1, 2, 5 | 9 ScenePreZ, 12 SceneShadowMap, 13 SceneGBuffer (one CRC shared by the three pass types; taken in that order [INF]) |
| 3 | 14 SceneGBufferLines |
| 6 | 16 SceneToonOutline2 |
| 7 | 11 SceneForceLinearDepth |
| 8 | 153 CS_LineGeneration |
| 9, 10 | 7, 8 the NPR line passes |
| 11, 12 | no program in any pack |

- One generic CRC, 0xbacd97ed15ee32ce, serves pass types 1, 2 and 5 of most opaque materials.
- Of the treasure room's 414 pass CRCs, 146 have programs; the pass-0 CRCs of 68 material slots and the CRCs of pass types 11 and 12 have none.
- A family holds every quality × static × dynamic combination (the interior's 0x6d31eeed94d31b31 has 832); several programs share one shader, e.g. the Mesh pixel shader 3791 serves ALLOW_HBAO with and without MESH_SPECULAR_ENVIRONMENT.
- Each pass's `state`/`stateMask` words are zero in 80,404 of `_mem`'s passes; draw states come from the draw (below).
- Which compiled slot a draw takes is chosen by the instance's creator (instance +0x70); slot 1 lacks pass type 3, so it is the material without the line G-buffer pass. Every draw of the treasure-room frame matches slot 0's programs. [INF]

### Static and dynamic requests [EXE2 0x14036a3b0, 0x1407bbcb0, 0x1401ca2b0]

- The mesh batch submission (0x14036a3b0) builds the dynamic request per material instance and pass: the pass list entry's bits, the frame's, the light group's, the render context's flags (+0x9c), VAR_SHADOW when shadows are received, the line flags 24–27 from the material's line keys; it then ANDs the context's mask (+0x20) and the instance's allowed mask (+0xfc).
- The instance's allowed mask (0x1407bbcb0) is the complement of its light model's excluded bits (record +0x18 of the 12 light models at 0x1410e86c0: 3 for Unlit, VertexLit, Diffuse, Phong and Toon, 0 for PhongGloss, 1 for the PBS, Cloth, Hair, Skin and Hybrid Cloth models), less the rim light unless `Material - Light Rim Enable`, the buffer fetches 21–23 unless the shader inputs' bit 16, and GLOW_OUTPUT unless channel bit 9 or a glow-intensity parameter.
- What the port asks: static SKINNING_ON | SKINNING_COMPUTE for skinned meshes, LGT_TEXTURE when the scene's lightmap data lists the mesh, ALLOW_HBAO; dynamic the light environment's bits, the pass's (MESH_SHADOW_CASCADE for the cascade pass, VAR_CAMERA_CLIP_PLANES for the light shadow passes), ALPHA_TEST for blend modes 2–4 and 10–14, VAR_ALPHA for 1, 2, 8–10, and VAR_LINE_DEPTH_ALPHA_TEST for translucent draws.
- A draw is translucent when its blend mode is neither 0 nor 3, or `Render Constant Alpha` is set, or `Render Force As Alpha`. [EXE2 0x14036a3b0]
- Whether the exe asks VAR_LINE_DEPTH_ALPHA_TEST of opaque draws is open: both programs exist and share their shaders.

### The lookup's rules [EXE2 0x14012efd0, 0x14040ff60, 0x140173830] [ORACLE2 tables dump]

- The lookup hashes the dynamic bits; when no program has them, 0x14012efd0 trims the request and looks again (the miss is cached).
- Trimming: each static feature and each requested dynamic feature adds the dynamic bits it implies (feature record +0x28: ENV_KEY_LIGHT_SHADOW implies ENV_KEY_LIGHT, ENV_LIGHT_2X implies ENV_LIGHTING, ENV_LIGHT_3X both, SOFT_DEPTH_TEST VAR_ALPHA, the fetches their partners); the effect's dynamic mask for the quality applies (effect record +0x84 + 4q; Mesh 0x10e00fff, ScenePreZ ALPHA_TEST only, SceneGBuffer ALPHA_TEST | VAR_ALPHA | VAR_OUTPUT_DEPTH, SceneShadowMap bits 13–17).
- Then each remaining bit drops when its feature excludes the quality (+0x30) or the platform (+0x34, PC is bit 2), when its required static bits (+0x18) are missing or its excluded ones (+0x20) present, or when the render level is outside its range (+0x38, +0x3c).
- The level is 1 (0x140173830 maps the render-feature level 9 to 1): the ENV and Enlighten features, GLOW_OUTPUT and GBUFFER_OUTPUT need at least 1; VAR_RIM_LIGHT, VAR_SHADOW, VAR_SHARP_SHADOWS and STATIC_SHADOW_TEXTURE allow at most 0, so they never draw.
- GLOW_OUTPUT is excluded at qualities 0 and 3, so the treasure room's quality-0 Mesh programs never carry it.
- The effect record's static masks (+0x64 + 8q) allow Mesh SKINNING_*, LGT_TEXTURE, STATIC_SHADOW_TEXTURE, ALLOW_HBAO and TELLTALE_TOOL, and the depth effects only skinning; the port trims static requests by the same per-feature rules. [INF]
- With no program after trimming the draw goes without one; the port then takes the family member with the most of the asked bits and no others.

### Draw states [ORACLE2 ep201 Treasure Room Intro] [EXE2 0x14036a3b0]

- Main pass (reversed depth): opaque and alpha-tested draws test equal against the pre-Z depth and write none; translucent draws test greater-equal and write none.
- Translucent target 0 blends by blend mode: source alpha / one minus source alpha for 1, 2 and 10, one / one for add (5), and S1's table for the rest ([telltale/visual/materials](../telltale/visual/materials.md) "Blend states"); the alpha channel is zero / zero.
- Target 1 (glow) is written whole by opaque glowing materials and masked off for others; a translucent glowing draw blends it like target 0 with alpha masked off (mask 7), and an add blends all of it.
- Pre-Z and G-buffer write depth with greater-equal, shadow maps with less-equal.
- A draw is double-sided, culling none, when the material's `Material - Double Sided` is set or its mesh batch's usage has bit 4; otherwise it culls back faces, or front faces when its render scale mirrors it: the render object keeps `Render Global Scale` × `Render Axis Scale` per axis (+0x2ac–0x2b4, 0x14036cca0), and the draw culls front when y · x · z of those is negative (state field 4: 0 none, 1 back, 2 front) [EXE2 0x14036a82d–0x14036a84e, 0x14036ac26–0x14036ac6f]. The dialog timer's right mask, which `ui_dialog_timer.chore` scales by a negative x, draws so; ep201's key art mirrors `obj_matteMountainsWithTreesA` (x −1) the same way.
- The submission sets depth test from `Render Depth Test`, the function from `Render Depth Test Function` − 1, and the stencil from `Render Mask Write` and `Render Mask Test` (0x80 masks). [EXE2 0x14036ab95]

### Checked [LOCAL draw_check] [ORACLE2 ep201 Treasure Room Intro]

- Over the 120 mesh draws of the frame dump's main, G-buffer and shadow passes, the port's choice draws with the exe's vertex and pixel shaders in 119, always with an exact key, given the light bits the exe's program names (the light environment is checked by `light_check.dart`); every draw state matches.
- The one miss: the foliage flowers' cascade shadow draw binds pixel shader 8859, which no program of its CRC pairs with its vertex shader 8799. Open.

### What a slice ships [LOCAL slice_programs.dart, program_count.dart]

- `selectDrawablePrograms` (tools/mcsm) keeps a material program when one of the slice's mesh passes draws its (effect, CRC), its static bits are what such a mesh asks for after trimming, and its dynamic bits are a set the trimming leaves unchanged; every request trims to such a set, so no draw misses its exact program while the packs hold it.
- The treasure room's slice holds 8,272 programs and 3,648 shaders; the rule keeps 5,978 programs and 2,529 shaders (2,453 of them material shaders), HBAO on or off alike.

## Per-draw constant buffers [EXE2 0x14052e760, 0x14035ea10] [ORACLE2 ep201 Treasure Room Intro]

The port is `packages/mcsm_look/lib/src/render/buffers/draw_buffers.dart`.

### BufferObject [EXE2 0x14052e760, 0x14035ea10, 0x1401a3980, 0x14035a790]

- The mesh draw builds an object block (initialised by 0x1401a3980) from the render object and passes it with the world matrix to 0x14052e760.
- The world matrix is scale(render scale) · the agent's world (row-vector, row-major; Matrix4 storage has the same layout); the rows of the 3×4 sWorldMatrix are its first three columns.
- sPrevWorldMatrix takes a world position to where it was last frame: the product (row vectors) of two matrices the render object keeps, the inverse of its world and the world it last drew with, which its draw copies from the world after drawing [EXE2 0x14052e760, 0x14035ee3f–0x14035ef1d, 0x14036103f]. A still object's is the identity up to rounding whatever its rotation, a spinning one's its rotation since the last frame about its place [ORACLE2 ep201 Treasure Room Intro, cs_Enter_1 1.0 s, eids 572–815 and 937; ep201 recap, cs_Enter_16].
- The still objects' rotations come out bit for bit with the rigid inverse (the rotation transposed, the translation turned back through it) and the exe's product; their translations within 1e-5, so the exe's inverse comes from somewhere else (the agent's transform, untraced) [LOCAL prev_world_test.dart].
- The G-buffer's vertex stage turns the world position by it and projects it with the previous view-projection; the motion vector it writes is (this frame's NDC − last frame's) · 0.25 + 0.5 in the RGBA8 target's z and w, which FX_MotionBlur reads [LOCAL SceneGBuffer bodies].
- sObjectAlpha is `Render Constant Alpha` × `Render Constant Alpha Multiply` while Constant Alpha is ≥ 0 (its handler stores −1 and clears the flag for negative values), else 1 [EXE2 0x1403621f0, 0x14035ea10].
- sObjectMaterialTime is `Render Material Time`; sObjectRimBumpDepth `Render Rim Bump Scale`; sObjectDiffuseColor `Render Diffuse Color` raised to 2.2.
- sRecieveShadowsIntensity is max(`Receive Shadow Intensity`, 0); sRecieveShadowsDoublesided 1 or 0 by `Receive Shadows Doublesided`.
- The brush: near and far detail bias are `Render Brush Near/Far Detail Bias` × 10, the scale min(max(`Render Brush Scale` × 0.5, 0), 0.5) + 0.5 with `Render Brush Force Enable`, the scale-by-vertex 0 when `Render Brush Scale By Vertex` is set, else 1.
- The reflection rows are the reflection probe's matrix (identity without one), its colour sqrt(max(colour × intensity, 0)) × scale, its mip count 1 + ⌈log2 mips⌉; without a probe sReflectionIntensityShadow is never initialised (the oracle shows stack bytes).
- sEnlightenUVTransform is the render object's Enlighten transform, (1, 1, 0, 0) by default.
- sStencilRef and sStencilMask: 0 and 0x80 masked when `Render Mask Write` is 1 and `Render Mask Test` is not 1 (reference 0x80 for a test of 2); otherwise the mask is left unset (all ones on the oracle).
- The scalars between members (51, 55, 58, 59) are not written.

### BufferInstance [ORACLE2 ep201 Treasure Room Intro]

- sLightmapTransform is the mesh's `Render Scene Lightmap Data` entry for quality 0: offset xy, scale zw; sLightmapPageIndex its page × 3.
- sTexCoordTransform0–3 are the mesh's UV transforms per set as (offset, scale), (0, 0, 1, 1) without one.
- sMeshPositionScale, sMeshPositionOffset and sMeshPositionWScale are the mesh's position decode; sBatchLightmapIntensity is 6 and sAlphaRef 0 in every draw of the capture.
- The function that fills it is not traced; the page factor and the intensity rest on the capture.

### BufferMeshBatch [ORACLE2 ep201 Treasure Room Intro]

- The cascade shadow pass binds it (u32s): sMeshBatchIndex the batch's place among its mesh's shadow batches, sMeshBatchStartIndex its first index, sMeshBatchNumPrimitives its index count ÷ 3, sMeshBatchAdjacencyStartIndex 0; all 25 such draws match.

### Checked [LOCAL draw_check]

- Over the 117 draws that bind BufferObject and BufferInstance, every BufferInstance matches bit for bit, and BufferObject matches in every member but sReflectionIntensityShadow (stale in the exe) and the unwritten scalars, except the world matrices of 20 draws of animated objects (skulls, dragon head, prismarine, clouds), whose session poses differ from the exe's at that frame.

## Parameters [EXE2 0x14045c440] [ORACLE2 tables dump]

- The exe registers 124 effect parameters (0x28-byte records from 0x14111aa20: name, class, size in scalars, id) and 411 constant-buffer members (0x20-byte records: name, buffer id, value type, array count, scalar offset).
- Ids 0–28 are constant buffers: 0 BufferCamera (168 scalars), 1 BufferScene (100), 2 BufferScene_Tool, 3 BufferObject (60), 4 BufferInstance (32), 5 BufferLights (240), 6 BufferLightEnv (104), 7 BufferLightCin (56), 8 BufferSkinning, 9 BufferShadow (152), 10 BufferParticle, 11 BufferSimple, 12 BufferGaussian, 13 BufferPost (184), 14 BufferBrush, 15 BufferLightEnvData_High (3,072), 16 BufferLightEnvData_Medium (1,408), 17 BufferLightEnvData_Medium2 (96), 18 BufferLightEnvView, 19 BufferLightAmbient (12), 20 BufferShadowVolume (80), 21 BufferMesh, 22–24 batch buffers, 25 BufferHBAO (60), 26 BufferMaterial_Tool, 27 BufferMaterialBase, 28 BufferMaterialMain.
- BufferMaterialBase and BufferMaterialMain have no registered members and size 0: their sizes are the material's `mParameterBufferScalarSize[0]` and `[1]`, their layout its `T3MaterialParameter.mScalarOffset`s.
- Ids 29–43 are structured buffers (skinning, vertex and index streams, indirect arguments, depth range, light-env depth parameters, light indices, lights, shadow cascades, Enlighten dusters).
- Ids 44–123 are textures, among them 59 sLinearDepthMap, 60 sAlphaMeshLinearDepth, 77 Sampler_HBAO, 78 sLightGrid, 79 sLightEnvShadowGoboMap, 80 sStaticShadowVolume, 81–82 sEVSMShadow0/1, 83–84 the SMAA lookups, 86 sTetrahedralLookup, 87 sLightMap0, 88 sBoneMatrices, 89–104 sMaterialInput0–15 (the material's textures), 111–118 sPostInput0–7, 123 sEnlightenMap.
- Members found so far: BufferCamera holds sViewProjectionMatrix (offset 0), sTransposeViewZ (16), sTanCameraHFOV/VFOV (20, 21), sCameraNear/Far (22, 23), sExposure (24), sExposedColorToBuffer (25), sBufferToExposedColor (26), sCameraAspectRatio (27), sUnprojectDepthParam (28), sInvGameSize (30), sCameraPosition (32), sViewport (36), sBackbufferParams (40), sHBAOBufferParams (44), sProjectionMatrix (48), sViewMatrix (64), sInvViewMatrix (80), sInvViewProjectionMatrix (96), sPrevViewProjectionMatrix (112), sViewToPrevViewMatrix (128), sCameraFilterSize (144), sRelativePresentationScale (146), sCameraClipPlanes (148), sViewportInt (164).
- BufferObject: sWorldMatrix (3 rows, 0), sPrevWorldMatrix (12), sObjectAlpha (24), sObjectMaterialTime (25), receive-shadow controls (26, 27), brush (28–31), sObjectDiffuseColor (32), sObjectRimBumpDepth (35), reflection (36–55), sEnlightenUVTransform (40), stencil (56, 57).
- BufferInstance: sLightmapTransform (0: offset xy, scale zw), sTexCoordTransform0–3 (4–16), sMeshPositionScale (20), sBatchLightmapIntensity (23), sMeshPositionOffset (24), sAlphaRef (27), sMeshPositionWScale (28), sLightmapPageIndex (31).
- The whole member list is in `exe_tables.py`'s output.

## Surface formats to DXGI [EXE2 0x14017dd80]

- 0x14017dd80 fills a table at 0x1410b75c0 with six DXGI formats per T3SurfaceFormat (typeless, linear, sRGB variants).
- ARGB8 → B8G8R8A8 (87, sRGB 91); RGBA8 → R8G8B8A8 (28, sRGB 29); RG8 → R8G8 (49); format 11 → R32_UINT (42); A8 → A8 (65); L8 → R8 (61), so luminance samples as red only; RGBA16F → R16G16B16A16_FLOAT (10); R32F → R32_FLOAT (41); DXT1 → BC1 (71, sRGB 72); DXT5 → BC3 (77, sRGB 78).
- `color_FFF`, the one format-11 texture, is therefore an R32_UINT texture of value 0xcc0f0f00. [LOCAL]

## Texture swizzle [LOCAL] [EXE2 0x140391680]

- The exe initialises `mSwizzle` to identity (0x3020100) and D3D11 binds textures as stored; the swizzle is baked into the material's compiled shader instead.
- `env_waterNormal1` (swizzle 3, 2, 1, 0, DXT5, material texture type 16) is read by the water material's pixel shader 8248 (`_mem`) as stored `.a` for X and `.b` for Y: the shader samples `t0.yzxw` and builds `(a, b)·2 − 1`, the reversed order of the swizzle.

## Translating DXBC: what the oracle runs [LOCAL DXVK shader dumps] [ORACLE2 ep201 Treasure Room Intro]

The oracle runs the exe's DXBC through DXVK 3.1.1's translator (dxbc-spirv), and its SPIR-V dumps (`data/evidence/s2d1/oracle/s2d1.zip`, folder `dxvk/`) say what each instruction becomes on the RTX:
- `mad` is GLSL.std.450 `Fma`; `mul`, `add` and `div` are plain `OpFMul`, `OpFAdd`/`OpFSub` and `OpFDiv`, not marked `NoContraction`, so the driver may fuse a `mul` with a following `add`.
- `dp2`–`dp4` are helper functions `x0·y0` then `Fma` lane by lane in order (`fma(a.z, b.z, fma(a.y, b.y, a.x·b.x))`), all marked `NoContraction`.
- `min`/`max` are `NMin`/`NMax` (the non-NaN operand wins) and `_sat` is `NClamp(x, 0, 1)`; `ne` is `FUnordNotEqual`, `eq`, `lt` and `ge` the ordered comparisons.
- `ftoi`/`ftou` clamp out-of-range values and send NaN to 0 by selects around the conversion; `f16tof32` is `UnpackHalf2x16`; `rcp` is `1.0 / x`; `discard` is `OpDemoteToHelperInvocation`.
- Every module asks for `SignedZeroInfNanPreserve` on 32-bit floats.
- `SV_InstanceID` is `gl_InstanceIndex − gl_BaseInstance` (D3D leaves out the draw's start instance), and the vertex stage's `SV_Position` and `SV_ClipDistance` outputs are decorated `Invariant`.
- Samplers come from a descriptor heap indexed by 16-bit push constants; textures and constant buffers are ordinary descriptor-set bindings (with DXVK's descriptor heap and buffers off, as the RenderDoc captures run).
- Our translation (`packages/mcsm_convert/lib/src/shader/`) follows these forms and keeps every other float operation in the shader's own order; swapped in for the exe's shader in RenderDoc's replay of the 3.533 s view, every Mesh, G-buffer, HBAO, glow and depth-of-field shader the frame draws gives the exe's targets bit for bit, FX_PostColor one pixel one level off, and SMAA's blend-weight pass 115 pixels up to 23 levels; without our `precise` the SMAA pass matches and the interior is one pixel one step off, so the residuals are the driver's own `mul`+`add` fusion (`data/evidence/s2d2/cmp*/cmp.json`).

## Backend settings: what impellerc's options change [LOCAL spv_variants.py, metal_plan.py] [ORACLE2 ep201 Treasure Room Intro]

impellerc's own output for our translations, swapped in for the exe's shaders on the treasure-room frame (`data/evidence/s2d2/cmp-backend*`, `metal.json`):
- Vulkan (RenderDoc on the oracle's RTX, 39 pixel and compute shaders): spirv-opt on or off and the float controls on or off give the same pixels in every combination run (off/on, on/off, on/on): 4 shaders differ from the exe on 195 pixels, the residuals above; GPU time per shader is the same within the clocks' noise. A first run with spirv-opt on looked broken because spirv-opt strips the names our rebinding read, so its descriptors stayed at impellerc's numbers; mapped through the unoptimized module's names, it matches.
- spirv-opt shrinks the SPIR-V by about a third (FX_PostColor 44 KB to 29 KB).
- Metal (this Mac, each recorded call replayed with the frame's own buffers, textures, samplers and targets): spirv-opt changes no pixel; fast math against safe math changes 1 or 2 pixels by a level on the lightmapped and character draws and 65 of SMAA's blend-weight pixels by a level (closer to the exe with safe math), and no time beyond the run-to-run noise (12 calls, 1.31 ms safe and 1.34 ms fast in all).
- Metal against the exe differs far more than either setting: FX_PostColor a level on a quarter of the pixels, the glow downsample up to 4 steps on 18,000, the lightmapped interior up to hundreds of steps on tens of thousands of pixels (its draws sample BC textures with 16× anisotropic filtering; the causes are not separated yet); the main pass's depth-equal test fails where the exe's depth pass (drawn by NVIDIA) and our vertex stage on Apple round differently, which on our own engine both passes do on the same GPU.
- The translation's own form decides Metal's cost far more than impellerc's options [LOCAL Metal System Trace, treasure room along the pinned route, 2026-11-04 build]: `precise` temporaries become SPIRV-Cross's `spvFMul`/`spvFAdd` helpers marked `[[clang::optnone]]`, a non-inlined call per multiply and add, and D3D's NaN rules for min, max and saturate are bit tests and selects. The player's slices take the fast form (plain temporaries; GLSL's min and max; a saturate that still sends NaN to 0 by a compare): GPU time per S2 frame 18.4 ms to 5.9 ms (p50 busy; p90 20.0 to 7.3), presented S2 frames 51 to 76 a second with no frame skipped; by class, in one run (exact 18.9 ms), the fast form for HBAO's nine shaders alone saves 6.9 ms, for the Mesh programs alone 4.1 ms, for all 11.7 ms. Its pixel cost against the exact form is a level or so on a few pixels: on set A1, at most 0.23 % of a frame's pixels differ and under 0.01 % by more than 2 levels; on the first-choice frame 0.009 % of the back buffer (max 15 levels on 5 pixels). The exact form stays for the oracle comparisons (`translateDxbc(exact: true)`, the translator's default; the slicer writes the fast form) ([KD-ep201-fast-shader-form](../../known-differences/KD-ep201-fast-shader-form.md)).

## What the vertex stage does [LOCAL research/2026-11-07/s2native/diff]

- Every pass of a mesh computes position by the same fused operations, with `gl_Position` invariant, and depth tests between passes rely on it: position `fma(p.xyz, Instance[5], p.w * Instance[7]) + Instance[6]`, a row `fma(z, r.z, fma(y, r.y, x * r.x)) + r.w`, clip `fma(z, C2, fma(x, C0, y * C1)) + C3`. A different rounding shows as black blocks of failed depth tests.
- A zero normal or tangent becomes the unit diagonal (0.57735).
- A material whose shader writes the tangent varying from a vertex format without tangents (3259dcd43a6243d2, 1c25e0b380f870f1, Ep205) gets the object's z axis in the world there. [LOCAL Ep205 shaders]
- Mesh's vertex stage lights: ambient at the normal into COLOR0, at the reflection into COLOR1, each by the light environment's baked scale.
- Skinned vertices arrive in the world, position as TEXCOORD7 and normal and tangent as they are.
- A material may move its vertices, by sine waves over vertex colour or a constant offset; those shaders take depth before the offset.

## Storage images [LOCAL research/2026-12-12/uav/scan_uavs.dart, scan_cooked.dart]

- Only compute shaders declare typed UAVs: no vertex, pixel or geometry shader of the five packs has one. The float
  ones have the return type FLOAT in every component, whatever format the exe binds to them. They are a 2D texture in
  `CS_DepthReduction_Pass0` and `_PassN`, `CS_ComputeTest` and the EVSM blurs (`CS_EnvLightMakeEVSM_Blur0` to
  `Blur4`), a 2D array texture in `Blur0` and the vertical blurs, and a typed buffer in `CS_DepthReduction_PassFinal`,
  `CS_LightDepthParameters` and `CS_ShadowCascades_Auto` and `_Manual`. The others are UINT: buffers of the Bokeh
  sprites, the caster culling, the line generation, the indirect draws and the cascades, and the 3D texture of the
  light clustering. The exe binds the moment array as R16G16B16A16_UNORM and the depth range of `PassFinal` as
  R32G32B32A32_FLOAT ([frame](frame.md)).
- The translator declares every float storage image `rgba32f`, which is wrong for a UNORM view such as the moment
  array's. No translated program that the port draws with declares a storage image: an episode's cooked libraries hold
  only the vertex and pixel programs of the mesh and depth passes, 1,288 to 1,652 programs for each of Ep201 to Ep205,
  none with a storage image. The port runs its own compute shaders for these passes, which declare `rgba16` for the
  UNORM views.

## What the compute passes do [LOCAL dump_effects.dart]

- Cascades (CS_ShadowCascades_Auto, one thread per cascade): the depth reduction's range, clamped by BufferShadow row 33, splits on `lambda * log + (1 - lambda) * uniform`, lambda in row 31's `w` and the count in row 32's `w`.
- The cascade buffer has a row 0 of split depths over the far plane, then 13 rows per cascade after `13 * cascade`: 1 and 2 the fitted matrix's x and y, 3 and 6 its depth, 4 and 5 its texture form, 7 the blur width, 8 to 13 the clip planes.
- Each cascade fits an orthographic box to its slice of the camera frustum in light space; rows 31 and 32 `xyz` are the scene's bounds, which limit the depth.
- Blur width is `row 33 z * 0.5 * resolution / sqrt(box area)`, clamped to 4.5; rounded and capped at 4, it picks one of four pass pairs, whose indirect dispatch sizes are 24 words per cascade, the unused pairs zero.
- Moment maps (CS_EnvLightMakeEVSM_Blur): the horizontal pass turns two MSAA depth samples into four moments and averages them, and each pass blurs a row or column in shared memory with tap weights `clamp(width + 0.5 - k, 0, 1) / (2 * width)`.
- Caster culling (CS_CullShadowCasters): one thread per batch tests its bounding sphere against each cascade's six planes and writes five-word indirect draw arguments and the first cascade.
- Light clustering (CS_LightClustering): one thread per 32-pixel froxel on logarithmic depth slices writes a 128-bit light mask; light rows hold the position and an inverse range as a half, negative for a spot, whose axis and cone cosine sit 128 rows on.
- Skinning (CS_ApplySkinning): source vertices hold the position at 0, four 16-bit weights at 12, four bone bytes at 20 and packed normal, tangent and binormal at 24, 28 and 32; bones are three rows each.
- Lines (CS_LineGeneration): one thread per triangle with adjacency, six indices with tips between the corners. An edge is a boundary when its tip meets the opposite corner, a crease between 50 and 179 degrees, and jagged when the triangle faces the eye and its neighbour doesn't.
- Smooth lines run where the interpolated normal turns from the eye across two of a triangle's edges. A form with both creases and smooth lines has an empty body.
- A line is six vertices, its quad's ends doubled, each a half-float clip position and a float position with a distance fade.
