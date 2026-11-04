# S2 frame: the passes Minecraft2.exe draws

The pass list of one treasure-room frame, as DXVK runs it under the Wine oracle, with each draw's shaders named by their effect.
Shaders and effects are in [shaders](shaders.md), what the material passes compute in [lighting](lighting.md).
Tools: `research/2026-11-03/s2d1/oracle/` (`look.sh`, `look2.sh`, `frame_graph.py`, `rdc_frame.py`).

## How the list was taken [ORACLE2 ep201 Treasure Room Intro]

- RenderDoc 1.46's Vulkan layer captures the x64 game under Wine and DXVK (the WoW64 mapping problem that stops it on S1 does not apply), triggered by F12 on the oracle's display.
- DXVK labels each render pass with its attachments and each draw or dispatch with its shaders' key hashes; its shader dumps (`DXVK_SHADER_DUMP_PATH`) match the pack shaders byte for byte, so every draw is named by pack shader and effect.
- With DXVK's descriptor heap and descriptor buffers on (DXVK 3.1.1's default on the RTX), RenderDoc's replay loses the device; with both off (`DXVK_CONFIG`) the capture replays on the RTX and every pass's targets can be saved; frames are the same either way.
- The moment: the debug start "Treasure Room Intro" at a fixed 1/30 s, cs_Enter_1 at 1.0 s and at 3.533 s, Ellie's banner hidden, and the first choice's frame.

## Render targets [ORACLE2 ep201 Treasure Room Intro]

