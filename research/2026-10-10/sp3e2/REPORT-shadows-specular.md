# SP3e2: shadows, specular, glow, outlines and texture fields (S1 GameApp.exe)

S1 `GameApp.exe` (build "101 2015-RC 2016.05.17"), pack `MCSM_pc_Shaders_mem.t3fxpack`, treehouse slice `adv_forestTreehouse` (the post-SP2h re-slice).

Saved verbatim from the RE agent's report; subagents can't write report files.

**Tags:** PROVEN means read from machine code, bytecode or game data at the cited address, program or file. INFERRED means a reasoned conclusion that wasn't read directly.

All addresses are GameApp.exe virtual addresses. Game-derived outputs are on the drive in `/Volumes/external/mcsm-data/research/2026-10-10/sp3e2/`, listed at the end.

## Summary

1. **Shadows are drawn per caster, with one shadow map for each caster.**
   - A type-3 "Directional shadows" light gets one 1024² depth map per Cast-Shadow agent. Each map uses an orthographic projection fitted to that caster's animated bounding box, snapped to texels, with a 1-texel gutter. PROVEN.
   - One deferred pass per caster writes a screen-space occlusion value. The passes are drawn only where the stencil marks receivers, and they combine by MAX in alpha. PROVEN.
   - Receivers then apply `lerp(ShadowColor, col, 1 − occ·ShadowIntensity)`.
   - Light keys "Light Shadow Max Distance", "Light Shadow Cascades" and "Light Shadow Distance Falloff" belong to type 9 "Directional scene shadows". Type 3 never reads them.
2. **The PC runs "DirectionalLightShadow_High" (effect 48).** PROVEN. Its bytecode is identical to effect 47.
   - `project_settings.prop` sets "Render Quality" = 7, which selects internal quality level 0.
   - That level enables the "shadowshq" feature, so effect 48 is chosen, and a 1024 map size.
3. **Specular is a banded fit of Phong.**
   - It computes `sat(R·L̂·A + B)²·att`, where A and B are fitted on the CPU (minimax) to `x^(mSpecularPower/4)`.
   - The colour term is `sat(SpecColor·0.765625 − 0.015625)`. The intensity is `mfReflectivity × "Render Specular Intensity"`.
   - The result is added after the albedo multiply.
   - Any VAR_SPECULAR_LIGHT variant evaluates all lighting per pixel, even on non-skinned meshes. PROVEN.
4. **Treehouse materials (current slice):**
   - 22 materials have specular: the 2 water materials and 20 in-world UI prompt materials.
   - 1 material has glow: `obj_sunForestStage` (0.25).
   - The only outlines are on `skM0_creeper` (agents Creeper01..03), using effect 11. Effect 10 is never selected.
   - 2 materials are normal-mapped (the water). None are env-mapped.
5. **Texture fields:**
   - The emissive "+0xb8" is **not** a T3Texture field. It is the per-agent texture-instance key **"Light Intensity Emissive"** (default 1), so sMaterialEmissiveIntensity = 2.0. T3Texture +0xb8 is `mSpecularGlossExponent`.
   - `sLightmapMatrix = (lm.mUVOffset, lm.mUVScale × D3DMesh.mLightMapScale)`. Every treehouse value is identity.

## 1. Shadows

### 1.0 Light dispatch (0x682e90) — PROVEN

The function walks the scene light list (`scene+0xe8`, next `+0x10`) and takes only lights that are on (`+0xa0`). It dispatches by light type through the jump table at 0x68308c:

| Type | Name | Handler |
|---|---|---|
| 3 | Directional shadows | 0x681a00 |
| 4 | Point shadows | 0x681d40 |
| 5 | Gobo Shadows | 0x682100 |
| 6 | Gobo Color | 0x682760 |
| 9 | Directional scene shadows | 0x6819a0 → 0x681250 (cascaded; reads `+0xf0` Max Distance, `+0xf8` Cascades) |

**Light type enum (PROVEN, 0x5b67b4–0x5b68e0):**

| Value | Name | Value | Name |
|---|---|---|---|
| 0 | Directional | 6 | Gobo Color |
| 1 | Point Light | 7 | Point Light Simple |
| 2 | Local Ambient Light | 8 | Local Ambient Falloff |
| 3 | Directional shadows | 9 | Directional scene shadows |
| 4 | Point shadows | 10 | Lightmap Specular |
| 5 | Gobo Shadows | | |

**Light shadow key offsets (setters 0x6bc560..0x6bc640):**

| Offset | Key |
|---|---|
| `+0xf0` | Light Shadow Max Distance |
| `+0xf4` | Light Shadow Distance Falloff |
| `+0xf8` | Light Shadow Cascades (clamped to 1..10) |
| `+0xfc` | Light Shadow Bias |

`IsShadowLight` (0x6bc5e0) returns true for types 3, 4, 5, 6 and 9.

