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
10. `FX_MotionBlur`, `FX_NewDepthOfFieldPrepareAndMerge` (or the prepare and half passes), `FX_DepthOfFieldBlurH1x`/`V1x`.
11. `FX_PostColor` into R8G8B8A8 (tone mapping and colour; the Mesh passes have already multiplied by BufferCamera's sExposure).
12. SMAA: `FX_SMAA_EdgeDetect`, `FX_SMAA_BlendWeight`, `FX_SMAA_Final`.
13. A second `CS_LightClustering`, then `SceneSimple` draws over the frame (debug and simple primitives, nothing visible here).
14. `FX_FinalResolve` into the back buffer, then the swap chain's blit.

- No Bokeh pass runs in these frames, although the prefs' Bokeh quality is 3: Bokeh needs a camera with its depth of field set up for it. [INF]
- The oracle's prefs: Render Quality 9, Texture Quality 0, HBAO Platform Preset 5, HBAO Deinterleaving Type 0, DOF Quality 2, Bokeh Quality 3, Bokeh Occlusion Type 3, Glow Quality 0, FX anti-aliasing on.
- The frame at 3.533 s is byte-identical across two cold launches with the pinned seed, one with Ellie's banner hidden and one without (the banners are out of view there); the frame at 3.567 s across three.

## What S1's frame shares [LOCAL docs/formats/telltale/visual]

- Kept in kind: a G-buffer pre-pass before the colour pass, glow on HDR colour, FX_PostColor, SMAA, the linear depth for depth of field.
- New in S2: compute passes (skinning, depth reduction, cascades, caster culling, moment blurs, light clustering), moment shadow maps with mips in place of S1's screen-space occlusion buffer, clustered local lights, HBAO, the R11G11B10 HDR colour target, motion blur, the new depth of field and Bokeh, NPR line passes, and lightmap atlases with directional data.
