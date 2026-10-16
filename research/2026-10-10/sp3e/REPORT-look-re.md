# SP3e look RE: closing the open questions of REPORT-look

S1 `GameApp.exe` (build "101 2015-RC 2016.05.17"), shader pack `MCSM_pc_Shaders_mem.t3fxpack`, treehouse slice `adv_forestTreehouse`.

Saved verbatim from the look RE agent's report; subagents can't write report files.

Two sections come from delegated sub-research and are summarised here with their evidence:
- the `.probe` format and SH sampling (§4), from `research/2026-10-10/sp3e/probe/probe.py`;
- the light composer (§5), from `research/2026-10-10/sp3e/composer/`.

**Tags:**
- **PROVEN**: read from exe machine code, shader bytecode or game data, with the address or file given.
- **INFERRED**: a reasoned conclusion that isn't directly read.

All addresses are GameApp.exe virtual addresses. Game-derived outputs are in `/Volumes/external/mcsm-data/research/2026-10-10/sp3e/`, listed at the end.

## Summary of rules

1. **S1 shades and outputs in display (gamma) space.**
   - `project_render_system.prop` sets "Gamma Correct" = false. That turns off `D3DSAMP_SRGBTEXTURE` on every texture and `D3DRS_SRGBWRITEENABLE` on every render target.
   - No gamma ramp is ever set.
   - The final post pass is the identity at the default Brightness, apart from a clamp to [0,1].
   - PROVEN.
2. **Every shader constant has a name.**
   - The exe registers every effect parameter (buffer, member, float offset) in a table built at 0x663490 and 0x665fd0. The packed shaders map (buffer slot, first register, count) in their wrapper.
   - So every constant in every compiled shader now has a name, and the CPU code that fills it was traced. PROVEN.
3. **`c26.z` = sExposure = 2^(camera "Exposure").** It is 1 in the treehouse. PROVEN.
4. **`c30` = sLightMapColor = the lightmap texture's `mHDRLightmapScale`** (T3Texture +0xc4), the same value on all three channels.
   - The scene's "HDR lightmaps Enabled/Intensity" is written but never read: it's dead.
   - sLightMapGamma is 1. PROVEN.
5. **Alpha test** discards when `tex.a × COLOR0.a × sVertexAlpha ≤ sAlphaRef`.
   - sAlphaRef is the per-material value if ≥ 0, else the agent's "Render Sorted Alpha Ref" (default 0.5). PROVEN.
6. **Fog:** `f = clamp((viewDepth − Fog Near) / max(Fog Far − Fog Near, 1e-6), 0, 1) × FogColor.a`, then `out = lerp(col, FogColor.rgb, f)`.
   - Per-agent "Fog Override settings" replaces enabled/near/far: the skydome and sun are unfogged.
   - PROVEN.
7. **Light falloff and wrap.**
   - Falloff: `att = sat(1 − (d − Min)/(Max − Min))²`. If Max − Min ≤ 0.01: `sat(256 − 256·d/Max)²`. If Max ≤ 0.01: 0.
   - Wrap: `sat((N·L + w)/(1 + w))`.
   - PROVEN.
8. **Light colour:**
   - `final.rgb = lerp(Light Color Dark, Light Color, Dimmer) × Intensity`, `final.a = Color Correction`.
   - Per-slot diffuse = `final × fade × Light Intensity Diffuse`.
   - PROVEN.
9. **Only point lights (type 1) get the 4 per-pixel/per-vertex slots.**
   - Directional lights (type 0), excess point lights, and the faded-out part of the 4th slot are folded into L2 SH with exact constants.
   - The nearest local-ambient light (type 2) and the scene Ambient Color are added to the SH DC term.
   - Lightmapped meshes ignore every light except "Dynamic on LightMap" ones.
   - PROVEN.
10. **Slot ranking.**
    - Key lights first, then the weight `att̄ × (B + w + (SpecI + 1)/2)` (or `att̄ × (0.01·B + (SpecI + 1)/2)` when w < 0).
    - The previous frame's slot-0 light gets ×10.
    - The 4th slot fades as the 5th approaches it.
    - "Legacy Light Limits" is off.
    - PROVEN.
11. **Light groups.**
    - A material's group is `Render Lighting Groups[diffuse texture]`. If there's no entry, it is the agent's most frequent group, or "default" if the map is empty.
    - A light lights the material if its "Light Groups" contains that symbol.
    - PROVEN. 17 of 21 treehouse group symbols are resolved.
12. **LightEnv probe** (see §4).
    - The `.probe` blob is fully decoded, and the tetrahedral walk and LightEnv SH formula were ported.
    - The SH goes straight into c5..c13, after saturation, tint and intensity.
    - PROVEN.
13. **Light composer** (see §5).
    - The rig moves to the camera position on camera cuts only.
    - Its yaw is clamped to the key clamp (110°) or the fill clamp (80°).
    - PROVEN.
14. **Shadows are deferred.**
    - A full-screen DirectionalLightShadow pass writes a screen-space occlusion map. It uses 4 PCF taps, `N·L` from the G-buffer, and × shadow-light intensity.
    - Receivers apply `lerp(ShadowColor, lit, 1 − occ.a × sMaterialShadowIntensity)` before fog.
    - `mReceiveShadowIntensity < 0` means "use the agent's Receive Shadow Intensity" (default 1).
    - PROVEN for the shader math; INFERRED for the frame wiring.
15. **Outlines.**
    - Materials with flag 0x100000 (toon normals) use SceneToonOutline2 (effect 11); flag 0x200000 uses SceneToonOutline (effect 10).
    - Render state 0x100 = invert culling.
    - The outline width is `size × COLOR1.x × 0.05`, and COLOR1 is **vertex slot 6**, which no treehouse mesh has.
    - So the creeper's outline is probably zero-width. PROVEN chain; the D3D9 default value for a missing input is INFERRED.

## 0. Method: the effect-parameter tables

The key to everything below:
- **Shader wrapper.** Each Telltale shader wrapper is `u32 0x13375005, u32 nParams, u32 codeSize, [VS only: u32 vertex-attribute mask], nParams × (u32 slot, u32 firstReg, u32 count)`, followed by the D3D9 bytecode (PROVEN, e.g. shaders 907/908/143).
- **Slot numbers.** Each slot indexes a 0x18-byte descriptor array at 0xe02f58, and the code at 0x663490 and 0x665fd0 fills each descriptor's name, type and float offset (PROVEN; `paramtable.py`).
- **Buffer arrays.** A shader declares each buffer as a float4 array starting at buffer offset 0. So register `firstReg + k` holds buffer floats `4k .. 4k+3`.