**Where shadows are gated** (scene render 0x482ba0):
- Shadows need the render feature "shadows" and caps bit 5.
- Caps bit 5 means "(hardware shadow maps OR a readable depth format) AND ps_3_0". It is set by the D3D9 caps probe at 0x47e3c4.

### 1a. Per-caster setup and the BufferShadow fill

**Casters for light L (0x680450) — PROVEN.**
- The candidates are objects in the frame's render list with "Cast Shadow" (render object `+0x40a`) and the visible flag (`+0x3c & 0x10000`).
- They must also pass the cast-group test (0x6a7100):
  - If "Render Shadow Cast Group" (`+0x3d8`) is set, L must be in the scene light set of that Symbol (resolved into `+0x2e4` at 0x6a5115).
  - Otherwise, L must be in any of the agent's lighting-group light sets (0x69f3c0).
- If there are no casters, the light gets no shadow pass.

**Receiver bounds (0x680890) — PROVEN.**
- Objects with "Receive Shadows" (`+0x40b`), visible, that pass the receive-group test (0x6a7150, the same rule with `+0x3e0`/`+0x2e8`), are accumulated into a screen-tile "shadow grid" (0x989dc0/0x989bc0).
- The grid only culls which screen tiles the apply pass covers (0x6804e0 emits tile quads). It does not change the math.

**For each caster (loop 0x681b06):**

1. **Bounds** (0x6a8910). The caster's animated local AABB (`+0x31c..+0x330`, refreshed from the skinned bounds each frame) is scaled and transformed into 8 world corners and a centre C. PROVEN.
2. **Light camera** (0x680910). PROVEN.
   - `dir = lightWorldRot·(0,0,1)` (0x6bc750, vector 0xd893a4).
   - `eye = C − dir·0.7·|corner0 − corner7|`; it is a look-at to C (0x5f5460).
   - **`dir` is the direction the light travels.** The treehouse light gives dir = (−0.541, −0.256, 0.801): it points down and the camera sits on the light's side.
3. **Fit** (0x680910 → 0x987f80). PROVEN. Transform the 8 corners into light view space and take the min and max. Then, with N = size − 2·gutter = 1024 − 2 = **1022**:
   - per axis (x, y, z): `pad = (max−min)/(2N)`; `min −= pad`, `max += pad`;
   - `texel = (max−min)/N`;
   - `min = floor(min/texel)·texel`; `max = floor(max/texel)·texel` (texel snapping).
4. **Projection.** Orthographic (0x5f3600; camera `+0x17c` = 1), with left/right/bottom/top = min.x/max.x/min.y/max.y.
   - `near = −max.z`, `far = −min.z`. The light view looks down −Z.
   - Only if caps bit 0 (hardware shadow maps) is **clear**, the depth range is forced to ≥ 5 (0x680b3f, constant 0xda615c = 5.0). On PC D3D9 the bit is set, so there is no minimum. PROVEN.
5. **Shadow matrix** (0x680250). PROVEN, row-vector convention.
   - `M = V_l · P_l · A · B`, where:
     - `A = Scale(0.5, −0.5, 1) · Translate(0.5, 0.5, −bias')`;
     - `B = Scale(s, s, 1)` with **s = 1022/1024** and no offset;
     - `bias' = max(LightShadowBias / (far − near), 0)`. The clamp global 0xe069e0 is bss and never written, so it is 0.
   - Because the depth is normalised by (far − near), the bias is exactly **"Light Shadow Bias" world units** along the light: **0.15** for the treehouse light.
   - With the zero offset in B, the map must be rendered into texels [0, 1022)². INFERRED.
6. **Shadow map render target** (0x680e10). PROVEN.
   - Size = 1024 if internal quality == 0, else 512 (0x681a96: `neg/sbb/and 0xfffffe00/add 0x400`).
   - Usage = [0xda6108] = 15 = `eRenderTargetUsage_ShadowMap24` (enum table at 0x6690cc). It is named "ShadowMap %s" with the light name.
   - ShadowMap24 maps to D3DFMT_D24X8 (0x4d, stored at [0xdd3b7c] by the caps probe 0x47e148 when D16 and D24X8 depth textures are both supported); ShadowMap16 maps to D16. INFERRED from the naming.

**BufferShadow fill** (0x6834e0 builds a 0xd8-byte CPU struct; 0x662e90 allocates slot 9; GPU layout fill at 0x9808c0). PROVEN.

