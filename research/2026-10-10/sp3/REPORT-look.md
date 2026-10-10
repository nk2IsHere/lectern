# SP3 look research: how MCSM S1 renders, and how to reproduce it in flutter_scene

Research subagent report, saved by the executor (subagents can't write report files). Game-derived outputs are off-repo in `/Volumes/external/mcsm-data/research/2026-10-10/sp3/look/`; renders are in its `renders/` folder.

**Tags:**
- **[EXE]** read from GameApp.exe or its shader packs (machine code or bytecode);
- **[LOCAL]** measured on our data;
- **[SRC]** TelltaleToolLib (TTL) @ecf45ba, reference only;
- **[INF]** inference.

flutter_scene paths are relative to `pub-cache/hosted/pub.dev/flutter_scene-0.24.3/`.

## Summary

- **S1 PC is a Direct3D 9, shader-model-3 renderer with no toon or cel lighting.**
  - GameApp.exe imports `d3d9.dll` and `d3dx9_43.dll`, and the packs say "Microsoft HLSL Shader Compiler 9.29.952.3111" [EXE].
  - I parsed the compiled shader packs exactly (layout per TTL's MCSM branch) and recovered the effect and feature enums from the exe.
  - No compiled Mesh program uses `TOON_LIGHTING`, `TOON_ENV` or `CARTOON_OUTLINE`, in any pack [EXE/LOCAL].
- **What makes the look:**
  - baked lightmaps on the environment (40% of all S1 materials);
  - per-object Lambert lighting with a "wrap" term, from at most 4 lights chosen by light group, with linear-squared falloff;
  - spherical-harmonics light probes ("LightEnv") on characters;
  - linear fog on view depth;
  - a screen-space shadow term;
  - inverted-hull outlines on a few mobs and blocks (334 S1 materials);
  - a colour post pass (tonemap, levels, vignette, DOF), which is off in the treehouse.
- **The shading is rebuilt from disassembled bytecode,** with program and shader indices given below.
- **It works in display (gamma) space** [INF, strong]: textures are sampled raw, the HDR buffer is only RGBM round-tripped (`sqrt` encode, then square decode), and nothing applies a gamma curve.
- **flutter_scene can host this faithfully with custom `.fmat` materials.** I proved the core in a throwaway app: the treehouse renders with the reconstructed lightmap shader, Telltale fog, and per-object Telltale lights from the light agents, in about 1.4–2.3 s per frame set.
- **Recommendation: Option B.** A Telltale effect model as a family of `.fmat` materials, with lighting parameters computed on the CPU per object, as Telltale's own per-object light buffers are. `ShaderMaterial` only where `.fmat` can't reach.

## Materials

**Shader system [EXE]:**
- **Packs:** `MCSM_pc_Shaders_mem.t3fxpack` (version 13, magic 0x844FF3C8, 41,500 programs, 5,650 shaders), plus per-episode packs: Shaders105/106/107 (1,448 / 865 each) and Shaders108 (2,888 / 1,393).
- **Pack layout:** a ZCTT container. The inflated stream is a header, then a shader table (24 B each), a program table, then shader data, and the tables end exactly at the data offset.
- **Shader wrapper:** each shader is `u32 0x13375005, nParams, codeSize, …` followed by the D3D9 token stream.

**Effect-type enum** (`fxeffects.py`): 0x5c-byte records from 0xdec378. The ones that matter:

| Index | Effect |
|---|---|
| 0 | Mesh (`NormalMap3Lights.fx`) |
| 7 | SceneGlow |
| 8 | SceneShadowMap |
| 9 | SceneGBuffer |
| 10 | SceneToonOutline |
| 11 | SceneToonOutline2 |
| 12 | SceneToonOutline2_GBuffer |
| 14/15 | Glow prepare / glow |
| 22 | FX_PostColor |
| 23 | DynamicLightMap (DIFFUSE_LIGHT_ONLY) |
| 25 | FXAA |
| 26–28 | SMAA |
| 29 | FX_CreateBufferRGBM |
| 40–44 | Brush outline |
| 47–50 | Directional / projected shadow apply |
| 55–63 | New DOF |

**Feature enum** (`fxfeat_slots.py`): 0x20-byte records from 0xdeda78.
- **0–46 are static, in order:** TOOL, SKN, 1SKN, NM, EM, ENV, DM, DNM, TDM, SDM, SM, AO, SSS, GLOSS, **LM (14)**, SSM, GLOW, TENV, TLGHT, OUT, SSUV, VC, SOFTZ, the particle features, the POST_* features, BRUSH_*.
- **47–64 are dynamic:** **DIFF 47, SPEC 48, SH 49**, RIM, SENV, **SHADOW 52, FOG 53**, CC, CLIP, **ATST 56**, A, BRUSH, PCF, SHARP, ODEPTH, LINZ, FBFETCH, LDFETCHB.
- **Cross-check:** effect 22 uses bits 0 and 29–40, and particles use 22–28, which confirms the numbering.

**Mesh features that actually occur** (all packs): skinning, BUMP, EMISSIVE, ENV, DETAIL, **LGT_TEXTURE**, VERTEX_COLOR, plus DIFF, SPEC, SH, SHADOW, FOG, CC, ALPHA_TEST, ALPHA, BRUSH, LDFETCHB. There are no toon features.

### Mesh shading formulas [EXE from disassembly; constant meanings INF]

**Lightmapped** (`LGT_TEXTURE + VAR_FOG`, program 1852; vs 907, ps 908):
```
L    = (lm.rgb * c30 * lm.a)^2 + vtxLight        // vtxLight = ambient c5 + c24 (+ 4 VS lights with VAR_DIFFUSE_LIGHT)
col  = L * (diffuseTex.rgb * diffuseColor)
col  = lerp(col, fogColor, fog)                  // fog = sat((viewDepth - near) * 1/(far-near)) * fogColor.a  (VS)
out  = max(col * c26.z, 0), alpha 1
```
- **Alpha test** (ps 946): `texkill` when `tex.a * v.a <= c34.w`.
- **Emissive** (ps 1306): adds `emissiveTex * albedo * c34.z`.

**Lightmap scale `c30`** = the texture's `mHDRLightmapScale` [INF, consistent with the data]. The slice already carries it in the texture sidecar (`hdrLightmapScale`). There are two encodings, and decoding `(rgb·a·s)²` gives the same range for both:

| Example | Encoding | Scale | Decoded mean | Decoded max |
|---|---|---|---|---|
| meshesA | type 17, DXT1 | 1.6–1.72 | 0.45 | 1.85 |
| meshesC | type 10, DXT5 RGBM | 6.0 | 0.57 | 2.13 |
| foliage | type 10, DXT5 RGBM | 6.0 | 0.89 | 2.50 |

**Dynamic lights** (VAR_DIFFUSE_LIGHT): 4 lights per object, packed as structure-of-arrays. Positions are in `c2..c4`, colours in a 4×3 matrix `c25..27`.
```
diff_i = sat(N·L̂_i * c16_i + c17_i)              // wrap: INF c16=1/(1+w), c17=w/(1+w)  ("Light Wrap Around")
att_i  = sat(c1_i * dist_i + c0_i)^2             // INF: 1 inside Light Min Distance → 0 at Light Max Distance
light  = Σ diff_i*att_i*color_i + ambient (+ SH)
```
- With a lightmap, this runs per vertex (vs 909).
- With SH or skinning, it runs per pixel. Example, ps 143 (skinned + SH + fog): `max(SH9(N), c14) + lights + ambient`, times albedo, then fog.

**Other terms:**
- **SH:** full L2 with 9 coefficients `c5..c13`, clamped to at least `c14`.
- **Specular** (VAR_SPECULAR_LIGHT, ps 21): banded, `sat(R·L*a+b)²*att`, not `pow`.
- **Shadow** (VAR_SHADOW): samples a screen-space shadow texture; `lerp(shadowColor, lit, 1 - shadow.a*intensity)`.
- **Vertex colour** (VERTEX_COLOR): added as light (`o1 = vc*c35.x + lighting`), not multiplied into albedo.

### Outlines [EXE]

- **`SceneToonOutline2`** (effect 11, vs 4002 / ps 4003) is an inverted hull extruded in clip space:
  - **Direction:** `dcl_normal1`, which is vertex slot 8 and our `_TOON_NORMAL`, projected to screen.
  - **Width:** `mToonOutlineSize × COLOR1.x × 0.05`, divided by the projection scale and the depth, clamped by `mToonMin/MaxZConstOutlineSize`, then multiplied by w. The result is a constant screen-space width.
  - **Colour:** a flat outline colour, lerped to the fog colour.
  - **Render state:** 0x100, probably inverted culling [INF].
- **`SceneToonOutline`** (effect 10) doesn't extrude; its role is open.

### Material census [LOCAL]

**Treehouse** (1,277 materials):

| Property | Count |
|---|---|
| Opaque | 791 |
| Alpha test | 466 |
| Blend | 20 |
| Lightmap | 186 materials in 35 files (UV set `TEXCOORD_1` on 423) |
| Emissive | 25 |
| Normal map | 2 |
| Environment map | 1 |
| Specular colour non-zero | 22 |
| Outline | 23, all with `_TOON_NORMAL`: creeper 0.4 black, Reuben pig 0.8 grey, obj_blockStone 0.8 grey |
| Toon shades | 0 |
| Vertex colour (`COLOR_0`) | 98 rig materials |
| Double-sided | 484 |

- Jesse, Axel and Olivia have **no** outline data.
- Every treehouse material has a white diffuse colour and a black ambient colour.

**Whole S1** (38,253 materials in 20,131 GLBs):

| Property | Count |
|---|---|
| Opaque | 34,297 |
| Alpha test | 2,526 |
| Blend | 1,375 |
| Add / alpha-add | 46 / 9 |
| Lightmap | 15,420 |
| Emissive | 1,758 |
| Normal map | 337 |
| Environment map | 1,030 |
| Detail | 22 |
| Glow > 0 | 87 |
| Specular colour | 881 |
| Outline | 334, all with toon normals |
| Toon shades | 3 materials (value 3) |

## Lighting

**Treehouse light agents: 40** [LOCAL, manifest].
- **Types:**

  | Type | Count |
  |---|---|
  | 0 directional | 6 |
  | 1 point | 19 |
  | 2 local ambient | 14 |
  | 3 shadow (`lightrig_light_char_shared_shadow`) | 1 |

  The type enum comes from exe strings: 0 Directional, 1 Point Light, 2 Local Ambient Light, 3 Directional shadows, then 4–10 for point shadows, gobo and others [EXE strings + INF ordering, consistent with the agent names].
- **Keys used:** `Light Color` × `Intensity` (0.15–1.95) × `Dimmer`; `Light Min/Max Distance`; `Light Wrap Around` (0–2); `Light Groups`.
- **Defaults, the same on all 40:** rim 0; toon opacity and priority 1; spot radii 0.2/0.9; static false; turned on.
- `Dynamic on LightMap` is set on the 5 `light_ENV_Torch*` lights.

**Light groups** decide which lights touch which object:
- Each mesh agent's `Render Lighting Groups` maps a **diffuse-texture name to a group symbol**, per material (158 agents).
- A light lights an object only if their groups intersect.
- There are about 20 groups. `4da51cb93be70ba1` = "default"; the others are unresolved hashes.

**Characters** (group `b75693`):
- **Lights:**
  - `light_char_skyfill` (directional 0.75, wrap 0.6);
  - `lightrig_light_char_shared_key` and `_fill`, far points at ±200 with min = max = 300, so effectively unattenuated;
  - 3 `light_CHAR_Torch`;
  - `light_CHAR_Window`.
- **SH:** `Render LightEnv Enable` (Jesse, Axel, Olivia, Reuben, 22 sheep), sampled at `Render LightEnv Node` = `head`.
- **Shadows:** `Cast Shadow`.
- **Light composer:** the key and fill lights hang off `lightrig_rig` (`camLightComposer_rig.prop`).
  - `LightComposerCamera.lua` rotates the rig about Y toward the active camera, with key/fill clamp angles and cut detection [LOCAL, Lua strings].
  - So character lighting is camera-relative and driven by script.

**Environment:**
- lightmaps, plus ambient-type lights per group;
- the `Dynamic on LightMap` torches, added per vertex;
- scene `Ambient Color` is black.

**Probes:** `adv_forestTreehouse.probe` (LightProbeData, 10.6 MB; RTTI `ProbeSH`, `Tetrahedra`). **Our MetaStream reader fails on it** ("10,574,624 trailing bytes").

## Scene look

**Treehouse scene agent [LOCAL]:**

| Setting | Value |
|---|---|
| Fog | enabled; near 50, far 290; colour (0.694, 0.608, 1.0, a = 1) |
| Fog overrides | the skydome and sun have `Fog Override settings`, `Fog Mesh Enabled` = false (unfogged) |
| LightEnv | enabled; intensity 0.3, saturation 4.0, tint white |
| HDR lightmaps | enabled, intensity 1 |
| Shadow Color, Ambient Color | black, black |
| Post | bloom intensity 0; tonemap off (type 1); RGB tonemap off; DOF off; brush outline off; AO off; levels on but identity; vignette tint off; FX colour off |
| Cameras (28) | every post key off; Exposure 0; FOV 60° on 25, 35° on 2, 49.13° on 1 |

**The post chain exists but is the identity here** [EXE]:
- `FX_CreateBufferRGBM` writes `sqrt(c)/4`, with M = ceil(max·255)/255.
- `FX_PostColor` decodes `(rgb·a·4)²`, then applies levels: `pow(sat(c·s+b), γ)`.

**Across S1's 200 scene records** [LOCAL, `scenecensus.py`]:

| Setting | Scene records |
|---|---|
| Fog on | 105 |
| LightEnv | 88 |
| Tonemap (filmic) | 43 |
| RGB tonemap | 35 |
| Vignette tint | 112 |
| FX colour | 29 |
| Levels | 8 |
| DOF | 3 (plus 10 cameras) |
| Ambient white | 45 |

Agent records: 4,300 have `Cast Shadow` and 2,420 have LightEnv. **So post and shadows matter beyond the treehouse.**

## flutter_scene capability table

| Telltale feature | flutter_scene native | Needs custom work | Evidence |
|---|---|---|---|
| Lightmap with Telltale decode `(rgb·a·s)²`, added vertex light, gamma-space multiply | A PBR lightmap exists, but it decodes linear or RGBM `a^2.2·34.49` and runs through PBR | `.fmat` (proven) | `shaders/lightmap.glsl:10-37`; `lib/src/material/physically_based_material.dart:355-410` |
| Unlit custom shading | `.fmat` with `shading_model: unlit`; Surface writes `base_color` | — | `lib/src/fmat/fmat_ast.dart:38-57`; `fmat_emitter.dart:407-417` |
| Raw (non-sRGB) texture reads, as in D3D9 | Textures are UNorm; the standard shader decodes sRGB itself | An `.fmat` `texture()` returns raw values | `shaders/flutter_scene_standard.frag:54-55` |
| Gamma-space output | The resolve pass does exposure, tonemap, then `LinearToSRGB`; `ToneMappingMode.linear` only clamps | Output `SRGBToLinear(display)` (proven) | `shaders/flutter_scene_resolve.frag:210-252`; `lib/src/tone_mapping.dart:7-27` |
| Linear fog on planar depth with max opacity | Scene `Fog` (linear, start/end, maxOpacity) uses **radial** distance and **isn't applied to unlit fmat** | Fog inside the `.fmat` (proven) | `lib/src/fog.dart:11-60`; `shaders/fog.glsl:49-68`; `fmat_emitter.dart:407-417` |
| Telltale lights: at most 4 per object, wrap, linear-squared falloff, groups | Up to 16 punctual lights per object; 8-bit channel masks; windowed inverse-power falloff; the lit-fmat `Light()` hook | Uniforms per material, filled on the CPU (proven) | `lib/src/render/punctual_lights.dart:24`; `lib/src/node.dart:155-165`; `shaders/material_lighting.glsl:43-113, 1013-1033` |
| SH probes per object | `EnvironmentMap` carries SH-9 (`.constantDiffuse`, `.fromGpuTextures`) | Better as 9 vec3 uniforms in the `.fmat`; needs a `.probe` decoder | `skills/flutter_scene-idioms/references/what-exists.md:351-360` |
| Receiving shadows | Directional cascades and a spot/point atlas; the `shadowCatcher` fmat model exposes `SampleShadow` while outputting `base_color` | A `shadowCatcher`-model `.fmat` that applies Telltale's `lerp(shadowColor, …)` | `fmat_ast.dart:47-52`; `assets/materials/shadow_catcher.fmat:83-97` |
| Inverted-hull outline | `culling: front`; the `vertex {}` hook can write `world_position`; custom `attributes` | The glTF importer **drops `_TOON_NORMAL`**: read the accessor and call `Geometry.setCustomAttribute`. World-space extrusion is an approximation; an exact clip-space offset needs a `ShaderMaterial` with its own vertex shader | `fmat_ast.dart:76, 207-224`; `shaders/material_vertex.glsl:16-40`; `lib/src/importer/src/gltf/primitive_packer.dart:155-187`; `lib/src/geometry/geometry.dart:448` |
| Alpha test 0.5 | `alpha_to_coverage: true` adds a depth surface that cuts at 0.5 (opaque only, not shadowCatcher) | `discard` in Surface (proven) | `fmat_emitter.dart:198-202, 490-495`; `fmat_parser.dart:652-668` |
| Blend / add / alpha-add / multiply | fmat `blending: alpha \| additive` | Multiply and alpha-subtract aren't there: use `ShaderMaterial`, or accept them | `fmat_ast.dart:61-74` |
| Emissive and glow | PBR emissive; bloom | An `.fmat` emissive term; bloom ≈ glow | `what-exists.md:399-410` |
| Post: Telltale tonemap, levels, vignette tint, colour, DOF | Colour grading, LUT (after the sRGB encode), vignette, bloom, DOF, FXAA/SMAA/TAA | A `PostEffect` (`beforeTonemap` = linear HDR; `afterTonemap` = display-referred) with `FX_PostColor`'s formulas | `lib/src/post_process/post_effect.dart:11-65`; `flutter_scene_resolve.frag:249-254` |
| Turning off the default IBL / studio look | `Scene.environment`, `EnvironmentMap.empty()`; unlit fmat ignores IBL | — | `what-exists.md:344-347` |
| Swapping materials at runtime | `MeshPrimitive.material` is settable | **Not picked up after mount**: `refreshMaterials()` is `@internal`, so swap before `scene.add` (proven) | `lib/src/mesh.dart:19-27`; `lib/src/components/mesh_component.dart:131-137` |
| Compiling `.fmat` | Build hook (`dart run flutter_scene:init`, then `buildMaterials`) | Runtime compilation is tooling-only (it spawns impellerc) | `lib/src/fmat/runtime_compile.dart:1-6`; `lib/src/fmat/init_command.dart:10-28` |

## Options and recommendation

**(A) Built-in PBR with mapped lights.**
- **What:** re-encode the lightmaps offline to linear RGBM and use the PBR lightmap slot, with metallic 0 and roughness 1. Map Telltale lights to punctual lights (at most 8 groups, through channels). Use the engine's linear fog.
- **Cost:** low.
- **Fidelity:** low to medium. Problems:
  - linear vs gamma space;
  - Lambert/π with no wrap;
  - the wrong falloff;
  - radial fog;
  - IBL specular;
  - no outlines;
  - more groups than the 8 channels.
- **Verdict:** a stopgap only.

**(B, recommended) A Telltale effect model in `.fmat`.** This mirrors the original's design, where per-object buffers are computed on the CPU from props and lights.
- **Materials:** one `.fmat` per effect/feature family:
  - Mesh-LM: lightmap, vertex lights, emissive, fog;
  - Mesh-Lit: 4 lights, SH, specular, vertex colour, fog;
  - shadowCatcher-model variants for receivers;
  - Outline: front culling plus extrusion;
  - Glow.
- **Runtime (Dart):**
  - light-group resolution and light selection per object;
  - the light composer rig;
  - SH sampling from decoded probes;
  - fog per agent, including overrides;
  - gamma-space output.
- **Post:** `FX_PostColor` as a `PostEffect`.
- **Cost:** medium.
- **Fidelity:** high. Every formula traces to a program/shader index.
- **Proven so far:** Mesh-LM, and a simplified Mesh-Lit.

**(C) Raw `ShaderMaterial` with our own vertex shaders,** for exact per-vertex lighting and clip-space outline offsets.
- **Fidelity:** the highest.
- **Cost:** hand-packed std140, our own vertex layouts and skinning variants, more maintenance.
- **Verdict:** start with B, and use C only for the outline pass if world-space extrusion visibly differs.

**Proof run.** The throwaway app swaps in 202 lightmapped and 3,359 vertex-lit primitives, keeps 20 blend/additive ones on PBR, and uses 40 lights.
- **Result:** a warm interior lightmap with sun patches, lavender fog, the unfogged skydome lit by its own group, and characters lit by the char group.
- **Simplifications:**
  - characters have no SH (the probes aren't decoded);
  - the light rig orientation is static;
  - lights are picked by a heuristic: the top 4 by colour × attenuation at the object centre;
  - vertex-lit terms are evaluated per pixel;
  - no shadows, outlines, specular or post;
  - exposure (`c26.z`) is assumed to be 1.

## Open questions

1. **Gamma vs linear:** did S1 set D3D9 `SRGBTEXTURE`/`SRGBWRITEENABLE`? The evidence above favours gamma space. Confirm with a reference frame from the original game, or by tracing the `SetSamplerState`/`SetRenderState` calls.
2. **Constants that are still inferred:**
   - the final multiplier `c26.z` (2^Exposure?);
   - `c30` = HDR scale × `HDR lightmaps Intensity`;
   - the alpha reference `c34.w`;
   - the fog constants `c14` and `c12.w` (fog colour alpha);
   - the wrap and falloff mappings;
   - how directional lights are packed into the structure-of-arrays.
3. **Light selection:** the rule for picking 4 lights per object (priority, key light, distance), the roles of `Light Toon Priority/Opacity`, and how type-3 shadow lights work.
4. **The `.probe` LightProbeData format** (SH, tetrahedra), and how LightEnv intensity, saturation and tint apply.
5. **Shadows:** details of the DirectionalLightShadow/apply pipeline, and the meaning of receive intensity (`mReceiveShadowIntensity` = −1 everywhere).
6. **Outlines:** the role of SceneToonOutline (effect 10), and what feeds `COLOR1.x` (outline width) on meshes without vertex colour.
7. **The light composer's behaviour** (Lua), needed for any character shot.
8. **Group names:** the unresolved group symbols, and the default group for agents without `Render Lighting Groups`.
9. **Episode packs (105–108)** add DETAIL_TEXTURE variants; check the detail formula when those episodes come up.

## Files saved

**Repo** (source only), in `research/2026-10-10/sp3/look/`:

| File | Purpose |
|---|---|
| `fxpack.py` | t3fxpack parser |
| `d3d9dis.py` | D3D9 SM3 disassembler with CTAB naming |
| `fxdump.py` | Dumps the VS/PS for an effect and feature set |
| `fxfeat_slots.py`, `fxeffects.py` | Recover the feature and effect enums |
| `fxreg.py`, `fxtables.py` | Locate the registration code |
| `matcensus.py`, `s1matcensus.py` | Material censuses (slice, whole S1) |
| `scenecensus.py` | Scene look-key census |
| `propkeys.py` | Dumps prop keys |
| `proof/` | `telltale_lightmap.fmat`, `telltale_unlit_ambient.fmat`, `look.dart`, `main.dart`, `hook/build.dart`, `load.dart.diff`, `pubspec.yaml.diff` |

**Drive** (game-derived), in `/Volumes/external/mcsm-data/research/2026-10-10/sp3/look/`:
- `fx/`: the packs, the inflated `main.stream`, the parsed `*.json` and the disassembly dumps (`mesh_lm_fog.txt`, `mesh_lm_fog_diff.txt`, `mesh_char.txt`, `mesh_dyn_full.txt`, `mesh_vc.txt`, `outline1.txt`, `outline2.txt`);
- `exe-strings.txt`, `exe-upper.txt`, `fxeff.asm`;
- `matcensus-treehouse.json`;
- `lua/` (the light composer bytecode);
- `tex/` (lightmap headers), `scenes/` (200 scene JSON), `adv_forestTreehouse.probe`.

**Builds** (APFS image):
- the app: `/Volumes/mcsm-toolchain/research-sp3/look/`, a copy of render_proof with a `--telltale` flag (it needs the env var `LOOK_KEEPENV=1`);
- the TTL reference checkout: `/Volumes/mcsm-toolchain/research-sp3/refs/ttl`.

## Renders

In `/Volumes/external/mcsm-data/research/2026-10-10/sp3/look/renders/`, all 1280×720:
- `interior-pbr.png` and `interior-telltale.png` (camera `cam_nav_treeHouse`);
- `exterior-pbr.png` and `exterior-telltale.png` (camera `cam_cutsceneChore`).