**Buffer slots** (index = (descriptor VA − 0xe02f58)/0x18):

| Slot | Buffer | Size (floats) |
|---|---|---|
| 0 | BufferCamera | 108 |
| 1 | BufferScene | 16 |
| 2 | BufferObject | 32 |
| 3 | BufferLights | 156 |
| 4 | BufferTexture | 24 |
| 5 | BufferMaterial | 36 |
| 6 / 7 | BufferSkinning / BufferSkinning_Low | |
| 8 | BufferOutline | 12 |
| 9 | BufferShadow | 56 |
| 10–13 | Particle, Simple, Post (184), Brush | |

| Slot | Sampler |
|---|---|
| 14 | sDiffuseMap |
| 15–20 | sDetailMap, sNormalMap, sDetailNormalMap, sSpecularMap, sEmissiveTextureMap, sReflectionMap |
| 21 | sLightMap |
| 22–25 | sStaticShadowMap, sCartoonLightingMap, sShadowMap, sProjectedMap |

**Member offsets** (floats; register = base + off/4, component = off%4):

- **Camera:**

  | Offset | Member | Offset | Member |
  |---|---|---|---|
  | 0 | sViewProjectionMatrix (4 rows) | 38 | sCameraFilterSize |
  | 16 | sTransposeViewZ | 40 | sProjectionMatrix |
  | 20 | sCameraParams | 56 | sViewMatrix |
  | 24 | sCameraPosition | 72 | sInvViewMatrix |
  | 27 | sSharpDetailFilter | 88 | sPrevViewProjectionMatrix |
  | 28 | sViewport | 104 | sUnprojectDepthParam |
  | 32 | sBackbufferParams | **106** | **sExposure** |
  | 36 | sInvGameSize | 107 | sInvExposure |

- **Scene:**

  | Offset | Member |
  |---|---|
  | 0 | sColorPlaneColor |
  | 4 | **sFogColor** |
  | 8 | **sShadowColor** (xyz) |
  | 11 | sBrushMipBias |
  | 12 | **sFogParams** (xy) |
  | 14 | sHDRRange |

- **Object:**

  | Offset | Member |
  |---|---|
  | 0 | sWorldMatrix (3 rows) |
  | 12 | sPrevWorldMatrix |
  | 24–27 | brush values |
  | 28 | sRecieveShadowsDoublesided |

- **Lights:**

  | Offset | Member | Offset | Member |
  |---|---|---|---|
  | 0 | sLightMinDistance | 84 | sLight0Color |
  | 4 | sLightInvDeltaDistance | 88 | sLight0SpecularColor |
  | 8/12/16 | sLightPositionX/Y/Z | 92–99 | primary rim |
  | 20 | **sSHParam0** | 100/104/108 | **sLightColorR/G/B** |
  | 24 | sSHParam123 (3 regs) | 112–120 | specular RGB |
  | 36 | sSHParam45678 (5 regs) | 124–132 | rim RGB |
  | 56 | **sSHMin** | 136 | rim wrap |
  | 60 | sLightPrimaryShadowDirection | 140 | rim occlusion |
  | 64 | **sLightWrapAroundA** | 144 | reflection SH params |
  | 68 | **sLightWrapAroundB** | 148 | reflection colour |
  | 72 | sLightToonOpacity | 151 | reflection mip count |
  | 76 | sLightAmbientOcclusion | 152 | lightmap specular position |
  | 80 | sLightColorCorrection | 155 | lightmap specular intensity |

- **Texture:**

  | Offset | Member |
  |---|---|
  | 0 | sTextureMatrix0 |
  | 4 | sTextureMatrix1 |
  | 8 | sTextureMatrix2 |
  | 12 | **sLightmapMatrix** |
  | 16 | sShadowmapMatrix |
  | 20 | sScaledUVMatrix |
  | 22 | sTextureSize0 |

- **Material:**

  | Offset | Member | Offset | Member |
  |---|---|---|---|
  | 0 | sVertexColorScale | 23 | sMaterialSpecularGloss |
  | 1 | sVertexColorGamma | 24 | sMaterialSpecularOnAlpha |
  | 2 | sVertexAlpha | 25 | sMaterialGlossExponent |
  | 3 | sMaterialBumpDepth | 26 | sMaterialToonGradientCutoff |
  | 4 | **sMaterialDiffuseColor** | 27 | sMaterialSoftDepthOpacity |
  | 8 | **sMaterialAmbientColor** | 28 | sGlowIntensity |
  | 12 | **sLightMapColor** | 29 | sMaterialRimBumpScale |
  | 15 | sLightMapGamma | 30 | **sMaterialEmissiveIntensity** |
  | 16 | sMaterialSpecularColor | 31 | **sAlphaRef** |
  | 19 | sMaterialSpecularIntensity | 32 | sDetailAlpha |
  | 20 | sMaterialSpecularFactorA | 33 | **sMaterialShadowIntensity** |
  | 21 | sMaterialSpecularFactorB | 34 | sMaterialAOIntensity |
  | 22 | sMaterialSpecularToonThreshold | 35 | sMaterialAOFalloff |

- **Outline:**

  | Offset | Member |
  |---|---|
  | 0 | sMaterialSilhouetteColor |
  | 4 | sMaterialSilhouetteInvertColor |
  | 8 | sMaterialSilhouetteParams |

- **Shadow:**

  | Offset | Member |
  |---|---|
  | 0 | sShadowDirection |
  | 3 | sShadowLightIntensity |
  | 4 | sShadowLightColor |
  | 8 | sShadowGutterColor |
  | 12–24 | sShadowMatrixRow0..3 |
  | 28 | sShadowPCFKernel |
  | 44/48 | sShadowTextureMatrix0/1 |
  | 50 | sShadowMapOffset |
  | 52 | sShadowMapSize |

**Tool.** `research/2026-10-10/sp3e/fxnamed.py` dumps any program with every register named, for example `c26.z{Camera.sExposure}`. Named dumps of the important mesh variants are in `.../sp3e/fx/`.