| Member (float offset) | Value |
|---|---|
| sShadowDirection (0..2) | `−(dir · V_main3x3)`: the unit vector **toward the light** in main-camera view space |
| sShadowLightIntensity (3) | light `+0x38` **"Light Intensity"** (0.6). It is ×0.5 only when internal quality ≠ 0 (0x6839fb). Dimmer and colour are not used. |
| sShadowLightColor (4..7) | light `+0xcc,+0xd0,+0xd4` and `+0x68`. Not read by effect 48. |
| sShadowGutterColor (8..11) | shadow struct `+0xac`×3, `+0xb0`. Not read by effect 48. |
| sShadowMatrixRow0..3 (12..27) | `inverse(V_main) · M`, mapping **view-space** positions to shadow UV and depth (0x6729a0 inverse, then 0x673650) |
| sShadowPCFKernel (28..43) | Built at 0x980b83 with angle a = i·π/2 and r = 0.375·(i+1). Per tap i: `kᵢ = (−sin a·r, cos a·r)/1024` (sinf 0xb50782, cosf 0xb5062b, same 64-entry table offset by π/2; constants 0xc62a28 = −1/1024 and 0xc52254 = 1/1024). Giving **k0 = (0, 0.375)/1024, k1 = (−0.75, 0)/1024, k2 = (0, −1.125)/1024, k3 = (1.5, 0)/1024**. Registers: [0] = (k0, k1), [1] = (k2, k3), [2] = [3] = 0. The /1024 is a constant: it does not follow the map size. |
| sShadowTextureMatrix0/1 (44..49) | Gobo matrix (types 5 and 6 only); 0 otherwise |
| sShadowMapOffset/Size (50..53) | shadow struct `+0x1c..+0x28` (the RT rect). Not read by effect 48. |

### 1b. Shadow map pass (effect 8 SceneShadowMap) — PROVEN

**Shaders.**
- VS 3953: `pos·World·ViewProj` of the light camera.
- PS 3923: writes 0; only depth matters.
- The alpha-test variant (PS 3925) discards when `diffuse.a ≤ sAlphaRef`. There is no vertex colour or vertex alpha in this test.

**Render state.** Program rs 0x1f with mask 0x20003f, decoded through the field table at 0xc38900 and the apply function 0x987400–0x987f72:

| Field | Value |
|---|---|
| 0 | D3DRS_SLOPESCALEDEPTHBIAS = **1.0** |
| 1 | ZENABLE |
| 2 | ZWRITE |
| 3 | ZFUNC = LESSEQUAL (table 0xc62f98: value + 1) |
| 9 | blend off |
| DEPTHBIAS | 0 |

- **Cull mode is not forced by the effect.** It comes from each batch's own material state. INFERRED: the same as the main pass, so double-sided materials are drawn with cull none.
- **Which objects go into each map: not fully traced.** The draw list is built by 0x660ba0 from the caster view. At minimum the map holds that caster. INFERRED: other casters inside its box are probably drawn too.

**Render-state field → D3DRS map (PROVEN, 0x987400–0x987f72; useful for every effect):**

| Field | D3DRS | Field | D3DRS |
|---|---|---|---|
| 0 | SLOPESCALEDEPTHBIAS (1.0 when set) | 13 | COLORWRITEENABLE |
| 1 | ZENABLE | 14 | SEPARATEALPHABLENDENABLE |
| 2 | ZWRITEENABLE | 15 | BLENDOPALPHA |
| 3 | ZFUNC (v + 1) | 16 / 17 | SRC / DESTBLENDALPHA |
| 4 (+5 invert) | CULLMODE (table 0xc62ff8: 0 NONE, 1 CW, 2 CCW) | 18..25 | STENCILENABLE, FAIL, ZFAIL, PASS, FUNC (v + 1), REF, MASK, WRITEMASK |
| 6 / 7 / 8 | ALPHATESTENABLE / ALPHAFUNC / ALPHAREF | 26 | FILLMODE (non-zero also sets DEPTHBIAS −0.001) |
| 9 / 10 | ALPHABLENDENABLE / BLENDOP (0xc62fb8: ADD, SUB, REVSUB, MIN, MAX) | 27 | NVDB depth bounds |
| 11 / 12 | SRCBLEND / DESTBLEND (0xc62fcc: ZERO, ONE, SRCCOLOR, INVSRCCOLOR, SRCALPHA, INVSRCALPHA, DESTALPHA, INVDESTALPHA, DESTCOLOR, INVDESTCOLOR, BLENDFACTOR) | 28 | DEPTHBIAS −5e−7 |

### 1c. Frame order, G-buffer, linear depth and sRandomLookup

**Pass creation order in the scene render 0x482ba0** (pass names at 0xc34c18..0xc34ca8). PROVEN creation order; execution follows the render-graph dependencies (INFERRED).

1. **Shadow setup** (0x682e90).
2. **"GBuffer"** (0x4822e0). It writes RT0 = **sGBuffer0Map**, plus RT1 = **sLinearDepthMap** when the "lineardepth" feature is off. When it is on (caps bit 2 = INTZ), linear depth comes from post pass type 0x14.
3. **"Glow"** (0x4824b0).
4. **0x680fa0(…, 0, …):** "Clear occlusion", then one **"Apply Deferred Light %s"** pass per caster, then post pass type 0x16.
5. "Velocity" (only with motion blur), "SSS", **"Main_Shadows"**, "Main_PostShadows", "Main_Alpha", then 0x680fa0(…, 1, …) for the alpha set.
6. Glow and post chain.
7. 0x6834e0 runs at the end: it fills BufferShadow, records the shadow-map caster draws, and marks receivers in the stencil (0x6830b0).