- The back buffer is 1280 × 800 (the oracle's window); the 3D frame renders at 1280 × 720 and the final resolve letterboxes it.
- Scene depth is D32_SFLOAT_S8_UINT 1280 × 720; the G-buffer target R8G8B8A8; the scene colour R11G11B10 float (`B10G11R11_UFLOAT`), with a second R8G8B8A8 target written by the material passes (the glow mask, see [lighting](lighting.md) "Glow output"); depth of field works in R16G16B16A16 float at full and half size.
- Shadows: a D16 depth atlas of 4096 × 1024 with 2× MSAA for the key light's four cascades, a D16 504 × 504 2× MSAA target for a local light, and a 16-layer R16G16B16A16_UNORM 1024 × 1024 array with mips holding the filtered shadow moments.
- HBAO works on 320 × 180 deinterleaved R32 depth and RGBA8 normal layers (4 × 4 = 16 layers), a 1280 × 720 result and 640 × 360 blur targets.

## The pass list [ORACLE2 ep201 Treasure Room Intro]

In order, at cs_Enter_1 = 1.0 s (frame 695) and at the first choice (frame 3969):

1. `CS_ApplySkinning` (characters skinned in compute when they are on screen).
2. A local light's shadow: `SceneShadowMap` draws into the 504 × 504 depth target (several passes, one per face or view), then `CS_EnvLightMakeEVSM_Blur*` compute blurs into the moment array and `MakeMipLevel` builds its mips.
3. `SceneGBuffer`: opaque geometry into the R8G8B8A8 G-buffer and the scene depth (multi-draw batches).
4. `FX_CreateLinearDepth` into R32 1280 × 720, then `CS_DepthReduction_Pass0`, `PassN`, `PassFinal` (the depth range for the cascades).
5. HBAO: `FX_HBAO_DeinterleaveDepth` (4 passes × 4 targets), `FX_HBAO_DeinterleaveNormals` (4 × 4), `FX_HBAOMediumQuality` (16 passes, one per layer), `FX_HBAO_Reinterleave`, `FX_HBAOBlurHorizontalMedium`, `FX_HBAOBlurVerticalMedium`.
6. `CS_ShadowCascades_Auto`, `CS_CullShadowCasters`, then `SceneShadowMap` draws the cascades into the 4096 × 1024 atlas, then the moment blurs (four cascades × `Blur1`–`Blur4`, horizontal and vertical) and 16 `MakeMipLevel` passes.
7. `CS_LightDepthParameters`, `CS_LightClustering` (the light grid for the clustered local lights).
8. The main pass: `Mesh` programs into the R11G11B10 scene colour and the glow target with the scene depth (opaque, then the alpha-blended materials such as the glowing armour stand).
9. Glow: `FX_GlowPrepare` (640 × 360), `FX_GaussianBlur` horizontal and vertical at three or four sizes, `FX_Glow` composited into the scene colour.
10. `FX_MotionBlur` (when the camera's motion blur is on), `FX_NewDepthOfFieldPrepareAndMerge` (or the prepare and half passes), `FX_DepthOfFieldBlurH1x`/`V1x`.
11. `FX_PostColor` into R8G8B8A8 (tone mapping and colour; the Mesh passes have already multiplied by BufferCamera's sExposure).
12. SMAA: `FX_SMAA_EdgeDetect`, `FX_SMAA_BlendWeight`, `FX_SMAA_Final`.
13. A second `CS_LightClustering`, then `SceneSimple` draws over the frame (debug and simple primitives, nothing visible here).
14. `FX_FinalResolve` into the back buffer, then the swap chain's blit.

- No Bokeh pass runs in these frames, although the prefs' Bokeh quality is 3: Bokeh needs the camera's "Use Bokeh" (see Which post passes run).
- The oracle's prefs: Render Quality 9, Texture Quality 0, HBAO Platform Preset 5, HBAO Deinterleaving Type 0, DOF Quality 2, Bokeh Quality 3, Bokeh Occlusion Type 3, Glow Quality 0, FX anti-aliasing on.
- The frame at 3.533 s is byte-identical across two cold launches with the pinned seed, one with Ellie's banner hidden and one without (the banners are out of view there); the frame at 3.567 s across three.

## Frame constant buffers [EXE2 0x14045c440] [LOCAL s2_scene_check.dart] [ORACLE2 ep201 Treasure Room Intro, cs_Enter_1 3.533 s]

- Every block is laid out by the exe's member table (S2ShaderIndex.members); scalars no fill writes keep the previous frame's bytes, which no shader reads (the vec4 lanes past a vec3, the tail past the parameter's size, sDofStrength).
- Which non-material blocks the treasure-room frame binds, by pass of the list above: BufferScene once (SceneGBuffer, the shadow maps, the main pass, FX_FinalResolve); BufferHBAO per HBAO draw (43); BufferShadow for the four local moment blurs and CS_ShadowCascades_Auto; BufferSimple for every moment blur; BufferPost twice, one per view (640 × 360: FX_GlowPrepare and the depth-of-field blurs; 1280 × 720: FX_NewDepthOfFieldPrepareAndMerge and FX_PostColor). No pass binds BufferGaussian: FX_GaussianBlur reads only BufferCamera.
- Post and compute passes bind BufferCamera filled for their target: only sBackbufferParams (1/w, 1/h, 1/w, −1/h), sRelativePresentationScale (w/1280, h/720), sViewportInt (w, h, 0, 0) and sSharpDetailFilter (152.6575 · 1280/w here) change. Targets: glow 640 × 360, then the Gaussian pairs at 320 × 180, 160 × 90, 80 × 45; FX_Glow and the 3D passes 1280 × 720; the depth reduction 1280 × 720, 80 × 45, 5 × 3; light clustering 40 × 23 (32-pixel tiles).
- The scene time (sMaterialSceneTime) is the scene's own clock: each frame adds the frame step times the scene's time scale while the scene is active, wrapping at 21600 s [EXE2 0x1400c0440]. In the A2 frame it reads 3.6666665, one 1/30 s step behind the runtime clock at the same chore time.

## Colours [EXE2 0x140325940, 0x1401738a0]

- Linear lighting is always on on PC, so scene and camera colours reach the buffers as `powf(c, 2.2f)` per channel (UCRT powf), alpha unchanged: fog colour, colour plane, shadow colour, vignette tint, radial blur tint.

## Render settings [EXE2 0x14000e1d0–0x14000eeaa, 0x140173a70–0x140173d90]

- Static "Render - …" settings with their defaults, overridden by the prefs file where it names them: DOF Quality 2; Bokeh Quality 3; Bokeh Occlusion Type 3; Glow Quality 0; HBAO Platform Preset 5; HBAO Deinterleaving Type 2; HBAO Blur Quality 2; HBAO Quality 3; HBAO Resolution 1; HBAO Normals Type 0; HBAO Blur Downsampled 0; HBAO Intensity Scale 1.0; DOF Near Gauss Width LQ/MQ/HQ 0.1/0.05/0.025; DOF Far Gauss Width LQ/MQ 0.1/0.05 and "DOF Near Gauss Far HQ" 0.025 (the far HQ width); Max New DoF Blur Radius Low/Medium/High 24/32/48; New DoF Blur Clamp Rescale 1; Use MRT DOF 0; Use Unrolled DOF 0; Level Black Point 0, White Point 1, Intensity 1.
- The glow-quality query the post chain asks always answers 0 on PC (the old glow: FX_GlowPrepare, FX_GaussianBlur pairs, FX_Glow), whatever the setting.

## BufferScene [EXE2 0x1407bf8e0, 0x140472870, 0x1401306e3]

- The view gathers: fog (only when "Fog Enabled": colour rgb, alpha = "Fog Alpha" · colour alpha, near and far plane; zeros otherwise), the colour plane (when the scene's "FX Color Enabled" or the active camera's override is on, the camera's tint and opacity winning), "Shadow Color", the six LightEnv/LightCin shadow biases and bleed reductions, the moment atlas side (1024), the HDR flag (HDR targets and the scene's "After Effects Enabled"), the four NPR line keys, the global levels settings and the scene time.
- The fill: sColorPlaneColor, sFogColor as gathered; sShadowColor rgb; sBrushMipBias −1; sFogParams (near, 1/(far − near), the span floored at 1e-6, so 1e6 with fog off); sShadowLightBleedReduction and sShadowCinLightBleedReduction; sShadowMomentDepthBias and sShadowCinMomentDepthBias the moment and depth biases times 0.001; sShadowAtlasResolution and its reciprocal; sHDRRange 6 or 1; sGlobalLevelScalar 1/(white − black), Adder −black·scalar, Intensity 1/max(intensity, 0.01); sNPRLineAlphaFalloff, AlphaBias, Falloff, Bias; sMaterialSceneTime.
- sLineSamplingOffsets: sixteen fixed taps (the exe's constants 0x140d28590, …580, …570, …5a0 in that order). sTetrahedralMatrices: three columns (x, y, w) of four tetrahedral projections the exe builds once at start from fixed cameras (yaw 0, π, −π/2, π/2 at pitch ±0.4777); the port carries their bits [EXE2 0x14052bc90].
- Bit for bit on the A2 frame given its scene time.

## BufferPost [EXE2 0x1404716a0, 0x140525850, 0x140185b40, 0x140173b60]

- The view builds post parameters from its defaults, then the scene's levels (white, black, intensity: copied whether or not "FX Levels Enabled" is on), tonemap keys, per-channel tonemap keys, bloom threshold and intensity, the camera's radial blur and motion blur keys, the camera's far plane and focal scale 1/(2·tan(fov·scale·π/360)), the target size, "FX Force Linear Depth Offset", and the depth-of-field block below; vignette tint, falloff, centre, corners last. The fill runs once per view.
- Scene key handlers clamp as they store: tonemap intensity ≤ 0 stores 0; white point ≥ 1e-6; black point ≥ 0; pivots, strengths and far keys below 0 are ignored; signs store "value < 0"; per-channel keys ≥ 0. Camera handlers: radial in and out radius in [0, 1] (in below out), intensity and tint intensity in [0, 2], scale ≥ 0.
- Depth of field, when the camera's "Depth Of Field Enabled" (its unnamed near, far, near falloff, far falloff, near max, far max keys, see Camera keys) or else the scene's "FX DOF Enabled" ("FX DOF Near" …) is on and the DOF quality is not 0: falloffs ≥ 0.01, maxes in [0.01, 1], far ≤ 0 takes the camera's far plane; the resolution fraction 0.25/0.5/0.75 for quality 1/2/3 and the quality's Gauss widths; the blur pixel scale max(width, height)·fraction of the back buffer; with the camera's "Use High Quality DOF" the far blur radius min(farMax, 0.5)·2·scale·farWidth and the near one nearMax·nearWidth·0.5·scale, each then clamped by the blur radius setting (rescale on: max·clamp(r/48, 0, 1), with max 24/32 for quality 1/2 and a plain [0, 48] clamp at 3). The camera's bokeh brightness, blur, min and max size keys replace the defaults (0.25, 0.25, 0.005, 0.025); the brightness delta (0.075), falloff and domain stay at their defaults. "FX DOF Vignette Max" and "FX DOF FOV Adjust Enabled" are read only here. "FX DOF Auto Focus Enabled" queries the scene's focus (not ported).
- The fill: the FXAA reciprocals (−0.5, 0.5, −2, 2, 8, −4 over the target size), (1, −1, 0.25, −0.25); sTonemapParams (with intensity > 0.01: (t + white)/(white − black), …, 0, t with t = 1/intensity; else −t·black three times and t = 1/(white − black)); the toe, shoulder-minus-toe and cutoff of the near and far filmic curves and of each channel (transposed: lane c is channel c); the RGB white points repeat the scalar white points; levels as in BufferScene but from the scene keys; depth of field near and far plane over the far clip, ramps far/falloff (divided by the focal scale under FOV adjust), the sharp and blurry plane z values, scales and radii; sVignetteStart = centre, Range = max(corners − centre, 0); sRadialBlurInvDeltaRadius 1/max(out − in, 1e-6); sMotionBlurIntensity clamp(intensity/max(step·60, 1e-6), 0, 1); sScreenSpaceDepthScale 1, Offset 0.
- Bit for bit on both A2 views.

## Tonemap curves [EXE2 0x140912420, 0x1409126c0]

- From black b ≥ 0, pivot p ≥ b + 0.001, white w ≥ p + 0.001, toe strength t = clamp(1 − toe, 0, 0.99), shoulder s = clamp(shoulder, 0, 0.99): with a positive sign k = (p − b)(1 − t)/((w − p)(1 − s) + (p − b)(1 − t)), toe ((1 − t)k, kb(t − 1), −t, p − (1 − t)b), shoulder (ks + 1 − k, kw(1 − s) + (k − 1)p − kp, s, (1 − s)w − p); with a negative sign k = (p − b)(1 − s)/((w − p)(1 − t) + (p − b)(1 − s)), toe (k, −kb, t, (1 − t)p − b), shoulder ((1 − k)(1 − s) − ks, kw − kp(1 − s) − (1 − k)p(1 − s), −s, w − (1 − s)p); the cutoff is p. Every step is one float32 operation in this order.

## Camera keys [EXE2 0x1401923d0, 0x140195680]

- Keys the game ships without names, by symbol: 07a3cf79cb7694b3 depth-of-field near, 6f816a37d1b2736e far, 0a4fdb1eac5c5993 near falloff, b616d291fd67899c far falloff, f13008a477ae9814 near max, e80f2151b587e5a1 far max, a78605bf8a5bb6d9 near clip, 68af6db96e0722fb far clip (matched by value to the cs_Enter_1 camera's animated keys).
- The vertical field of view the HBAO setup uses is fov·scale·0.0130899 rad (π/240: the S2 "Field of View" is a 4:3 horizontal angle); the aspect is "Aspect Ratio" or, when not positive, the game's.

## HBAO [EXE2 0x1404743e0, 0x140476770, 0x1408f8d00]

- Presets: 3 turns HBAO off; 1–2 quality 2, no deinterleaving, half resolution, blur 2, downsampled blur; 4 quality 1, 2 × 2 layers, quarter resolution, per-pixel normals, blur 2, downsampled; 5 quality 2, 4 × 4 layers, half resolution, blur 2; 6 quality 3, 4 × 4, half, blur 3; 7 quality 4, 4 × 4, full, blur 3; other values use the separate settings. The treasure room (preset 5) runs the 4 × 4 path although its prefs say deinterleaving 0.
- Setup (all passes): every member starts at −1; sUVToView (2/P00, −2/P11, −1/P00, 1/P11) from tan(fovY/2) and the target's aspect; full and layer texel sizes; target scale; sRadius = (h/(2·tan))·(R/2)/layers, sNegInvRadius2 −1/R², sMaxRadiusPixels width·percent/layers, sAngleBias, sAOmultiplier 2/(1 − bias), sIntensity scale·intensity, sNoiseTexSize 4, sBlurSharpness, sAlbedoMultiplier 1, sLuminanceInfluence "HBAO Luminance Scale", sMaxDistance, sDistanceFalloff, sHBAODepthRange far − near, sProjectionParams (1, near, far, 1/far), the AO and blur screen params (w, h, 1 + 1/w, 1 + 1/h) at the resolution divisor and blur downsampling.
- Per pass: the depth and normal deinterleaves i = 0–3 set the offsets (2(i&1), i&~1) and its +x, +y neighbours; the exe's upload copies Offset01 into Offset11 too. Each of the 16 layer passes sets sJitter (cos a, sin a, r₂, 0), a = r₁·2π/directions (3, 4, 6, 8, 8 by quality) from a fixed table of 16 pairs. The 16 atlas draws set sLayerOffset ((i&1) + ((i>>1)&2), ((i>>2)&~1) + ((i>>1)&1)) times the layer size. Reinterleave and both blurs keep the last state.
- All 43 of the A2 frame's blocks match bit for bit. The 1× and 2× paths are not ported.

## BufferSimple [EXE2 0x14052dc50, 0x1407d8ab0]

- The fill copies colour, clip plane, texture matrices, text smoothness, index, copy offset and size, and writes sPrimitiveParams (1/cos(π/sides), sin a, cos a, parameter) with a = clamp(angle/2, 0, 1.5707961); no sides give UCRT's negative NaN.
- The key light's moment blurs bind, per cascade c, texture matrix (1, 0, 0, 1), colour (0, 0, 0, 1), copy offset (c·1024, 0), index c, no sides. The local lights' moment blurs bind the renderer's shared block (colour (0, 0, 0, 1), zeros), not written by their pass.

## Matrices [EXE2 0x140328e60, 0x140329c40]

- The exe's 4×4 inverse and product are straight-line SSE code; the port is generated from it (research/2026-11-04/s2r/sse_to_dart.py) and the inverse of the A2 camera's view matrix equals its sInvViewMatrix bit for bit.

## Which post passes run [EXE2 0x140130ea0, 0x140183cc0, 0x140184490, 0x1401338c0]

- Glow (FX_GlowPrepare at half size, FX_GaussianBlur pairs at ¼, ⅛, 1/16, FX_Glow): whenever the device's feature mask has its glow bit, so every frame on PC; bloom is passed in when "FX Bloom Intensity" > 0.
- FX_PostColor features: POST_TONEMAP with "FX Tonemap Enabled", then POST_TONEMAP_FILMIC for type 2 (plus the DOF variant with "FX Tonemap DOF Enabled"); POST_TONEMAP_INTENSITY whenever the intensity is above 0.01, with or without the tonemap (the intro compiled it alone with the vignette tint and beside the filmic curve) [ORACLE2 ep201 Treasure Room Intro, DXVK dumps]; the RGB tonemap with "FX Tonemap RGB Enabled" (and its DOF flag); levels when "FX Levels Enabled" and the levels are not (0, 1, 1); radial blur with the camera's "FX Radial Blur Enabled"; POST_VIGNETTE_TINT with "FX Vignette Tint Enabled"; the new depth of field and its quality below.
- Depth of field: on when the camera's "Depth Of Field Enabled" (or else the scene's "FX DOF Enabled") with near max + far max > 1e-6, and the DOF quality is not 0; the old DOF path is never taken on PC. Passes: FX_NewDepthOfFieldPrepareAndMerge (full size), a half-size copy, then FX_DepthOfFieldBlurH1x and V1x writing near and far targets together (the MRT path) at the quality's fraction (half size at 2). PostColor gains POST_NEW_DEPTH_OF_FIELD and the quality's flag.
- Bokeh: after the depth of field when the camera's "Use Bokeh" is set (and the Bokeh quality allows); off in the treasure room.
- Motion blur (FX_MotionBlur): with the camera's motion blur on and not delayed ("FX Delay Motion Blur"), suppressed when the camera moved or turned more than its thresholds since the last frame (where those thresholds are enabled); off in the treasure room.
- SMAA: edge detect, blend weight and final at full size with anti-aliasing on.

## How the post passes bind [ORACLE2 ep201 Treasure Room Intro, cs_Enter_1 3.533 s] [LOCAL s2_plan_check.dart]

- Each post and compute pass binds its effect's program by effect and static features; a pass binds exactly the blocks and textures its shaders declare, so FX_PostColor without depth of field reads only the scene colour.
- Linear depth: FX_CreateLinearDepth reads the scene depth into R32 at the render size. The depth reduction runs in 16 × 16 groups: Pass0 reads the linear depth and the depth's stencil into 80 × 45, PassN into 5 × 3, PassFinal into a 16-byte R32G32B32A32_FLOAT buffer that CS_ShadowCascades_Auto reads as `sBufferDepthRange`; each binds BufferCamera filled for the size it reads (1280 × 720, 80 × 45, 5 × 3).
- HBAO (4 × 4): four depth and four normal deinterleave passes write four 320 × 180 layers each (R32 depth, RGBA8 normals from the G-buffer), sixteen AO passes one layer each, the atlas draws all sixteen layers into one 1280 × 720 target (DXVK splits that pass after the fifteenth draw), then the reinterleave at 1280 × 720 and the two blurs at 640 × 360, the last into the target the main pass reads. The exe's target pool hands each AO layer the normal layer the pass before it consumed; the plan gives each its own.
- Glow: FX_GlowPrepare reads the scene colour and the glow mask (the G-buffer target the main pass writes second) into 640 × 360; FX_GaussianBlur's two passes (horizontal, vertical) at 320 × 180, 160 × 90 and 80 × 45, the vertex shader binding BufferCamera for its target; FX_Glow composites the scene colour, the prepare target and the three blurred sizes into a new R11G11B10 target with the scene depth bound but untested.
- Depth of field: PrepareAndMerge reads the engine's transparent black default texture as `sAlphaMeshLinearDepth` (no alpha-mesh depth pass runs), the linear depth and the glowed colour; the half-size copy is FX_NewDepthOfFieldPrepareHalf, whose pixel shader is byte for byte FX_HBAO_Atlas's (so DXVK names it as that one); BlurH1x and BlurV1x write near and far together, BufferCamera and BufferPost of the half view.
- SMAA: edge detect writes stencil 1 where it draws and blend weight tests it; both targets start cleared, since they read zero away from the edges. FX_PostColor and the three SMAA passes bind the scene depth.
- FinalResolve binds BufferScene, clears the 1280 × 800 back buffer and a D24S8 depth of its size, and draws the 1280 × 720 frame at y = 39, the rows above and below left black. The port takes the offset as (spare − 1) / 2 rounded toward zero, which fits this one frame [INF].
- Samplers: every post sampler clamps with mips 0 to 15.996. A render target samples filtered unless it is R32_FLOAT or depth; a slice texture by its own d3dtx sampler state (filter, wrap); the engine's default textures wrap in u and v. A program's sampler records override that: each `u32[3]` is (texture parameter index counted from parameter 44, `Sampler_sDiffuseMap`; state value; state mask), and bit 0x100 is the filter (the depth of field's record (16, 0, 0x100) makes `sAlphaMeshLinearDepth` point-sampled, its blurs' (26–31, 0x100, 0x100) keep their inputs linear).
- Checked against the A2 capture's replay plan: every pass from FX_CreateLinearDepth to FinalResolve aligns but the half-size copy, which needs a reslice (the slice's frame programs missed it); attachments, viewports, states, textures, samplers, BufferHBAO and BufferPost match bit for bit, and BufferCamera's per-target members. What differs is the session's: the camera's view matrices (within 1e-7 relative) and the scene clock, which the oracle's harness set by its pauses and seeks (3.6666665 against the session's 110 steps of 0.0333333, 3.6666632).

## Which batches draw [ORACLE2 ep201 Treasure Room Intro, cs_Enter_1 3.533 s] [LOCAL s2_plan_check.dart] [EXE2 0x14052ab80, 0x14052b0c0]

- An agent draws while `Runtime: Visible` holds; its meshes are its `D3D Mesh List` when that names any, else its `D3D Mesh`; a mesh draws while its `Mesh <stem> - Visible` is not false.
- The camera's view drops a mesh whose stored mBoundingBox, through the agent's world matrix, has no corner inside one of the six frustum planes, then each batch whose stored T3MeshBatch mBoundingSphere does not reach inside all six; this keeps exactly the treasure room's G-buffer and main-pass batches but for the session differences in s2.md. A sphere from the indexed vertices' box is too large (it keeps three BMountain batches the exe drops) and the batch box alone drops batches the exe draws. [INF]
- SceneGBuffer (material pass type 5) draws the opaque batches with stencil reference 3 where the batch has a lightmap entry and 1 elsewhere (the sky dome, the glass block); the main pass (type 0) draws them again with an equal depth test, then the blended ones.
- Light bits: an agent's `Render EnvLight Group` below 8 asks for ENV_LIGHTING and, when the group has a key light, ENV_KEY_LIGHT (the shadow bit drops in the lookup); `obj_skydomeSoluna` (group 16) draws unlit. The light blocks are the group's, variant 1 for a lightmapped batch and 2 otherwise. [INF]
- An add (blend mode 5) blends alpha one/one in both targets; the other blended modes leave alpha zero.
- Each render list is sorted before it executes: an array of its instances, `std::sort` ascending on a u64 key at each instance's start [EXE2 0x14052ab80, 0x14052b0c0]; the list holds the scene's agents last first, each agent's batches in order (the blended draws that tie stand in that order). The mesh draw packs per pass one of three keys [EXE2 0x14036a3b0]: the opaque depth key, trunc(min(max(d, 0), 200) · 0.005 · 1023) << 36, near first (G-buffer, shadow maps) [EXE2 0x14052a870]; the blended key, ((((kind << 16 | layer + 0x8000) << 10 | trunc((1 − min(max(d, 0), 200) · 0.005) · 1023)) << 10 | min(sub, 0x3ff)) << 26, kind 3 for a blended draw, layer `Render Layer` clamped to ±0x8000, far first [EXE2 0x14052a760]; and the main pass's opaque key, kind and layer, a twelve-bit depth with its low two bits cleared, then bits 8–25 of the program's and of a second object's addresses [EXE2 0x14052a8c0]. Kind is 2 for the alpha-test blend modes (2–4, 10–14), 3 for the blending ones and for any blended draw, else 0 or 1 by render-object flags [EXE2 0x14036ae2a]. The treasure room's blended order follows the blended key exactly; the opaque orders need the exe's depth point and its addresses, which the port stands in for (mesh_order.dart).
- Samplers follow the texture's `.d3dtx` sampler state (wrap U/V, bit 8 filtered); material textures filter at 16× anisotropy and the lightmap at 1×; the moment atlas is linear, clamped, 16×; the gobo array (a white texel when no light has one) linear, wrapped, 16×; the alpha meshes' line depth (a transparent texel) point, wrapped. Every sampler's W is clamped and its maximum LOD 15.99609375. The capture records a sampler only where a draw changes it.
- CS_ApplySkinning runs per skinned mesh any pass draws: 64 vertices a group; BufferMesh (vertex count and capacity, normal count, source stride 32, destination stride 12 + 4 per normal); the agent's BufferObject; the bone palette as three float4 rows per bone of posed · rest⁻¹ in the agent's root space (the treasure room's Jesse palettes agree within the session's pose differences, under 0.06); the mesh's first vertex buffer in; position, normal and tangent (signed bytes) out, which the skinned shadow programs read as TEXCOORD7.

## UI scene views [ORACLE2 ep201 Treasure Room Intro, first choice (cs_Enter_1 32.0 s + 27 frames)] [LOCAL s2_plan_check.dart]

- After SMAA's final pass and before FinalResolve, each drawn UI scene is a view of its own, in scene order (Scene Render Layer, render priority, activation): at the first choice ui_inventory, ui_notification, ui_dialog, ui_subtitle and ui_overlay, one CS_LightClustering each (its camera, e.g. cam_ui_dialog at (0, 0, 41), clip 0.06–600, filled for the grid's size; its scene's light blocks, empty in every UI scene), then a pass over the post output (its sRGB view) with the 3D view's depth, which only the views with draws record.
- The views' clustering reads a depth-parameter texel (16 / log2 120, 16, 0, 0) where the 3D view's CS_LightDepthParameters writes its own; where the 120 comes from is untraced. [INF]
- Meshes draw with their Mesh programs, unlit (static ALLOW_HBAO, dynamic VAR_LINE_DEPTH_ALPHA_TEST only, as no light or key light lights a UI view), from the material pass of their blend class (each pass type comes once per class the material compiled; `Material - Blend Mode` 1 takes class 2: the buttons' CRC 1bb1e7a4bdb757e7, not class 0's add4f93b937e24d9; the 3D view's Soluna keeps its class-0 program, so the 3D view's rule is not this one [INF]), blended (source alpha, inverse source alpha, alpha kept: write mask 7) and tested GreaterEqual against the 3D depth, writing depth only with `Render Depth Write Alpha` (the timer's masks); the line-depth input is a transparent texel.
- Text2 agents draw as their layout's quads, shadows then glyphs, from one vertex buffer of position (float3), UV (float2) and colour (RGBA8): the shadows with SceneSimple_Texture_AlphaOnly, the glyphs with SceneSimple_Texture, both with VERTEX_COLOR, on the font page (BC3, sampled through a UNORM view whatever its gamma flag) with its sampler state at 16× anisotropy, blended as the meshes but without depth or culling. The layout is GameApp.exe's but for three things: no half-texel UV offset, Leading spacing lines without changing a single line's height (the buttons' Leading 0.9 lays out as 1), and the quads placed in float32 step by step (the shadow corners round so); the buttons' vertices match bit for bit. Their BufferObject holds only the world rows, an identity last world and the members' defaults (no alpha). In the view's render list a text sorts after its agent's batches, at depth 0 when on screen, its shadows (sub-index 0) before all glyphs (1): the capture's buttons draw meshes, masks, all four shadows, all four glyphs. [INF the texts' key]
- A Screen text (orientation 0) draws through an orthographic camera over its reference screen (Text Reference Screen Size, 1920 × 1080 for the dialog's buttons; x right, y up, depth 0–100, identity view; its BufferCamera has near and far −1, a field of view of one game unit and the default camera as the last view), with BufferObject's world Text Scale · Non-Proportional at its anchor projected through the view's camera into the reference screen: the dialog's second button at (2.53, −4.05, 0) through cam_ui_dialog lands at (1213.11, 134.83) with scale 0.95. BufferSimple: colour (1, 1, 1, 1), identity texture matrix.
- The cursor draws after FinalResolve, in its pass: SceneSimple_Texture on a unit quad (strip; position and UV as float2) through an orthographic camera of the back buffer's pixels (y down, depth 0–1, not reversed), world scale 32 at the hotspot less (16, 16), ui_cursor_default point-sampled, alpha-blended (alpha too). [INF the cursor's window fraction]

## Skeletons mix only for drawn agents [EXE2 0x140130ea0, 0x140130770, 0x14035e040, 0x14035e900, 0x14035ea10, 0x14036ce10, 0x140382c10, 0x140383b80, 0x140384720] [ORACLE2 ep201 Treasure Room branches]

- The render step builds one list per active scene of its render objects whose flags (+0x40 and +0x44) share a bit of 0x70000, with no view test. [EXE2 0x140130770]
- It then calls each listed object's animation update (RenderObjectInterface slot 7, `RenderObject_Mesh` 0x14035e900) twice. [EXE2 0x14013163f, 0x140133215]
  - The first call passes "mix" only when the object's +0x2bd byte is set, that is, when it drew in its last draw build.
  - Between the calls, the view test (slot 6, 0x14035e040) marks in each list entry the cameras whose frustum takes the object's sphere and then its box. [EXE2 0x14035e7f0–0x14035e83d]
  - The second call mixes the objects whose +0x2bd is clear and that some camera now sees.
- `_UpdateSkeletonAnimation` (0x14036ce10, run directly or as a SkeletonAnimationJob) updates attached parents first, then the SkeletonInstance (0x140382c10, guarded by the frame counter at +0x194). [EXE2 0x14036ce10, 0x140371f00, 0x14037cb20]
  - With mix, it runs the pose mixer and writes the bone nodes (0x140383b80 → 0x1403835d0).
  - Without, it only rebuilds the skinning matrices from the bone nodes as they stand (0x140384720), so those nodes keep the last mixed pose. [EXE2 0x140383b80, 0x140384720]
- The draw build (slot 8, 0x14035ea10) sets +0x2bd when it submitted at least one draw and its fade/LOD state did not change this frame; otherwise it clears it. [EXE2 0x1403603e8–0x14036041c]
- So a skeleton mixes in frame N when its agent drew in frame N − 1 or is in a camera's view in frame N; otherwise its bone nodes hold an older pose. Footsteps2 reads those nodes ([sound-frame](sound-frame.md) "Footsteps").
- The port runs the rule at the session's render step (`S2Visibility`, `mcsm_game/lib/src/look/s2_visibility.dart`), in the headless session and in the player's sim alike.
  - The view test there is the shown camera's frustum against each visible, unhidden agent's meshes: their stored box, then their stored sphere, unposed.
  - "Drew last frame" stands as "was in view last frame": draws into shadow maps alone, and the fade/LOD reset, are left out. [INF]
  - A slice without mesh bounds counts every shown agent as drawn.
- On S2c's branch 1 the session then plays 213 footsteps against the exe's 212. 200 fall on the exe's frames: 196 of 205 for agents on screen and 4 of 8 off screen. The 13 others land 1 to 6 frames before the exe's, as an agent comes into view (research/2026-11-03/s2c4/footsteps.py on the work slice). [LOCAL debug_run.dart --choose=1,1,1,1]

## What S1's frame shares [LOCAL docs/formats/telltale/visual]

- Kept in kind: a G-buffer pre-pass before the colour pass, glow on HDR colour, FX_PostColor, SMAA, the linear depth for depth of field.
- New in S2: compute passes (skinning, depth reduction, cascades, caster culling, moment blurs, light clustering), moment shadow maps with mips in place of S1's screen-space occlusion buffer, clustered local lights, HBAO, the R11G11B10 HDR colour target, motion blur, the new depth of field and Bokeh, NPR line passes, and lightmap atlases with directional data.