**Corrections to REPORT-look:**
- `c5` is sSHParam0 (the SH DC term), not a separate "ambient". It always applies, including to lightmapped meshes.
- `c24`/`c57` is sMaterialAmbientColor.
- `c30` is sLightMapColor.
- In the lit vertex shaders, `c0`/`c1` are Min/InvDelta, `c16`/`c17` are WrapA/B and `c25`..`c27` are colours.

## 1. Gamma vs linear: display space, no sRGB anywhere (PROVEN)

**Texture reads.** The texture bind at 0x67def0 calls SetTexture (device vtbl+0x104) and then `SetSamplerState(stage, D3DSAMP_SRGBTEXTURE=11, v)` (vtbl+0x114, at 0x67e115).
- `v = (byte[0xd89591] && texture+0x50 == 1) ? 1 : 0`.
- Texture +0x50 is the surface gamma (eSurfaceGamma_sRGB = 1).

**Render-target writes.** SetRenderTarget at 0x47d1e1..0x47d325 sets `D3DRS_SRGBWRITEENABLE` (0xc2, vtbl+0xe4) to 1 only if the same byte 0xd89591 is set and the target surface is sRGB.

**What sets 0xd89591.**
- It is the "Gamma Correct" render setting. The callback is registered at 0x48a59c (Symbol at 0xdd9018). The setter at 0x4895f0 writes `this+5` with `this` = 0xd8958c.
- Its initial value in `.data` is 0.
- It lives in `project_render_system.prop`, the only S1 prop with these keys. Decoded:
  - Gamma Correct = **false**
  - Legacy Light Limits = false
  - Legacy Use Default Lighting Group = false
  - Extended Specular = false
  - Use Legacy DOF = false
  - Enable Brush Outline = false
  - Force Load Full Textures = false
  - Text Leading Fix = true

**Other gamma paths are all off or dead:**
- Every other use of 0xd89591 linearises only when Gamma Correct is on:
  - colours via 0x63b830 (light colours 0x6bc670, material colours 0x6a230d, fog/scene colours 0x65ac98, LightEnv tint/ambient 0x69d44b);
  - `sVertexColorGamma`/`sLightMapGamma` = 2.2 instead of 1.0 (0x668a26).
- **No gamma ramp.**
  - IDirect3DDevice9::SetGammaRamp (vtbl+0x54 on the device at [0xdd3da4]) is never called.
  - Lua `RenderSetGamma` (0x72d4d0 → 0x480fd0) stores a float at 0xd892f8 and sets a dirty byte at 0xdd3d77. Neither is ever read except by `RenderGetGamma`.
  - No S1 Lua calls them.
- **The Brightness option is a post "levels" setting.**
  - Brightness.lua: `Brightness_Set(level)` writes `module_scene.prop`:
    - "FX Levels Enabled" = true;
    - "FX Levels Black Point" = 0.07 − 0.14·clamp(level, 0, 1);
    - "FX Levels White Point" = 1;
    - "FX Levels Intensity" = 1.
  - It runs at boot with `GetPreferences().Brightness`, whose default is 0.5 in `project_settings.prop`. So the black point is 0.
- **The FX_PostColor levels constants** (0x97db3c..0x97e148):
  - sLevelScalar = 1/(White − Black);
  - sLevelAdder = −Black/(White − Black);
  - sLevelIntensity = 1/max(Intensity, 0.01);
  - the shader computes `pow(sat(c·scalar + adder), levelIntensity)`.
  - At the default brightness this is the identity.

**Consequence for SP3e.**
- Sample all textures raw and do all shading arithmetic on the raw values.
- The value that reaches the D3D9 backbuffer is `sat(shaded)`.
- In flutter_scene, output `SRGBToLinear(sat(shaded))` from the `.fmat` and keep tonemapping linear. The final LinearToSRGB then reproduces the original byte. This is the approach already proven in REPORT-look.
- Brightness, if exposed, is the levels formula above as a PostEffect after the encode. Its default is the identity.

## 2. Shader constants and the code that fills them

### 2.1 Camera: exposure (PROVEN)

Camera buffer fill at 0x67bee0:
- `sExposure = pow(2.0, cam+0x1b0)` (0x67c249: double 2.0 at 0xc4a9d0, pow at 0xb5423a).
- `sInvExposure = 1/sExposure`.
- `cam+0x1b0` is the Camera "Exposure" key (setter 0x5f3780).

Every mesh PS ends `out.rgb = max(col × sExposure, 0)`. All 28 treehouse cameras have Exposure 0, so the multiplier is 1.

### 2.2 Scene buffer: fog and shadow colour (PROVEN, 0x97ece0)

| Member | Value |
|---|---|
| sFogParams | `(Fog Near, 1/max(Fog Far − Fog Near, 1e-6))` |
| sFogColor | scene "Fog Color" (RGBA) |
| sShadowColor.xyz | scene "Shadow Color" (scene+0xa8) |
| sBrushMipBias | −1 |
| sHDRRange | 6 if the view is HDR, else 1 (unused by the mesh shaders) |
| sColorPlaneColor | the FX colour plane, if enabled |

**Vertex shader:**
```
f = min(max(-dot(worldPos, sTransposeViewZ) - FogParams.x, 0) * FogParams.y, 1) * FogColor.a
```

**Pixel shader:** `lerp(col, FogColor.rgb, f)`.
- Fog is applied after lighting and shadow, and before exposure.
- Fog is linear in planar view depth, not radial.

**Per-agent override** (0x6abee7):
- If "Fog Override settings" (render object +0x415) is set, the object uses its own "Fog Mesh Enabled" (+0x416), "Fog Mesh Near Plane" (+0x428) and "Fog Mesh Far Plane" (+0x42c) in place of the scene's.
- "Fog Mesh Color" is not used in this path.
- **Treehouse:** `obj_skydomeDayForestStage` and `obj_sunForestStage` have Override = true and Mesh Enabled = false, so they get no fog. Everything else uses near 50, far 290, colour (0.694, 0.608, 1.0, a = 1).

### 2.3 Material buffer (PROVEN; CPU struct built at 0x6a1ba0, rearranged into the GPU layout at 0x668a20)