**SceneGBuffer** (effect 9, program 24344, VS 3959 / PS 3960; depth variant 24352, VS 3967 / PS 3968). PROVEN.
- `oC0.xy = n.xy / sqrt(8·n.z + 8) + 0.5`. This is the spheremap encode of the **view-space vertex normal**; it is not normal-mapped.
- `oC0.z = sRecieveShadowsDoublesided` (Object buffer float 28), `oC0.w = 0`.
- `oC1 = −viewZ / CameraParams.w` (far). So sLinearDepthMap = view depth / far.
- The MESH_GBUFFER_GLOW variant compiles identically: alpha is still 0.

**Meaning of g.z.**
- g.z is the receiver's "Receive Shadows Doublesided" flag. Render object `+0x40d` (setter 0x69b840) feeds sRecieveShadowsDoublesided. INFERRED; the Object-buffer fill was not traced.
- With g.z = 1, the N·L factor becomes `sat(N·L + 1)`, so back faces also darken.
- The treehouse value is false on every agent, so g.z = 0.

**Occlusion pass** (effect 48, program 41425 = VAR_PCF_SAMPLE, VS 5608 / PS 5610; non-PCF PS 5609). PROVEN. For each pixel:

```
pV     = view position reconstructed from linearDepth·farRay   (VS o1 = farRay·Rows0..2, PS adds Row3)
s      = pV · sShadowMatrix                    (xy = map UV, z = light depth − bias')
rnd    = tex2D(sRandomLookup, screenUV·20)·2 − 1
tap_i  = s.xy + k_i.x·rnd.xy + k_i.y·rnd.zw     (4 taps, kernel above)
lit_i  = PCF variant: texldl hardware compare of (tap_i, s.z); non-PCF: mapDepth ≥ sat(s.z) (coordinates saturated)
N      = spheremap decode of sGBuffer0Map.xy·4 − 2
occ    = 0.25 · Σ(1 − lit_i) · sat(dot(N, sShadowDirection) + g.z) · sShadowLightIntensity
```

**Blend into the occlusion target** (program rs 0x2200000 / 0x119f0). PROVEN.
- RGB is written with ONE/ZERO. It holds the packed depth and normal.x; receivers don't read it.
- **Alpha uses separate blend with BLENDOPALPHA = MAX**, ONE/ONE. So multiple casters combine as **max**.

**Apply pass state** (0x681c59..0x681cbf, decoded with the tables above).
- Stencil test NOTEQUAL against ref 0 with read mask 0x80: only pixels whose "this light receives" bit was set.
- ZENABLE on, ZFUNC LESSEQUAL. Cull none.

**Stencil marking** (0x6830b0 and material build 0x6a2151–0x6a2184, 0x6a3c33).
- Each opaque receiver writes a light-set index into stencil bits 0..5 (write mask 0x3f).
- For each light, the pixels whose index belongs to a set containing that light get bit 0x80.

**Out-of-map behaviour.** The PS 5609 saturates the coordinates, and the 1-texel gutter is left at the clear depth. Together these make lookups beyond the box or outside the map read as lit, while shadows extend without limit behind the caster along `dir`. INFERRED. On D24X8 hardware PCF the reference depth is clamped to [0,1] the same way. INFERRED, standard hardware behaviour.

**sRandomLookup = game data `random_lookup.d3dtx`** (Project archive; already converted to `converted/s1/textures/random_lookup.png`). PROVEN.
- 64×64 RGBA8, linear colour space, nearest filtering, repeat, 1 mip.
- It holds random noise in all 4 channels. It is not a pure rotation (mean |dot| = 0.26).
- It is sampled raw (Gamma Correct is off). At 1280 px wide, 20 repeats across the screen give 1 texel per pixel.

### 1d. Receivers

**Rule.** Receive Shadows (`+0x40b`) or Receive Shadows Decal (`+0x40c`), together with a light-set index > 0 (0x6a2151).
- The index comes from the material's lighting-group light set (group state `+0x8c` → `+0x80`), or from an explicit receive-group set. PROVEN.
- The material's pass flag `0x20` ("receives") additionally requires that the material draws in the opaque pre-pass, or is decal. INFERRED that this flag selects the VAR_SHADOW program.

**Lightmapped meshes.** Lightmapped meshes receive too. INFERRED: the receive path has no lightmap check, and LGT_TEXTURE + VAR_SHADOW programs exist (program 22 family, `mesh_LGT_TEXTURE_VAR_SHADOW_VAR_FOG`).

**Receiver formula (from SP3e).** `col = lerp(sShadowColor, col, 1 − occ·sMaterialShadowIntensity)`, applied before fog.
- **sShadowColor is used raw.** The only linearisation path is 0x63b830, which is active only when Gamma Correct is on. PROVEN.
- The treehouse value is black, so shadowed pixels are multiplied by `(1 − occ)`, with occ ≤ 0.6.