| GPU member | Value | Where |
|---|---|---|
| sMaterialDiffuseColor | agent "Render Diffuse Color" (+0x38c) × material diffuse (mesh material +0x108) × instance colour (+0xc8) × instance scalars | 0x6a24f7–0x6a2580 |
| sMaterialAmbientColor | agent "Render Emission Color" (+0x37c) + material ambient (+0x12c) | 0x6a25c7 |
| sLightMapColor.xyz | **`mHDRLightmapScale`** of the material's lightmap texture (T3Texture +0xc4; the descriptor at 0x47b6a3 gives 0xc4), the same scalar ×3; 0 with no lightmap | 0x6a2808, 0x668ad4 |
| sLightMapGamma | 1.0 (2.2 only with Gamma Correct) | 0x668ae3 |
| sAlphaRef | per-material-instance ref (+0xa4) if ≥ 0, else agent "Render Sorted Alpha Ref" (render object +0x378; `module_renderable.prop` default **0.5**) | 0x6a1fb3 |
| sMaterialShadowIntensity | material `mReceiveShadowIntensity` if ≥ 0, else agent "Receive Shadow Intensity" (+0x410; default **1.0**) | 0x6a26f0 |
| sVertexAlpha | ("Render Constant Alpha" ≥ 0 ? Constant Alpha × Multiply : 1) × instance alpha | 0x6a23fa |
| sVertexColorScale | ±1 (−1 if mesh material flag bit 26) | 0x6a2621 |
| sMaterialEmissiveIntensity | 2 × the emissive texture's +0xb8 value | 0x668b35 |
| sGlowIntensity | instance glow if ≥ 0, else material glow | 0x6a1fd0 |

Every treehouse material has a white diffuse and a black ambient, and every treehouse agent keeps the default Render Diffuse Color (white) and Emission Color (black). So diffuse = 1 and ambient = 0.

### 2.4 Mesh shading formulas (PROVEN; named dumps in `.../sp3e/fx/`)

**Lightmapped** (program 1852/1853; vs 907/909, ps 908):
```
lm  = tex2D(sLightMap, TEXCOORD2*sLightmapMatrix.zw + sLightmapMatrix.xy)
L   = (lm.rgb * HDRLightmapScale * lm.a)^2 + vtx            // DXT1 lightmaps: lm.a = 1
vtx = sSHParam0 + sMaterialAmbientColor [+ 4 slot lights per vertex, if VAR_DIFFUSE_LIGHT]
alb = tex2D(sDiffuseMap, (m0.x*u+m0.z*v+m1.x, m0.y*u+m0.w*v+m1.y)).rgb * sMaterialDiffuseColor
out = (max(lerp(L*alb, FogColor, f) * sExposure, 0), 1)
```

**Emissive lightmapped** (ps 1306): `col = L·alb + emissiveTex·alb·sMaterialEmissiveIntensity`.

**Unlightmapped, not skinned** (programs 12–23): lighting is per **vertex**.
```
lit = [max(SH9(N), sSHMin) if VAR_SH else sSHParam0] + sum_i diff_i*att_i*color_i + sMaterialAmbientColor
col = alb * lit, then fog, then exposure
```

**Skinned** (programs 256+, e.g. ps 143): the same sum, evaluated per **pixel**.

**Lights** (identical in VS and PS):
```
toL_i = sLightPosition[i] - worldPos; d_i = |toL_i|
diff_i = sat(dot(N, toL_i/d_i) * WrapA[i] + WrapB[i])
att_i  = sat(InvDelta[i] * d_i + MinDist[i])^2
```

**SH9** (shader basis, exact order):
```
c5 + c6*y + c7*z + c8*x + c9*x*y + c10*y*z + c11*z*z + c12*x*z + c13*(x*x - y*y)
```

**Alpha test** (ps 50; the VS reads COLOR0 = slot 5): discard when `tex.a × COLOR0.w × sVertexAlpha ≤ sAlphaRef`.

**Vertex colour:** `lit += COLOR0.rgb × sVertexColorScale` (added to the light, not multiplied into the albedo).

**Shadow receive** (program 22):
```
o = tex2D(sOcclusionMap, (vPos + 0.5) * sBackbufferParams.xy)
col = lerp(sShadowColor, alb*lit, 1 - o.a * sMaterialShadowIntensity)    // before fog
```

### 2.5 Lights buffer packing (PROVEN; fill at 0x980f10, caller 0x69d2d0)

For slot `i` (0..3), the SoA component is **3 − i** (0x9810a6). Slot 0 is also copied to sLight0Color and sLight0SpecularColor.

| Member | Value |
|---|---|
| sLightMinDistance | `Max ≤ 0.01`: 0. `Max − Min ≤ 0.01`: 256. Otherwise: `1 + Min/(Max − Min)` |
| sLightInvDeltaDistance | `Max ≤ 0.01`: 0. `Max − Min ≤ 0.01`: −256/Max. Otherwise: `−1/(Max − Min)` |
| sLightPosition | light world position (0x6bcee0) |
| sLightWrapAroundA / B | `1/(1+w)`, `w/(1+w)`; w clamped ≥ −0.999999 by its setter (0x6bce70) |
| sLightColorRGB | `final.rgb × fade × Light Intensity Diffuse`. Zero if the object is lightmapped and the light is not "Dynamic on LightMap", or if both Diffuse Intensity and Color Correction ≤ 1e-6 |
| sLightColorCorrection | `final.a × fade × Diffuse Intensity` |
| specular RGB | `final × fade × Light Intensity Specular` |
| rim RGB | `final × fade × Rim Intensity` |
| sLightToonOpacity, sLightAmbientOcclusion | Light Toon Opacity, Light Ambient Occlusion |
| sLightPrimaryShadowDirection | shadow light: type 4 → normalise(pos − centre); otherwise its direction |

Light positions (0x6bcee0, jump table at 0x6bd394):
- **Types 1, 2, 4–8, 10:** the agent's world position.
- **Types 0, 3, 9:** `dir × 1000`, where `dir = agentWorldRot·(0,0,1)` (0x6bc750; vector at 0xd893a4).

So a directional light's local +Z points **toward** the light.