**Treehouse receivers.** The shadow light's groups are char_shared, default, env_montage, obj_chesta, obj_treehouse, torch_AF, torch_D and d0a74f… (the shadow-only group). Applying the group rule (INFERRED application):

| Receives | Agents |
|---|---|
| Yes | all char_shared agents (48: characters, dragon); all "default" environment (50, incl. meshesA–D); obj_chest*, pumpkin, standArmor, treehouse A/D/F |
| Partly | obj_cloudsForestStage, obj_treehouseForestStage_foliageA (default materials only) |
| **No** | banners (15), grass and grass-shadows (18), the tree and tree-flat foliage, skydome, chairs and treehouse interior (6), lampRedstone, trapdoor, sugarCane, montageStone and two montageMine meshes |

**Treehouse casters (9).** obj_headDragon, obj_wingsDragon, Axel, Jesse, Olivia, Reuben, obj_montageSandABlocks, obj_shears, obj_flintSteel.

### 1e. Keys and values

**Module defaults:**
- `module_light.prop`: Bias 0.2, Distance Falloff 0.05, Max Distance 100, Cascades 1.
- `module_renderable.prop`:
  - Cast Shadow false; Receive Shadows true; Decal false; Doublesided false.
  - Receive Shadow Intensity 1.
  - Cast and Receive Group empty; High Quality Shadow false.
- `module_scene.prop`: Shadow Color black; FX Sharp Shadows Enabled false.

**Treehouse values:**
- `lightrig_light_char_shared_shadow`: **Bias 0.15**; the other keys are the module defaults.
- Every render agent uses the defaults except the 9 casters, which have Cast Shadow = true.
- Scene: Shadow Color (0,0,0); FX Sharp Shadows false.

**Which keys are actually read:**
- **Used by type 3:** Bias (`+0xfc`, read at 0x6802bc) and the cast and receive groups. PROVEN.
- **Max Distance and Cascades:** read only on the type-9 path (0x6819bf). PROVEN.
- **Distance Falloff:** no reader in the shadow code (0x67f000–0x686000).
- **"High Quality Shadow":** registered with no callback (0x6b81f7). Both INFERRED unused.
- **"FX Sharp Shadows Enabled":** presumably selects VAR_SHARP_SHADOWS. INFERRED. Program 41426's visible part matches the non-PCF path; its tail was not read.
- **Quality chain.** PROVEN: 0x72d080, 0x72cf90, 0x46d220, `Project.lua` and `project_settings.prop`.
  - The quality-level count (RenderGetQualityLevels) is 6 + 3·caps bit 6 (bit 6 = vs/ps 3.0 and 4 MRTs).
  - `RenderSetCurQualityLevel(q)` sets internal level = (q < 7) ? 1 : 0.
  - `RenderSetFXShadowsRenderingQuality` is a no-op.
  - `_system.lua` disables "shadows" only on old iOS devices.

## 2. Specular (VAR_SPECULAR_LIGHT)

**Shader.** Skinned PS 18 and non-skinned program 14 (VS 14 / PS 15). PROVEN.

```
V   = normalize(camPos − worldPos)            (VS, interpolated, not renormalised)
R   = 2(N·V)N − V
for each of the 4 SoA slot lights i:
  s_i = sat( sat(dot(toL_i, R)/|toL_i|) · FactorA + FactorB )² · att_i      (att_i = the diffuse falloff)
spec = Σ s_i · sLightSpecularColor_i.rgb
spec *= sat(sMaterialSpecularColor.rgb·0.765625 − 0.015625) · sMaterialSpecularIntensity
col  = (lit)·(diffuseTex·DiffuseColor) + spec   → fog → ×exposure
```

- Wrap is not applied to specular.
- In the VAR_SPECULAR variants, **diffuse lights are evaluated per pixel too**, even on non-skinned meshes.

**CPU fill.** Material GPU layout 0x668a20 (PROVEN); triangle-set member offsets from the metaclass at 0x4cb000–0x4cbc00.

| GPU member | Value |
|---|---|
| sMaterialSpecularColor.rgb | `instance(+0xd8) × agent "Render Specular Color"(+0x39c) × [no specular map: TriangleSet.mSpecularColor(+0x11c)]` (0x6a2588, 0x6a2694) |
| sMaterialSpecularIntensity | `instance(+0xbc) × agent "Render Specular Intensity"(+0x3ac) × instance(+0xb4) × **TriangleSet.mfReflectivity(+0x140)**` (0x6a2375–0x6a2392) |
| FactorA / FactorB / ToonThreshold | Per-triangle-set record built at 0x69eb97 → 0x668ce0 from **mSpecularPower (+0x100)**. With p = P/4: (A, B) = 0x668ba0, a bisection that makes `sat(A·x + B)²` the minimax fit of `x^p` on [0,1] (the line passes through (1,1), B = 1 − A, and touches the curve at the bisected point; the error search is 0x668760; tolerance 1e‑4, 100 iterations). If 2 > p, then A = 1, B = 0. ToonThreshold = 0.5^(1/p). Zeroed if triangle-set flag bit 13 is set. |
| sMaterialSpecularOnAlpha | `mSpecularOnAlpha(+0x144) × 0.33` |
| sMaterialGloss / GlossExponent | CPU `+0x3c` / `+0x88`. Not used by these programs. |
| Per-light specular colour | `final × fade × "Light Intensity Specular"` (0x9812c2, from SP3e) |

- The port is `research/2026-10-10/sp3e2/specfit.py`.
- P = 20 gives **A = 1.136544, B = −0.136544, T = 0.870551**. P = 8 gives (1, 0).

**When the variant is selected** (two conditions):
1. Any of the object's 4 slot lights has Light Intensity Specular > 1e‑6 (0x9812c2, sets return bit 2). PROVEN.
2. The material is not masked. Material build 0x6a2882–0x6a28d0 ORs 0x50000 into a "disable" mask, which removes SPEC (feature 48) and RIM (feature 50), when the specular intensity ≤ 1e‑6 or the specular colour is black.
   - A black diffuse colour masks DIFF and SH (0x28000).
   - The mask semantics are INFERRED from the bit positions.

All treehouse lights have Specular Intensity 1. "Extended Specular" (false) is stored at 0xd8958f (setter 0x4895d0) and copied into the draw context at 0x6abe0f. Its consumer was not traced.

**Treehouse specular materials (22):**

| Materials | Specular colour | P | Notes |
|---|---|---|---|
| `fx_water_forestTreehouse` m0, `obj_sugarCaneWaterA` m0 | 0.5 | 20 | normal map, mfBumpHeight 0.6, mfReflectivity 0.5 → intensity 0.5 |
| `ui_action_promptFacebutton{Down,Right,Left,Up}` (16 materials, agents `ui_actionInWorld_{a,b,x,y}_icon`) | 0.5 | 20 | |
| `ui_action_arrowCurved` (4 materials) | 0.5 | 20 | |

They get specular only if their group has point lights in slots.

## 3. Glow and bloom

**Treehouse.**
- One glow material: `obj_sunForestStage` m0, mGlowIntensity 0.25.
- Scene FX Bloom Intensity = 0 (`+0x280`, setter 0x493f80), Threshold 1.

**What runs.** The glow chain runs whenever the "glow" render feature is on, which it is on PC HQ:
- the "Glow" pass is built at 0x485737 in the HQ path;
- 0x66dfc0 adds post pass types 6 and 1.
- The flag `bloom > 0` ([ebp−0x284], 0x485649) is passed to 0x66dfc0, but 0x66dfc0 never reads it. PROVEN.

**Shaders.**
- SceneGlow PS 3940: `out = sGlowIntensity × v0.x`.
- Glow-prepare PS 4054: decodes the RGBM scene, computes `mask = sat(avgLum − Post[38])·Post[39]`, takes `max(mask, s0.w)`, and writes `c·mask·0.5` as RGBM.
- PS 4056 sums 5 blur levels.

**Whether the sun's 0.25 glow is visible with bloom 0 is undecided.** The final composite and the BufferPost[38/39] sources were not traced. Recommendation: check with the oracle; if unsure, ship without glow.

## 4. Outlines

**Effect selection** (0x6972b0). PROVEN.
- If bit 20 (0x100000) is set, effect 11 (+ effect 12 for the G-buffer). Otherwise, if bit 21 (0x200000), effect 10.
- So a material with both bits uses effect 11. **No treehouse material has bit 21 without bit 20, so effect 10 is never selected.**

**Treehouse outline materials (current slice).** Only `rigs/skM0_creeper.glb`, agents Creeper01/02/03:

| Mesh | Flags |
|---|---|
| torso | 0x3001c0 |
| mouthDefault, mouthClosed, legs, head | 0x13001c0 |

- All have size 0.4, black, MinZ 2, MaxZ 5, `_TOON_NORMAL`, no COLOR_1.
- "Render Toon Outline" keeps its default (true).
- The older SP3 census listed Reuben and obj_blockStone outlines and an Axel env-map material. The post-2h slice (Ep101 resource order) no longer has them.

**Vertex declaration** (0x985f82–0x9861f5). PROVEN.
- For each attribute bit the shader needs, the builder skips the element when the mesh has no buffer for it (0x98600b / 0x986032 → 0x9861f5).
- It binds no default or dummy stream.

**COLOR1.x on meshes without vertex slot 6 is not settled. Treat it as 0 (no visible outline) until the oracle confirms.**
- **D3D9 behaviour (INFERRED).** For a VS input with no declaration element, retail D3D9 doesn't define the value; the debug runtime reports a mismatch.
- **Driver and Wine evidence.** Drivers and Wine read 0 for missing components with w = 1, except COLOR0. Wine has a dedicated test for the default vertex-shader *diffuse* colour (wine-cvs, June 2015), which fits the COLOR0 alpha-test meshes rendering.
- **Consequence.** COLOR1 (specular) most likely reads 0, so `size·COLOR1.x·0.05 = 0`: the creeper outline is zero-width.