Final light colour (0x6bc670):
- `final.rgb = (Dark + (Color − Dark)·Dimmer)·Intensity`, with Dark = "Light Color Dark" (default black).
- `final.a = Light Color Correction`.
- Light setters' member offsets (0x6bca10..0x6bce70):

  | Offset | Member |
  |---|---|
  | +0x34 | type |
  | +0x38 | intensity |
  | +0x3c | dimmer |
  | +0x40 | toon priority |
  | +0x44 | toon opacity |
  | +0x48 | colour correction |
  | +0x4c | diffuse intensity |
  | +0x50 | specular intensity |
  | +0x54 | rim intensity |
  | +0x58 | AO |
  | +0xa0 | on |
  | +0xa1 | dynamic on lightmap |
  | +0xa2 | key light |
  | +0xac | colour |
  | +0xbc | colour dark |
  | +0xdc | max |
  | +0xe0 | min |
  | +0xe4 | wrap |

The fill returns feature bits (0x982d86) that pick the program variant:
- 1 → VAR_DIFFUSE_LIGHT;
- 2 → VAR_SPECULAR_LIGHT;
- 4 → VAR_SH (something was folded);
- 8 → VAR_RIM_LIGHT.

The c5 DC term is used even without VAR_SH (vs 907, vs 12).

## 3. Light selection, SH folding and light groups

### 3.1 Gathering (0x6b8ee0, called from 0x688350) (PROVEN)

**Inputs:**
- the light set of the material's group;
- the object's centre `C` (state+0x98 transformed) and radius `r` (state+0xa4 × 1.0, or × 1.1 if render object +0x324);
- the previous frame's slot-0 light `L0prev` (state+0x20).

For each light in the set:
1. Skip it if "Light Turned On" is false, or if `final` (all 4 components) is 0.
2. Compute the selection brightness `B = (0.30·Color.r + 0.59·Color.g + 0.11·Color.b) × Intensity × Dimmer`, using the **raw** Light Color.
3. Sort it by type:

| Type | Treatment |
|---|---|
| **0 directional** | → list **DIR**, weight B. |
| **2 local ambient** | Keep only the **nearest** to C, by squared distance to the light position. There is no range check. |
| **10** | Keep the nearest. |
| **3, 4, 9 shadow** | Remember it as the object's shadow light (the last one iterated). It is not lit. |
| **1 point, 7, 8** | Let d = \|C − pos\|. Skip if `d − r > Max`. For type 1, compute the weight below and put it in **PT**. Types 7 and 8 → **OTHER**, weight B. |

Weight for type 1 (0x6b916e):
```
rng = max(Max - Min, 0.01)
a1 = max(1 - max(d - r/2 - Min, 0)/rng, 0);  a2 = max(1 - max(d + r/2 - Min, 0)/rng, 0)
att = (a1^2 + a2^2)/2
weight = att * ((SpecIntensity + 1)/2 + (w >= 0 ? B + w : 0.01*B))   // w = Light Wrap Around
if light == L0prev: weight *= 10
```

**Ordering** (comparator 0x6b9cc0): **"Light Key Light" lights first**, then **descending weight**.

**Legacy Light Limits** (0xd8958d) would cap these at 3 points / 1 directional / 0 others. It is off in S1.

### 3.2 Slot filling (0x688350) (PROVEN)

```
slots = []; prev_w = 100000; prev_key = true
while PT and len(slots) < 4:
    (L, w, key) = pop front of PT; f = 1
    if len(slots) == 3 and PT and front(PT).key == key:          # 4th slot fades as the 5th catches up
        top = (prev_key != key) ? w + 0.1 : prev_w
        if top - front(PT).w > 0: f = min(f, (w - front(PT).w)/(top - front(PT).w))
    if f > 1e-6: slots.append((L, min(f, 1))) else: REST.append(L)
    prev_w, prev_key = w, key
REST += remaining PT + OTHER;  DIRS = DIR
```

**Slot order.**
- With the agent's toon flag (render object +0xca) set, slots are sorted by Light Toon Priority, descending.
- Otherwise slots 1..3 are sorted by the light agent's name Symbol, and slot 0 stays the strongest light (0x6895df, comparator 0x68a500).

**Callers.** All three callers pass 0 for the "SH ratio" argument, so the 0x6879c0 branch is dead.

### 3.3 Folding the rest into SH (0x980f10 + 0x9f3070) (PROVEN)

The accumulator is 9 × RGBA, starting at 0.

`Fold(d, c, w)` (constants at 0xdc2aac.. are 4/17, 12/17, 60/17, 5/17, 15/17):
```
acc0 += c*4/17*(1 + w/2)
acc1,2,3 += c*12/17*(2/3 - w/6)*(d.y, d.z, d.x)
k = (1 - w)/4
acc4,5,7 += c*60/17*k*(dx*dy, dy*dz, dx*dz)
acc6 += c*5/17*k*(3dz^2 - 1)      // shader multiplies c11 by z^2 only: keep this quirk
acc8 += c*15/17*k*(dx^2 - dy^2)
```

What gets folded, in order:
1. **Slot remainders.** A slot light with fade < 1 contributes `final·(1−fade)·DiffI·att̄` along `normalize(pos − C)`.
2. **REST.**
   - Types 1 and 7: `Fold(normalize(pos − C), final·att̄·DiffI, w)`.
   - Other types: `acc0 += final·att̄·DiffI`.
3. **DIRS.** `Fold(dir, final·DiffI, w)`, with no attenuation.

   Steps 1–3 apply only if the object isn't lightmapped (or the light is Dynamic on LightMap) and DiffI > 1e-6.
4. **LightEnv probe**, if the scene has "LightEnv Enabled" and the agent has "Render LightEnv Enable" (§4).
5. **DC term:** `acc0 += scene "Ambient Color" + final(nearest local ambient)`.
   - The ambient light counts only if the object isn't lightmapped or the light is Dynamic on LightMap.
   - No DiffI factor and no attenuation are applied.
6. **sSHMin** = the running minimum of 0 and every folded colour, so normally **0**. The shader then does `max(SH9(N), 0)`.

### 3.4 Light groups (PROVEN)

**Lights.** "Light Groups" is a set of Symbols; the default (`module_light.prop`) is {"default"}. The setter 0x6be1b0 adds the light to the scene light-set of each Symbol (0x497780 / 0x496e90; one set per Symbol).

**Meshes** (0x6a5358..0x6a54ae). For each mesh material:
- key = the diffuse-texture Symbol;
- group = `Render Lighting Groups[key]` if present;
- otherwise, with "Legacy Use Default Lighting Group" off (S1), group = the **most frequent group value in that agent's map** (0x6a5197..0x6a52f4). Ties go to the lowest Symbol CRC. The group is "default" if the map is empty.

**Each distinct group** of an agent gets its own light-env state and BufferLights. The stride is 0xd0, at render object +0x2cc/+0x2dc.

**Treehouse group symbols** (CRC-64 of the lower-cased name; brute-forced):

| Symbol | Name |
|---|---|
| 4da51cb93be70ba1 | default |
| b756933e692222b9 | char_shared |
| 7d8cf085979f20e3 | env_grassshadows |
| 0f26b8854d541974 | env_grass |
| 47d0f298dedb957d | env_skydome |
| b4458769e0856388 | env_clouds |
| 4e535d31fdf8d4f0 | env_treesa |
| fd67c8f939a6f8d6 | env_treeflatsa |
| 3a76eac5c398a363 | env_treeflatsb |
| dfcb5d097433ca0a | env_banners |
| 7bc82d53d8692410 | env_treehouseinside |
| 77c3b14fccec12cc | env_lampredstone |
| 144271844c21c8cc | env_montage |
| 4d4d8a56cdab54f9 | env_montagestone |
| 1cdcd34d6b8d0204 | obj_treehouse |
| 53ef02e65e47cca9 | obj_chesta |
| cefb3ac4e8888687 | obj_trapdoor |

**Unresolved** (only the hash matters for behaviour):

| Symbol | Used by |
|---|---|
| 0dd914e1dc35e6a4 | Torch_AF lights |
| 87395ca3318d2340 | Torch_D lights |
| 123b6ebf8ebc4a71 | montage shared |
| 6cc3fcabbb1283aa | sugarCane |
| d0a74f078ff48391 | the shadow light only |

### 3.5 Treehouse lights

Full table in `.../sp3e/treehouse/look_values.json`. Dark is black and Dimmer is 1 unless noted.

| Light | Type | Groups | final (rgb) | Min / Max | c0 / c1 | Wrap | Notes |
|---|---|---|---|---|---|---|---|
| lightrig_light_char_shared_key | point | char_shared | 1, .957, .725 | 300/300 | 256 / −0.8533 | 0.30 | on rig (0,25,200); chore Dimmer 0.75 at 10.31 s |
| lightrig_light_char_shared_fill | point | char_shared | .445, .455, .486 | 300/300 | 256 / −0.8533 | 0.65 | rig (0,0,−200) |
| light_char_skyfill | dir | char_shared | .618, .688, .750 | | | 0.60 | → SH |
| light_CHAR_Torch / 02 / 03 | point | char_shared (Torch also obj_chesta) | .7 .467 0 / .9 .6 0 / .8 .533 0 | 2/4.6, 2.15/3, 2.45/4.5 | | 0 | |
| light_CHAR_Window | point | char_shared | 1.5, 1.435, 1.088 | 1/12 | 1.091 / −.0909 | 0.70 | |
| lightrig_light_char_shared_shadow | type 3 | char_shared, default, +6 | .6 .6 .6 | | | | shadow light, not attached to the rig |
| light_env_default, light_fx_blockBreak | local amb | default (+ Torch groups) | 1 1 1 | | | | DC for non-lightmapped default-group meshes (nearest one) |
| light_ENV_Torch, _D, _D01, _AF, _AF01 | point | default / Torch_D / Torch_AF | .3 .268 .184 (AF: .6 .536 .367) | 1/1.8–2.5 | | 0.20 | **Dynamic on LightMap** |
| light_OBJ_TreehouseInt_Key / _Fill / light_OBJ_skyfill | dir / amb / dir | obj_treehouse, obj_trapdoor, (obj_chesta) | .45 .353 .235 / .156 .126 .081 / .3 .235 .156 | | | 0 / – / 0.6 | |

**Consequences:**
- **Lightmapped environment.** Only the 5 Dynamic-on-LightMap torches can add light (per vertex), plus `c5` = scene Ambient (0). Everything else is in the lightmap.
- **Characters** (char_shared): the 4 slots are the best 4 of {key, fill, Torch×3, Window} by the §3.1 weight (no Key Light flags are set). The losers and the skyfill fold into SH, plus the probe SH for the 27 LightEnv agents. There is no local ambient in char_shared.

## 4. LightEnv `.probe` (sub-research; PROVEN unless noted)

**Layout** (all 73 S1 files, trailing bytes = 0). After the MSV5 header:

| Field | Value |
|---|---|
| `[b]String mName` | empty |
| `i32 mVersion` | 1 |
| `i32 mTetrahedraCount` | T (treehouse 124,262) |
| `i32 mProbeCount` | P (treehouse 20,347) |

These are followed by one raw blob of 72T + 80P bytes (serializer 0x6cd4b0, pointers 0x6cc180):

| Record | Size | Layout |
|---|---|---|
| Tetrahedra | 72 B each | `f32 M[3][4]` (row-major), `i32 neighbour[4]`, `u16 point[4]` |
| Positions | 12 B each | `Vector3` per probe, Telltale world |
| Hull rays | 12 B each | `Vector3` per probe: unit outward on hull vertices, else 0 |
| ProbeSH | 56 B each | `i16 R[9], G[9], B[9]`, 2 pad bytes; value = i16 × 32/32767 |

**Tetrahedra:**
- **Inner** cells: M's 3×3 is the inverse of `[v0−v3 | v1−v3 | v2−v3]`.
- **Outer** cells: `point[3]` = 0xffff (cubic) or 0xfffe (quadratic). These are extruded hull prisms.
- `neighbour[j]` is the cell across the face opposite `point[j]`.

**Sampling** (0x6cc200 from 0x6a8570):
- **Point:** the world position of the "Render LightEnv Node" bone ("head"), else the agent root.
- **Re-sample:** when the node moved by more than √0.001, or when the scene LightEnv keys change. The last cell is cached and there is no smoothing.
- **Walk:**
  - inner cell: barycentrics `w = M·(p − v3)`, `w3 = 1 − Σ`;
  - outer cell: solve for t on the hull rays (quadratic 0x984eb0 / cubic 0x984f80), giving triangle barycentrics with w3 = 0;
  - step to the neighbour opposite the most negative weight;
  - stop when the step would go back to the cell just left, or after T steps.