## 5. Normal, environment and detail maps

| Kind | Treehouse materials | Shader math |
|---|---|---|
| Normal | 2: the water materials in §2 (bump 0.6; also specular) | Not traced. sMaterialBumpDepth = mfBumpHeight(+0xf8) × instance(+0xac) × 2.6. |
| Environment | none in the current slice | — |
| Detail | none | — |

## Texture fields

**6. Emissive intensity source. PROVEN.**
- T3Texture member offsets, from the metaclass registration at 0x47b5c2–0x47b96d:

  | Offset | Member |
  |---|---|
  | `+0xb4` | mNormalMapFormat |
  | **`+0xb8`** | **mSpecularGlossExponent** |
  | `+0xbc` | mAlphaMode |
  | `+0xc0` | mColorMode |
  | `+0xc4` | mHDRLightmapScale |
  | `+0xc8` | mToonGradientCutoff |
  | `+0xcc` | mUVOffset |
  | `+0xd4` | mUVScale |

- **The emissive value does not come from the T3Texture.**
  - The material build reads `[record + 0xb8]` directly (0x6a27d2), where the record is the agent's 0x100-byte **texture-instance record** for the emissive slot (array at render object `+0x2ac`).
  - The record's T3Texture is reached through the handle at `+0xf4`/`+0xf8` (0x6a07c0).
  - Record `+0xb8` is set by the texture-instance key **"Light Intensity Emissive"** (setter 0x69e1e0, registered at 0x6a6167/0x6a61cb) and defaults to 1.0 (record constructor 0x69de70).
  - No S1 prop sets that key (all 6,334 props scanned by symbol hash).
- So **sMaterialEmissiveIntensity = 2.0** everywhere (0x668b35: ×2), unless a chore animates it (chores were not checked).

**7. UV transforms. PROVEN** (material build 0x6a2d8c–0x6a30a2; D3DMesh offsets from 0x4e913f–0x4e9201: `+0x1fc` mDiffuseScale, `+0x204` mLightMapScale, `+0x20c` mShadowMapScale, `+0x214` mDetailScale, `+0x21c` mScaledUVScale).

- **sLightmapMatrix** = `(lm.mUVOffset.xy, lm.mUVScale.x·mesh.mLightMapScale.x, lm.mUVScale.y·mesh.mLightMapScale.y)`, and `lightmapUV = TEXCOORD2·zw + xy`.
- **sShadowmapMatrix**: the same rule with the static-shadow-map texture and mShadowMapScale.
- **sScaledUVMatrix** = mesh.mScaledUVScale.
- **sTextureSize0** = diffuse T3Texture `+0x3c`/`+0x40`.
- **sTextureMatrix0/1** (diffuse) is a 2×2 matrix plus offset (VS: `uv = (m0.x·u + m0.z·v, m0.y·u + m0.w·v) + m1.xy`).
  - It is built by 0x67c620 from: the diffuse texture's mUVOffset and mUVScale; mesh.mDiffuseScale (×instance `+0x74`); and the material instance's 5 UV-animation parameters (`+0x6c..+0x94`: translate, scale, shear, shear origin, rotate).
  - Which keys or chores drive those instance parameters was not traced.
- The detail matrix (second 0x67c620 call) uses the detail record `+0x6c..+0x98` and mDetailScale.

**Treehouse values:**
- All 267 slice textures have mUVOffset (0,0) and mUVScale (1,1).
- All 1,005 slice meshes have identity scales (`meshjson/scene_mesh_scales.tsv`).
- So **sLightmapMatrix = (0,0,1,1)** and the diffuse matrix is the identity, unless a chore animates the instance UV parameters.

## Implementation checklist (flutter_scene)

1. **Shadow maps (CPU, per type-3 light × caster):**
   - Run the fit in §1a: bounds corners, eye = C − dir·0.7·diag, light-view AABB, pad, snap, ortho.
   - Use bias = Light Shadow Bias world units (0.15).
   - Render the caster depth into a 1024² depth target with viewport [0,1022)², slope-scaled bias 1.0 (raster-equivalent) and the material's cull mode.
   - Using flutter_scene's own directional cascade is not faithful; it is only an approximation.
2. **Receiver `.fmat`** (`shadowCatcher` model or custom), computed forward per fragment:
   - For each caster map: `occ_c = 0.25·Σ_i (1 − cmp(s.xy + k_i.x·r.xy + k_i.y·r.zw, sat(s.z)))·sat(N_v·Ldir_v + doublesided)·0.6`.
     - `s = viewPos·inverse(V)·M_c`.
     - `r = random_lookup(screenUV·20)·2 − 1`, with the nearest-sampled `random_lookup` texture.
     - Out-of-map reads count as lit.
     - Use a bilinear hardware compare if available (D24X8 PCF).
   - Combine casters: `occ = max_c occ_c`.
   - `col = col·(1 − occ·1.0)` for black shadow colour; in general `lerp(ShadowColor, col, 1 − occ·ShadowIntensity)`. Apply before fog.
   - Apply only to materials whose group light set contains the shadow light (table in §1d), including lightmapped environment.
   - N is the vertex normal, not normal-mapped.