- **Accumulate:** `SH = Σ max(w_i, 0)·probeSH_i`, not renormalised.

**SH constants** (0x98207b..0x982986), for every coefficient k:
```
L = 0.30 s.r + 0.59 s.g + 0.11 s.b
I = scene LightEnv Intensity × agent "Render LightEnv Intensity" (default 1)
C_k += (L + Sat·(s_ch − L))·Tint_ch·I
```
- No basis constants are applied: slot k goes straight to c(5+k).
- "LightEnv Background Color" and the probe resolutions are never read at runtime (bake-only, INFERRED).

**Treehouse at Jesse's rest-pose head** (−5.219, 1.542, −0.188):
- cell 15077, weights (0.024, 0.410, 0.316, 0.251);
- s0 = (0.087, 0.105, 0.035);
- with I = 0.3 and Sat = 4: sSHParam0 = (0.0215, 0.0435, −0.0412).

So the probe gives a faint green fill, with blue clamped by sSHMin = 0.

**Code:** `research/2026-10-10/sp3e/probe/probe.py` (`check`, `dump`, `sample`). Outputs are in `.../sp3e/probe/`.

## 5. Light composer (sub-research; PROVEN unless noted)

**What it is.** The composer exists only in Lua: LightComposerCamera.lua, LightComposerCommon.lua and CameraCutDetector.lua.

**Setup.**
- It hooks `lightrig_rig` (parent `camLightComposer_rig.prop`) on agent setup.
- It registers a cut detector on scene-open-finished.
- Nothing runs per frame except the detector.

**Values:**

| Setting | Value |
|---|---|
| Key Clamp | **110°** (rig instance) |
| Fill Clamp | **80°** |
| Cut Detection Velocity | **150 u/s** |
| Detector threshold | 25 u/s (`project_settings.prop`; prefs inheritance INFERRED) |
| Composing | on by default |

**UpdateRig(cam)**, only on a detected cut with `lastCutSpeed ≥ 150`:
1. Restore the authored rotation.
2. Set the rig's world position to the camera's world position.
3. Let `c` and `r` be the XZ-normalised forwards (`worldQuat·(0,0,1)`). `angle = acos(|c·r|)`, `facingFill = c·r < 0`, `T = facingFill ? Fill : Key`.
4. If `angle > T`, rotate about Y by ±(angle − T), with the sign from `cross(c, r).y` and facingFill.
   **Correction (2026-10-16):** inverted. The bytecode (pc 103 `LT 0 T angle`, then `RETURN`) returns when `T < angle`, so the rig turns only when `angle ≤ T`, by `T − angle`. composer_ref.py has the same error. The port now runs the shipped script in mcsm_game (docs/formats/visual.md, "Light composer").
5. Apply two 0.0012345° nudges about X and Z.

**Closed form:**
- Let `Δ = wrap180(rigYaw0 − camYaw)`, with `yaw = atan2(fwd.x, fwd.z)`.
- Key side: if |Δ| > K, `rigYaw = camYaw + sign(Δ)·K`.
- Fill side: if 180 − |Δ| > F, `rigYaw = camYaw + sign(Δ)·(180 − F)`.

**Treehouse:**
- The authored yaw is 123.0° and K = 110 > 90, so the key side never clamps.
- The rig rotates only for camYaw in (23°, 33°) → +100, or (213°, 223°) → −100.
- Key world position = camPos + R·(0, 25, 200); fill = camPos + R·(0, 0, −200).

**Cut detection.**
- **Camera switch:** `RenderDelay(4)` holds 4 frames unrendered, then stop, restart, update.
- **Within one camera:** a cut is `|Δpos|/avgFrameTime ≥ 25`, or the forward rotates more than (fov + lastFov)/2 (that case sets speed 999999).
- There is no smoothing.
- LightComposerCharacter.lua is inert in the treehouse.

**Code:** `research/2026-10-10/sp3e/composer/composer_ref.py` (frame-stepped model with self-checks). Listings are in `.../sp3e/composer/`.

## 6. Shadows

**Receiver side (PROVEN).**
- `lerp(sShadowColor, lit, 1 − occ.a·sMaterialShadowIntensity)` from the screen-space `sOcclusionMap`, applied before fog.
- Treehouse Shadow Color is black.
- `mReceiveShadowIntensity = −1` on all treehouse materials means "use the agent's Receive Shadow Intensity", which defaults to 1.

**Occlusion pass (PROVEN shader math; effect 47 DirectionalLightShadow, program 41392, vs 5608 / ps 5609, rs 0x2200000).** A full-screen quad:
1. Reconstruct the shadow-space position from `sLinearDepthMap` and sShadowMatrixRow0..3.
2. Take 4 PCF taps of `sShadowMap`, rotated by `sRandomLookup` (UV ×20) and `sShadowPCFKernel`. Each tap tests `mapDepth ≥ pixelDepth`.
3. Decode the normal from `sGBuffer0Map.xy` (`·4 − 2` sphere-map decode).
4. Output `occ.a = 0.25·Σshadowed × sat(N·sShadowDirection + g.z) × sShadowLightIntensity`.

The shadow map itself is effect 8 (rs 0x1f).

**INFERRED wiring:**
- Casters are the "Cast Shadow" agents (9 in the treehouse) in the cast group.
- The light is `lightrig_light_char_shared_shadow` (type 3, intensity 0.6, static).
- Receivers are agents with "Receive Shadows" (default true).

The BufferShadow fill (matrix fit, kernel, intensity source) and the pass order were **not** traced.

## 7. Outlines

**Which effect a material uses** (0x6972b0). Each material has effect slots for main (0), pre-Z (5) and G-buffer (9), plus outline slots:
- material flag bit 20 (0x100000) → outline slot 3 = **effect 11 SceneToonOutline2**, slot 4 = effect 12;
- material flag bit 21 (0x200000) → slot 3 = **effect 10 SceneToonOutline**.

PROVEN.

**When the pass is drawn** (0x6a3e30): only if the agent's "Render Toon Outline" (+0x440, default true) is set and the agent is visible. PROVEN.

**Render state 0x100.** The render-state bitfield widths are at 0xc38900 (built at 0x4f64e0). Field 4 (bits 6–7) is the cull mode, and field 5 (bit 8) is "invert cull": it swaps CW and CCW at 0x987be6. So 0x100 = front-face culling. PROVEN.

**SceneToonOutline2** (vs 4002 / ps 4003):
```
depth = clamp(viewDepth, SilParams.x, SilParams.y)
s = max((0.606693*CameraParams.z*depth, 0.606693*depth), 0.01)
off = SilParams.z * COLOR1.x * 0.05 / s
n = normalize((ViewProj · normalize(World·NORMAL1)).xy)
clip.xy += n*off*clip.w;  clip.z = min(clip.w, clip.z + |n_clip.z|*0.001*clip.w)
out = lerp(SilColor, FogColor, fog) * sExposure, alpha 1
```

**Inputs** (VS attribute mask 0x141): slots 0, 6 and 8.

The engine's slot → usage table (0xc62f08 / 0xc62f3c; PROVEN):

| Slot | Usage | Slot | Usage |
|---|---|---|---|
| 0 | POSITION0 | 7 | TANGENT0 |
| 1 | TEXCOORD0 | 8 | **NORMAL1** |
| 2 | NORMAL0 | 9 | TEXCOORD2 (lightmap) |
| 3 | BLENDWEIGHT0 | 10 | TEXCOORD3 |
| 4 | BLENDINDICES0 | 11 | TEXCOORD4 |
| 5 | COLOR0 | 12 | TEXCOORD5 |
| 6 | **COLOR1** | | |

**COLOR1.x has no source in the treehouse.**
- The declaration builder (0x986003) binds only the streams a mesh has; it binds no default stream.
- Slot 6 exists only in `ui_dot`. The only treehouse mesh with `_TOON_NORMAL` is `skM0_creeper`, which has no slot 6.
- So COLOR1.x reads the D3D9 default for a missing input: 0 in practice, with w = 1. This is INFERRED, and consistent with the alpha-test path, which reads COLOR0.w on hundreds of meshes without vertex colour and still renders.
- **So the creeper's outline is likely zero-width and invisible.** Verify with the CrossOver oracle before implementing outlines.

**SceneToonOutline (effect 10)** does not extrude. It draws the silhouette colour on back faces at the original depth.

## 8. Other facts needed for the treehouse

- **Per-vertex vs per-pixel:** non-skinned meshes light in the VS; skinned meshes light per pixel. PROVEN.
- **HDR lightmaps Enabled/Intensity is dead.** The setters at 0x495e60/0x495eb0 write scene+0x298/+0x29c, which nothing else reads. PROVEN.
- **FX_PostColor always runs.** Brightness.lua forces "FX Levels Enabled" on; at the defaults it is the identity.
- **Treehouse post effects:** tonemap, RGB tonemap, DOF, vignette tint and FX colour are all off.
- **RGBM buffer:** the `sqrt(c)/4` encode holds values up to 16. The final 8-bit write saturates.
- **Not traced:** alpha-blend sorting (20 treehouse materials; use back-to-front, INFERRED) and glow/bloom (bloom intensity is 0).

## SP3e implementation checklist

1. **`.fmat` families** (unlit model, raw texture reads, output `SRGBToLinear(sat(col))`):
   - **Mesh-LM:** ps 908/1306 maths.
   - **Mesh-Vtx:** lighting per vertex, using c5..c14, 4 SoA lights and material ambient.
   - **Mesh-Skinned:** per pixel.
   - **Alpha test and VAR_SHADOW** variants.
   - **Fog** on view depth inside the `.fmat`.
2. **CPU per object × group:** gather (§3.1), slots and fade (§3.2), SH fold (§3.3), L0prev hysteresis, group resolution (§3.4).
3. **Probes:** port `probe.py` and sample at the head bone.
4. **Composer:** port `composer_ref.py`.
5. **Small rules:** Exposure 2^x, fog override per agent, alpha ref 0.5 fallback, receive-shadow intensity 1 fallback.

## Still open

1. **Shadow-pipeline wiring:** the BufferShadow fill, which agents are in the map, the pass order, and the G-buffer `g.z` term.
2. **The D3D9 default for a missing vertex input**, which decides COLOR1.x for outlines. Needs the oracle.
3. **Light-env state centre/radius** (state+0x98/+0xa4): presumably the mesh bounding sphere. Not traced.
4. **4 group symbols are not named.** Cosmetic.
5. **Alpha-blend sorting**, and what "Render Sorted Alpha Ref" means beyond its use as the alpha-test fallback.
6. **Slot +8 field** (2.0 for new lights): not read by the BufferLights fill. Its consumer was not traced.
7. **Toon flag (render object +0xca)** and the Toon Priority sort: not set in the treehouse as far as was checked.

## Files

**Repo scripts** (source only), in `research/2026-10-10/sp3e/`.

| File | Purpose |
|---|---|
| `paramtable.py` | Recovers the effect-parameter descriptor table |
| `fxnamed.py` | Disassembles a program with every register named |
| `keycallbacks.py` | Extracts property key → setter maps |
| `storescan.py` | Finds functions by their store-offset signature |
| `treehouse_look.py` | Resolves the treehouse lights and render agents |
| `probe/probe.py` | Sub-research: probe decoder, walk and SH |
| `composer/{composer_ref,disasm2,lua_reg_map,sym}.py` | Sub-research: composer model and Lua tooling |

**Drive outputs** (game-derived), in `/Volumes/external/mcsm-data/research/2026-10-10/sp3e/`:
- **Parameter tables:** `paramtable.txt`, `paramtable2.txt`, `paramtable_all.txt`.
- **Key → setter maps:** `scene_key_callbacks.txt`, `light_key_callbacks.txt`, `mesh_key_callbacks.txt`, `render_key_symbols.txt`.
- **Disassembly excerpts:**

  | File | Contents |
  |---|---|
  | `lightselect_6b8.asm` | gather |
  | `lightpack_688350_full.asm` | slots |
  | `lightsbuf_69d2d0.asm` | BufferLights caller |
  | `lightsbuf_980f10.asm` | BufferLights fill |
  | `shproject_9f3070.asm` | SH fold |
  | `matfill_6a2.asm` | material and batch build |
  | `vcalls.txt` | D3D9 state-call sites |

- **Named shader dumps:** `fx/*.txt`.
- **Treehouse values:** `treehouse/look_values.json`.
- **All S1 props:** `props/` (6,334 files).
- **Sub-research outputs:** `probe/` and `composer/`.