3. **Specular `.fmat`:**
   - When the material has a specular colour and intensity and slot lights, switch to per-pixel lighting.
   - Banded specular: A and B from `specfit.py(mSpecularPower)`; colour remap `sat(c·0.765625 − 0.015625)`; intensity = mfReflectivity; add after the albedo multiply.
4. **Emissive:** sMaterialEmissiveIntensity = 2.0.
5. **UVs:** lightmap UV = TEXCOORD_1·(mUVScale × mLightMapScale) + mUVOffset (identity in the treehouse).
6. **Outlines:** skip the creeper outline until the oracle shows otherwise. If it is ever enabled, use effect 11 with width `0.4·COLOR1.x·0.05`.

## Still open

1. **Gutter and viewport.** Confirm how the shadow-map viewport handles the gutter (zero offset implies rendering into [0,1022)²). Also: the hardware-PCF sampler filter (point or linear), and the clear depth and gutter values (shadow struct `+0xac/+0xb0`; constructor 0x6842b0 not read).
2. **Which objects 0x660ba0 draws into caster i's map.** Only caster i, or every caster inside its box.
3. **The exact variant bits for effect 48** (VAR_PCF_SAMPLE / LINEAR_DEPTH_FETCH / SHARP) at draw time. The math is the same apart from hardware PCF, saturation, and sharp mode.
4. **The VAR_SHADOW selection flag `0x20`** in the material build, and the Object-buffer fill of sRecieveShadowsDoublesided. Both are INFERRED.
5. **Possible sign problem in SP3e.** SP3e said a type-0/3/9 light's "position = dir×1000" points toward the light. The shadow camera shows `dir` is the light's **travel** direction (treehouse shadow light dir.y = −0.256). Re-check the sign SP3e used when folding directional lights into the SH.
6. **Glow composite** with bloom 0 (does the sun disc glow?), and the BufferPost[38/39] fill (0x97e4e0 region).
7. **COLOR1 default** for missing vertex inputs under the CrossOver oracle (decides the creeper outline).
8. **Water normal-map shader math** (2 materials), and the material-instance UV-animation keys (`+0x6c..+0x94`).
9. **Unused keys.** "Extended Specular" consumer (0x6abe0f); "Light Shadow Distance Falloff"; scene "Specular Multiplier *" keys (off in the treehouse).

## Files

**Repo scripts** (source only), in `research/2026-10-10/sp3e2/`:

| File | Purpose |
|---|---|
| `dis.py` | Prints any address range of the full listing, with .rdata strings and constants annotated |
| `loadscan.py` | Scores functions by the displacements they read |
| `shadowkeys.py` | Dumps a slice agent's flattened keys, or the module defaults |
| `matcensus2.py` | Material census of spec, glow, outline and map fields per agent |
| `meshscales.dart` | Prints D3DMesh UV scales; run with `--packages=.dart_tool/package_config.json` |
| `specfit.py` | Port of the specular band fit |

**Drive outputs**, in `/Volumes/external/mcsm-data/research/2026-10-10/sp3e2/`:

| File | Contents |
|---|---|
| `scene_render_482ba0.asm`, `frame_485.asm` | Scene render and frame orchestrator |
| `shadow_680.asm`, `shadow_67f.asm`, `shadow_67fa10_680450.asm`, `shadow_passes_680fa0.asm` | Shadow setup, fit and pass builders |
| `shadow_render_6834e0.asm`, `shadowbuf_9808c0.asm` | Shadow render and BufferShadow fill |
| `shadowvol_989.asm` | Shadow grid helpers |
| `rsapply_987.asm` | Render-state → D3D9 state mapping |
| `groups_6a5070.asm` | Shadow cast/receive group resolution |
| `matgpu_668a20.asm` | Material GPU buffer layout |
| `fx/` | Named dumps: p41392/41393/41424/41425/41426/41428/41429 (occlusion), p24332–24334 (shadow map), p24344/24352 (G-buffer), p24292/24800/24802 (glow), `mesh_DIFF_SPEC_FOG.txt` |
| `lua_*.txt` | Project, _project, _system, Tools, Assets and Menu_Options disassembly |
| `props/json/prop/` | project_settings, project_render_system and module props |
| `meshjson/` | Agent→mesh map, scene mesh list, UV-scale TSV, mesh JSON |
| `treehouse_shadowkeys.txt`, `treehouse_matcensus2.json` | Treehouse shadow keys and material census |

Sources (for the D3D9 missing-input note): [Wine d3d9 default vertex-shader diffuse test (wine-cvs, June 2015)](https://www.winehq.org/pipermail/wine-cvs/2015-June/107089.html); [MonoGame thread on missing vertex-shader input components](https://community.monogame.net/t/solved-vertexdeclaration-vertexelementformat-and-vertexshaderinput-datatypes/10305).
