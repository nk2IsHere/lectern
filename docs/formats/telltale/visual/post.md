# Post effects, Render Quality and the render area

This file covers what S1's exe does around and after the main passes: the Render Quality level, the final anti-aliasing, the glow chain, the toon outline, FX Color and FX_PostColor, depth of field, and the screen area the scenes draw on.
Lighting and shading are in [shading](shading.md), shadow maps in [shadows](shadows.md).

## Render Quality [EXE 0x46d0e0–0x46d670, 0x72cf90–0x72d220, 0x66c930, 0x983230] [LOCAL Project.lua, project_settings.prop]

### Where S1 keeps it

- The level lives in the prefs key `Render Quality` (int32; Symbol 4344f72eaec1940e), default 7 in `project_settings.prop`, a parent of the prefs. [LOCAL]
- The PC prefs file is `Documents\Telltale Games\<game>\prefs.prop` (`ttcache:prefs.prop`). [LOCAL]
- A prefs file without a Render Quality key runs on the default 7.
  [ORACLE harness]
- The exe never reads the key itself; the string is not in the binary. [EXE]
- `Project.lua` runs once per process `RenderSetCurQualityLevel(prefs["Render Quality"])`, then `RenderAfterEffectsOnOff(q >= 7)` and `RenderSetFXShadowsRenderingQuality(q >= 7 and 2 or 0)`. [LOCAL Project.lua]
  A value of −1 would take the last entry of `RenderGetQualityLevels()`.
- `RenderAfterEffectsOnOff` and `RenderSetFXShadowsRenderingQuality` read their argument and do nothing in the PC exe. [EXE 0x72d4a0, 0x72d470]

### No menu control in S1 [LOCAL]

- S1's Graphics menu (`Menu_Options.lua` `Menu_Graphics`) has Texture Quality, FX anti-aliasing, Windowed and Resolution only.
- No S1 script but Project.lua and the tool-only Tools.lua and Assets.lua touches Render Quality.
- S2's `Menu_Options.lua` adds a `renderQuality` list toggle (`label_renderQuality`, a `Render Quality` key callback `OnRenderQualityChange`), and S2's GameOverrides adds a debug button.
- Settings reach the prefs file through `Settings_Commit` → `SavePrefs()`, which returns whether it saved. [EXE 0x743c10, 0x408260]

### Lua API [EXE]

- `RenderGetQualityLevels()` returns `{1..n}`, with n = 9 when caps bit 6 of `[0xdd9060]` is set, else 6. [EXE 0x72cf90]
- `RenderSetCurQualityLevel(n)` sets level = ftol(n) < 7 ? 1 : 0; a change calls 0x66c930. [EXE 0x72d080, 0x46d120]
- `RenderGetCurQualityLevel()` returns 9 at level 0, else 1. [EXE 0x72d010]
- `RenderSetFeatureEnabled(name, on)` clears or sets a feature in the disable mask (+0x8). [EXE 0x72d0d0]
- `RenderSetScale(x)` stores x clamped to [0.1, 1] at +0x6c. [EXE 0x72d170]
- `RenderUseLightsRadiusForDistances`, `RenderSetIphoneEmulation` and `ResetShaderEmulation` do nothing. [EXE]
- The 11 render feature names, at `[0xdec370]+0x10` in index order, are normalmap, shadows, shadowshq, dof, glow, motionblur, brush, lowresalpha, lineardepth, shadowlineardepth and particlelineardepth. [EXE 0x46d32e–0x46d44a]
- `RenderSetFeatureEnabled` matches the name's Symbol against them; an unknown name only sets the ScriptError channel. [EXE 0x46d1e0]
- Caps bit 6 of `[0xdd9060]` is set with shader model 3 vertex and pixel shaders and at least four render targets. [EXE 0x47e3ce–0x47e3f1]
- `RenderSetCurQualityLevel` truncates its argument and picks level 1 below 7, else 0. [EXE 0x72d098–0x72d0ac]

### The state [EXE 0x46d2d0, 0x46d220, 0x46d570]

- The state is the global `[0xdec370]`, built by 0x46d2d0.
- +0x0 is the level-0 feature mask, +0x4 the level-1 mask, +0x8 the disabled features.
- +0x10 holds eleven feature Symbols: 0 normalmap, 1 shadows, 2 shadowshq, 3 dof, 4 glow, 5 motionblur, 6 brush, 7 lowresalpha, 8 lineardepth, 9 shadowlineardepth, 10 particlelineardepth.
- +0x68 is the level, read by 0x46d100. [EXE 0x46d100]
- +0x6c is the render scale.
- +0x70 + 4·platform holds the allowed levels per platform; PC is platform 2 with levels 0 and 1.
- The start level is the lowest allowed, so the level is 0 before Lua runs.
- The masks are built by 0x46d220: level 0 = 0xff (+0x100 lineardepth with caps bit 2), level 1 = 0x9f (+0x600 with caps bit 18, +0x40 brush with caps bit 17).
- A feature is on when its bit is in the current level's mask and not disabled (0x46d570).
- Under WARP (caps 0x1f3fc0) the masks are 0xff and 0x6df, so level 1 loses only motionblur and level 0 has no lineardepth.
  [ORACLE harness]

### Every reader of the level [EXE 0x46d100]

0x46d100 has 19 callers.

- **Depth of field constants:** level 0 sets sDofResolutionFraction 1, far fraction 0.5, far radius 4; other levels 0.5, 1, 2. [EXE 0x659c21]
- **Depth of field far pass pair:** effects 62/63 at level 0, 60/61 otherwise. [EXE 0x66e381]
- **Depth of field targets:** the render-target table 0x983230 sizes them (0x98456b) and is rebuilt on a level change. [EXE 0x98456b, 0x983230]
  - NewDofNearH, NearV, FarH1x and FarV1x are 1/2 × 1/2 at level 0; at level 1 they are 1/4 × 1/2, 1/4 × 1/4, 1/4 × 1/2 and 1/4 × 1/4.
  - FarH2x is 1/4 × 1/2 at level 0 and 1/4 × 1/4 at level 1; FarV2x is 1/4 × 1/4 at both; NewDepthOfFieldHalf is 1/2 at both.
  - With the half blur step on quarter-wide targets the blurs reach as far on screen as at level 0, at lower resolution: 2 back-buffer pixels per tap, the far 2× pass ±8 pixels at both levels.
  - The exe's render-target records (0xe1fd14…0xe1fe18) hold these sizes at Render Quality 7 and 6.
    [ORACLE harness]
  - The render-target records around the DOF targets start at 0xe1fbe0. [EXE 0xe1fbe0]
- **The post table and back buffer** (0x66c930(level)): level 0 builds the post chain on the RGBM back buffer RT2 (FX_CreateBufferRGBM after the scene), level 1 on RT1 directly. [EXE 0x66c930] [LOCAL fxpack]
  - `[0xe04bd4]` reads 2 at level 0 and 1 at level 1.
    [ORACLE harness]
  - Level-1 programs write linear depth into the colour target's alpha, and FX_PostColor and DOF prepare skip the RGBM decode.
- **The frame** (0x482ba0, `[ebp−0x2c3]` = level 0): only level 0 runs the G-buffer pass, the scene Glow pass after it, the deferred shadow occlusion passes (0x680fa0 with the occlusion target) and FX_OcclusionFilter (0x4857f3). [EXE 0x482ba0, 0x680fa0, 0x4857f3]
  - Level 1 draws the main passes, then shadows as their own pass over the frame (0x680fa0(…, 0, 0) after Main_PostShadows and again for alpha), a linear-depth pass when particle or shadow linear depth is on, and the Glow pass alone with a clear. [EXE 0x4859d0–0x4859f7]
  - Brush (feature 6 with the scene's brush keys) adds MESH_BRUSH to the main passes only at level 1. [EXE 0x4817a0]
- **Shadow maps** are 1024² at level 0 and 512² at level 1 for light types 3, 4 and 9. [EXE 0x681a96, 0x681dd6, 0x6812e7, 0x67f9f0]
  Projector lights take the level-0 flag too. [EXE 0x682ee0]
- **Final anti-aliasing** reads the level; see "Anti-aliasing" below. [EXE 0x66c8f0]
- **Shader programs** are keyed by (effect, features, level); 0x46dab0 masks the features per effect and level. [EXE 0x65eb40, 0x46dab0]
  - The S1 pack has both sets, 41,500 programs. [LOCAL fxpack census]
  - Mesh at level 1 has MESH_BRUSH where level 0 has VAR_SHADOW, since level-1 shadows come from the separate pass.
  - The level-1 programs differ for Mesh, Particle (soft depth), FX_PostColor, the glow chain, DirectionalLightShadow(_High), ProjectedTexture*, the outlines and DOF prepare (55/57), mostly by the LDR target, depth in alpha and simpler shadow filtering.
  - Render objects, particles and caches rebuild their programs when the level changes. [EXE 0x6a9830, 0x6ac8c1, 0x7f2110, 0x99df04]
- 0x66e05f and 0x980f44 read the level and drop it. [EXE 0x66e05f, 0x980f44]
- In the treehouse opening the two levels look alike at 1024×576 at a glance (lighting, fog, glow); per-frame differences are not measured.
  [ORACLE ep101 treehouse opening]

## Anti-aliasing [EXE] [LOCAL prop defaults]

- S1 renders its 3D frame deferred on D3D9, without multisampling. [EXE]
- `project_gamewindow.prop` carries `Fullscreen anti-aliasing quality` 0 and `FX anti-aliasing Type` 0. [LOCAL]

### The final pass is chosen from the prefs [EXE 0x66c8f0]

- 0x66c8f0 picks the frame's last post entry from two prefs keys.
- `FX anti-aliasing` (Symbol beed7749f979c4b9, default true in `project_gamewindow.prop`, the Graphics menu's aa toggle) is stored by the setter 0x47f600 in `[0xdd3d74]`. [EXE 0x47f600]
- `FX anti-aliasing Type` (Symbol e170e1f058d5223c, default 0) is stored by 0x47f610 in `[0xdd3d78]`. [EXE 0x47f610]
- On with type 0 at Render Quality level 0 → SMAA (post entry 0x11, effects 26–28 FX_SMAA_EdgeDetect, BlendWeight, Final).
- On otherwise → FXAA (0x12); off → a copy (0x13).
- The shipped PC game runs with `[0xdd3d74]` = 1 and type 0 at level 0, so it draws SMAA by default.
  [ORACLE harness]
- The scene key `FX anti-aliasing` (setter 0x4935d0; `module_scene.prop` false, true in a few UI key-art scenes such as `ui_keyArt`, `ui_diorama`, `ui_cubeStat`) is a different value from the prefs key. [EXE 0x4935d0] [LOCAL]
  It sets a scene's render record +0x25 (below); any other reader is untraced.
- S1's FXAA program is `ScreenSpaceFX/FullScreenFXAA.fx` (`FX_FXAA`). [LOCAL]
- A scene runs the final anti-aliasing when the next scene in draw order does not take it, so it runs once, after the last scene of the first unbroken run of scenes that take it; the scenes drawn after it (the UI) are not anti-aliased. [EXE 0x482dd3, 0x4854ac]

### SMAA as the exe sets it up [EXE]

- **Post entries:** the table at 0xe04bb0 has 0x90 bytes per entry, built by 0x66c930. [EXE 0xe04bb0, 0x66c930]
  - Entry fields: +0 effect, +4/+0x24 inputs (producer pass, RT id), +0x44 outputs, +0x54 depth target, +0x78..0x7a clear colour, depth and stencil. [INF]
  - Entry 15 FX_SMAA_EdgeDetect (effect 26) reads RT0, writes RT38 and clears all three.
  - Entry 16 FX_SMAA_BlendWeight (27) reads RT38, writes RT39 and clears colour.
  - Entry 17 FX_SMAA_Final (28) reads RT0 and RT39 and writes RT0. [EXE 0x66d0f1–0x66d1dd]
  - 0x66c8f0's 0x11 is entry 17; the executor pulls 16 and 15 in as the producers of its inputs.
  - Entry 18 is FXAA (effect 25), 19 the copy (effect 35).
- **Targets:** RT0 `eRenderTargetID_BackBuffer` (FX_PostColor's output, entry 0), RT38 `eRenderTargetID_SMAA_Edges` and RT39 `eRenderTargetID_SMAA_Blend`. [EXE 0xe1fe48, 0xe1fe74]
  - RT38 and RT39 are RGBA8 (usage 1) at the back buffer's size (records 0xe1fe48 and 0xe1fe74 in 0x983230).
  - `Gamma Correct` is off, so there are no sRGB reads or writes and SMAA works on the display bytes. [EXE 0x47d1e1, 0x67e0f8]
- **Place in the frame** (0x482ba0): after the scene's glow, DOF and FX_PostColor (0x66e040), as the frame's last post step. [EXE 0x485d9e, 0x485fd0, 0x66e040]
  - 0x485fd0 is the call for a scene without After Effects.
  - It runs once, after the last scene of the first unbroken run (in draw order) of scenes whose render record has +0x25 set. [EXE 0x48297e–0x4829a6]
  - +0x25 is set by a camera with After Effects Enabled, or by the scene key `FX anti-aliasing`.
  - A scene runs it when the next record's +0x25 is clear, so the UI scenes drawn after the 3D scene are not anti-aliased. [EXE 0x4854bc–0x4854d1]
- **Programs:** `ScreenSpaceFX/FullScreenSMAA.fx` with the defines SMAA_EDGE_DETECT, SMAA_BLEND_WEIGHT and SMAA_NEIGHBORHOOD_BLENDING, the same at both quality levels: ps 5544, 5546, 5548. [LOCAL shader bytecode]
  - The bytecode is SMAA 2.7, 1x, at the HIGH preset.
  - Colour edge detection (max of the RGB differences) with threshold 0.1 and local contrast adaptation 2, no predication.
  - 16 search steps (255-step loops bounded at ±32 pixels), 8 diagonal steps, corner rounding 25.
  - The area lookup is read as `.ra`, and the second diagonal's area is swapped (2.7's `.gr`).
  - The neighbourhood blend is 2.7's: one bilinear fetch toward the heaviest crossing line.
  - Stencil: the edge pass writes 1 where it does not discard, and the weight pass runs where it is 1. [INF]
- **Lookups:** `smaa_area_lookup.d3dtx` (160 × 560 DXT5, the A8L8 table with L in RGB, linear filter) and `smaa_search_lookup.d3dtx` (66 × 33 L8, point filter). [EXE 0x476350]
  They are loaded by 0x476350 and its search twin into `sSMAAAreaLookup` and `sSMAASearchLookup`.
- The exe's SMAA output is not that of standard SMAA 2.7 HIGH on the same input: of the pixels either changes by more than 4 levels, about 2/3 are changed by both, and the exe also smooths some low-contrast steps (a 0.06–0.09 difference) that threshold 0.1 skips.
  [ORACLE ep101 treehouse, TownFair, Nether frozen frames with the game's AA off and on]
  The cause is untraced. [INF]
- The frame renderer calls the final anti-aliasing entry at 0x482dd3, and the per-scene test that runs it after the first unbroken run of scenes with render record +0x25 spans 0x4854ac–0x485d9e. [EXE 0x482dd3, 0x4854ac, 0x485d9e]
- The three SMAA post entries 15–17 are set up over 0x66d0f1–0x66d1bd, after FX_PostColor and last in the frame. [EXE 0x66d0f1, 0x66d1bd]
- The full-size RGBA8 targets RT38 and RT39 are made at 0x984a0c and 0x984ab2 in 0x983230. [EXE 0x984a0c, 0x984ab2, 0x983230]

## Glow [EXE] [FOOTAGE ep101 treehouse]

- On PC at level 0 the chain runs every frame the scene has `After Effects Enabled` (treehouse: true); `FX Bloom Intensity` 0 does not turn it off. [EXE]
- With the scene's `After Effects Enabled` false there is neither glow nor FX_PostColor.
  [ORACLE ep104 env_witherstormInterior_cs_jesseKillsWitherStorm_1]

### Mask [EXE]

- The G-buffer writes alpha 0, then the glow meshes write g = mGlowIntensity × vertex alpha with MAX blending over LESSEQUAL depth, alpha only.
- The glow items are drawn over the frame's depth prepass (the G-buffer's depth) without depth write; every other pixel stays 0.
- Where a glow set and a non-glow set of one mesh share a depth, the glow wins.
  [ORACLE EllieWitherstorm glowstone lamps]
- SceneGlow's emissive variants (ps 3949–3951, dp3 swizzles `.xxxx`/`.yyyy`) write g = mGlowIntensity × vertex alpha + emissive.r · sMaterialEmissiveIntensity/2, where vertex alpha scales only the constant. [LOCAL shader pack]
  The result is × ⌈sat(diffuse.a − 0.5)⌉ for alpha test, or × diffuse.a for variable alpha.
- That the Glow pass (0x4824b0 → 0x4820e0) submits glow-0 emissive materials is inferred from those variants and the footage, where the treehouse torch heads (`obj_torchA_glows`) glow white with a warm halo. [EXE 0x4824b0, 0x4820e0] [INF]
- In the treehouse the only constant-glow material is the sun (0.25). [LOCAL]
- SceneGlow's mask draws blend with D3DBLENDOP_MAX, set up over 0x987920–0x987bd7. [EXE 0x987920, 0x987bd7]
- The mask is the alpha of the depth prepass's target, written after the prepass's opaque draws; GlowPrepare reads it as its G.
  In Town Fair Hall's `cs_kickedOut_1` frame the spotlight cone (`obj_spotlightCone`, 16 vertices, 6 triangles) draws there with CULL_NONE, Z test on, Z write off, colour mask alpha only, SRC ONE, DEST ONE, BLENDOP MAX, and a = c7.x × (c9.z × the vertex colour's alpha) × texture alpha with c9.z 0.3, the cone's vertex alpha, so where its front and back faces both pass the mask holds 0.3, not their sum.
  [ORACLE ep101 adv_townFairHall cs_kickedOut_1 14.83 s apitrace, `$MCSM_DATA/evidence/s1open3/hall/`]
- That cone's glow is most of the hall's back wall: with the mask at 0.3 the wall's glow adds about half its lightmapped colour, at 0.51 it adds about twice.
  [ORACLE ep101 adv_townFairHall cs_kickedOut_1] [LOCAL plan replay]

### Chain [EXE]

- E encodes RGBM: a = ⌈255·sat(max(v, 1e-6))⌉/255, stored as (v/a, a) in RGBA8; D decodes D(t) = (rgb·a·4)².
- CreateBufferRGBM writes T2 = E(√C·0.25).
- GlowPrepare writes L1 = E(c·m·0.5) at W/2, with m = max(sat(lum − FX Bloom Threshold)·FX Bloom Intensity, G).
- Three separable 5-tap blurs of the raw RGBM channels (weights 1/16, 1/4, 3/8 at ±1.5/±3.5 destination texels, RGBA16F) run at W/4, W/8 and W/16.
- The combine is out = sat(D(q8(E(√(D(T2) + Σ 2·Lk.rgb·Lk.a)·0.25)))), in display space before PostColor and AA.
- The chain works on the unclamped colour and hands FX_PostColor the unclamped combine.
  [ORACLE ep104 env_witherstormInterior_cs_jesseKillsWitherStorm_1]
  - The bloom term m = sat(lum − threshold)·intensity runs on C up to 16 (the RGBA16F back buffer, before any clamp).
  - The combine stays unclamped in its RGBM target, and FX_PostColor's vignette scales that unclamped colour before saturating.
  - In that chore the scene keys `FX Bloom Intensity` 0.5 and `FX Bloom Threshold` 1 → 0.53 → 0.76 over the command-block flash (`fx_camFlashHitCube`, one additive camera-filling sprite, Global Alpha 0.767 from 1.136 s), and with the chain on the far region saturates with sharp rib edges.
- Near the threshold the bloom amplifies small brightness changes: in that flash lum sits just over a threshold rising 0.65 → 0.77, so a flash particle 4 % brighter reads up to 33 levels brighter after the chain.
  [ORACLE ep104 env_witherstormInterior_cs_jesseKillsWitherStorm_1 with After Effects on and off]
  How the exe draws that particle (its age at the fill) is in [particles](particles.md).
- The footage halo of the treehouse torch is about 1.5–2× narrower and weaker than the chain gives at 1080p, most likely from the capture resolution. [FOOTAGE ep101 treehouse] [INF]

## Toon outline [EXE] [FOOTAGE ep101]

- The outline is an inverted hull per triangle set with bits 20+21 (SceneToonOutline2, effect 11), drawn when `Render Color Write` and `Render Toon Outline` hold.
- COLOR1.x = 1.0: the engine binds a default COLOR1 stream of 1.0f to every mesh without slot 6. [EXE 0x475527]
- The CPU uploads mToonOutlineSize × 0.5. [EXE 0x6a2b08]
- VS 4002 pushes each vertex in NDC along the projected toon normal by (k/(0.606693·aspect·dc), k/(0.606693·dc)), with k = size·0.5·0.05 and dc = clamp(view depth, MinZ 2, MaxZ 5), and back by |P22·n.z|·0.001.
- At 1080p a size-0.8 band is 8.90 px at d ≤ 2 and 3.56 px beyond 5. [FOOTAGE 3.32–3.38 px]
- Colour = `Toon Outline Color` when `Override Toon Outline Color`, else mToonOutlineColor; VAR_SHADOW lerps toward the invert colour, then fog, × exposure.
- Single-sided sets cull front faces; 0x10 sets cull nothing.
- `skM0_creeper.prop` sets `Render Toon Outline` false, so the treehouse's creepers draw no outline. [LOCAL]
- The draw builder fills BufferOutline with the silhouette colour, its invert colour and (MinZ, MaxZ, size·0.5). [EXE 0x6a2a6f]

### Blended sets [EXE]

- A blended set's hull draws under the set: in Main_Alpha the hulls draw before their sets.
  [ORACLE ep108 cs_slimeTNTTrap_1]
  - The Ep108 arena walls' `obj_wallSlimeBlocks` is a translucent outer cube with a grey 0.5 toon outline over an opaque inner cube.
  - With `Override Toon Outline Color` red the whole cube turns orange, red at the rim, and the inner cube stays green.
- A blended set's hull is translucent: its alpha is the set's diffuse alpha.
  [ORACLE ep108 cs_slimeTNTTrap_1 frame trace at 2.133 s]
  - The outline program takes the set's feature mask, so a VAR_ALPHA set's hull has VAR_ALPHA too.
  - In the traced frame the slime wall's two hulls draw first in Main_Alpha (draws 303–304: front faces culled, SRCALPHA/INVSRCALPHA, COLORWRITEENABLE 7, no depth write), then the inner cubes (305–306, blending off), then the outer cubes (307–308, SRCALPHA/INVSRCALPHA).
  - The hull's ps is `oC0.w = tex(s0).a × v1.x; oC0.rgb = max(c27 × c26.z, 0)` (silhouette colour × exposure), with s0 the outer set's own diffuse (`obj_blockSlimeB`, alpha 145–172, POINT/POINT/POINT, WRAP).
  - Its vs computes `o1.x = c14.z × COLOR0.w` (c14 = (1, 1, 1, 0), the mesh draw's c22: sVertexAlpha) and `o0 = uv·c12 + c13`, the mesh's texture matrix (its c25/c26).
  - The slime hull is so about 63 % grey, and what lies behind the cube (Mevia's face) shows through it, tinted, while the outer slime blends over.
- Outlined sets with alpha mode 1: Ep101 `obj_blockSlime` and `obj_glassCubeChickenBoothE` (glass alpha 80/255, so the band stays strong only at the rim texels), the Ep102–104 piston cannon, cowapult and Wither launcher blocks, Ep108 `obj_wallSlimeBlocks`. [LOCAL]

## FX Color [EXE] [LOCAL research/2026-10-14/postfx/postfx_ref.py]

- FX Color is not a post pass: it is the mesh variant VAR_COLOR_CORRECTION (feature 54), drawn in the scene's meshes, outlines and particles.
- Scene keys `FX Color Enabled`, `FX Color Tint` and `FX Color Opacity` sit at +0x17d, +0x180 and +0x190 (`module_scene.prop`: false, (1, 0, 0, 1), 0.5). [EXE]
- A camera that becomes the scene's camera pushes its own `FX Color *` keys into an override slot (+0x194, +0x198, +0x1a8). [EXE 0x5f3990]
- The effect is on when the scene's or the override's key is on, and an enabled override supplies tint and opacity. [EXE 0x493be0, 0x493c00, 0x493c20]
- sColorPlaneColor (BufferScene[0]) = (tint.rgb, opacity) when on, else 0, and the render view sets variant bit 0x80. [EXE 0x97ece0, 0x65ab82–0x65abba]
- An agent's `Render FX Color Enabled` (default true) masks the variant off its draws. [EXE 0x6abf40, 0x6ac01f]
- The mesh PS (ps 22, 30, 918) applies, after fog and before exposure, `c += (1 − w)·plane.a·(lum(c)·plane.rgb − c)` with lum = (0.3, 0.59, 0.11) and no clamp.
  - w is the light term's alpha: Σ slot `diff·att²·sLightColorCorrection` (lane = Light Color Correction × fade × Light Intensity Diffuse, zero with the colour), plus SH9(N).w of the folded lights' Light Color Correction (the SH accumulator is RGBA) and the nearest local ambient's, plus sMaterialAmbientColor.w = the agent's `Render Color Correction` (+0x388).
  - The scene Ambient Color adds no alpha (zeroed at 0x69d4c2); vertex colour adds rgb only. [EXE 0x69d4c2]
  - So lights with Light Color Correction ≥ 1 (wilderness moon 1.25, fire 1.0) keep their pixels out of the night tint.
- Outline PS 4005/4007 apply the same pull without the (1 − w) factor, after fog.
- Particles (effect 1) have the variant too; their alpha source is untraced. [INF]
- sLightColorCorrection is the 4th component of each slot's colour vector, written by the BufferLights fill. [EXE 0x98125f, 0x9812ba, 0x981572]
- The draw builder writes sMaterialAmbientColor.w = Render Color Correction (+0x388) plus the material ambient's w (0): the FX Color exemption that adds to the light term's alpha. [EXE 0x6a2281, 0x6a2300, 0x6a25fd]
- The scene's FX Color setters are 0x4961c0 (Enabled, +0x17d), 0x496210 (Tint, +0x180) and 0x4962b0 (Opacity, +0x190); the camera's push into the override slot (+0x194, +0x198, +0x1a8) goes 0x5f3990 → 0x496310 / 0x496360 / 0x496400. [EXE 0x4961c0, 0x496210, 0x4962b0, 0x5f3990, 0x496310, 0x496360, 0x496400]
- The render view copies sColorPlaneColor without a gamma conversion, since "Gamma Correct" is off. [EXE 0x65ac98]
- The agent setters are 0x69b3e0 (`Render FX Color Enabled`, +0x430) and 0x69b720 (`Render Color Correction`, +0x388). [EXE 0x69b3e0, 0x69b720]

## FX_PostColor [EXE] [LOCAL research/2026-10-14/postfx/postfx_ref.py]

- FX_PostColor (effect 22, post pass 0, RT2 → RT0) runs after the glow combine and before AA, only with `After Effects Enabled`. [EXE 0x4854ee]
- Its features come from 0x66e040 (feature table 0xdeda78). [EXE 0x66e040, 0xdeda78]
  - POST_TONEMAP with Tonemap Enabled, plus POST_TONEMAP_FILMIC if Type = 2, else plus POST_TONEMAP_INTENSITY if Intensity > 0.01.
  - POST_TONEMAP_RGB with RGB Enabled.
  - POST_LEVELS with Levels Enabled when not white 1, black 0 and intensity 1.
  - POST_VIGNETTE_TINT with Vignette Tint Enabled.
  - Camera radial blur and DOF variants.
- The combined shader (ps 4149) runs decode RGBM → RGB filmic → luminance tonemap → vignette → levels, and the RGBA8 target saturates.
- In Ep101 every 3D scene has After Effects on, and the treehouse selects no feature. [LOCAL research/2026-10-14/postfx/census.py]
- FX_PostColor's BufferPost constants are filled from the scene's keys (0x97dac0) and the pass is issued at 0x66e3fd, with its features from 0x66e040. [EXE 0x97dac0, 0x66e3fd, 0x66e040]
- POST_LEVELS is selected only off the identity. [EXE 0x66e0f8, 0x66e13b]

### RGB filmic [EXE 0x97de03, 0x9f2880, 0x493ea0]

- Per channel (ps 4088): x = min(Tonemap White Point, c), then `(x·c0 + c1)/max(x·c2 + c3, 1e-4)`, with the toe coefficients below the pivot and the shoulder ones from it.
- sTonemapRGBWhitePoint is the luminance tonemap's white point. [EXE 0x97de03]
- The coefficients (0x9f2880) come from black b ≥ 0, pivot p = max(pivot, b + 0.001), white w = max(white, p + 0.001), t = min(max(1 − Toe Intensity, 0), 0.99), s = min(max(Shoulder Intensity, 0), 0.99), and the sign, stored as `x < 0` (0x493ea0).
- Sign +: k = (p−b)(1−t)/((w−p)(1−s) + (p−b)(1−t)), toe ((1−t)k, −kb(1−t), −t, p − (1−t)b), shoulder (ks + 1 − k, kw(1−s) − p, s, (1−s)w − p).
- Sign −: k = (p−b)(1−s)/((w−p)(1−t) + (p−b)(1−s)), toe (k, −kb, t, (1−t)p − b), shoulder ((1−k)(1−s) − ks, kw − p(1−s), −s, w − (1−s)p).
- Each curve is 0 at b, k at p and 1 at w.
- 0x9f2880 computes the sign + coefficients at 0x9f2952–0x9f2a1c and the sign − ones at 0x9f2a21–0x9f2ade. [EXE 0x9f2952, 0x9f2a1c, 0x9f2a21, 0x9f2ade]
- sTonemapRGBWhitePoint is copied from the luminance tonemap's White Point at 0x97de03–0x97de21. [EXE 0x97de03, 0x97de21]

### Filmic tonemap (Type 2) [EXE 0x97dca3, 0x9f2880] [LOCAL shader pack]

- POST_TONEMAP_FILMIC uses ps 4084, with RGB ps 4100, with vignette ps 4136.
- One filmic curve (0x9f2880, the RGB curves' maths) is built by 0x97dca3 from the post struct +0x18: Black, White, Filmic Pivot, Shoulder Intensity, Toe Intensity, Sign.
- The keys are `FX Tonemap Black Point`, `White Point`, `Filmic Pivot`, `Filmic Shoulder Intensity`, `Filmic Toe Intensity` and `Filmic Sign`, with module defaults 0, 1, 0.1, 0, 1, +1.
- It runs on each channel: x = min(White, c) (c37.w), `(x·c0 + c1)/max(x·c2 + c3, 1e-4)`, with BufferPost c5 = toe, c6 = shoulder − toe and the cutoff c9.x.
- It replaces the linear and intensity luminance tonemap and runs after the RGB curves; the vignette's lum is taken before it.
- A second call (+0x30, the `Far` keys) fills c7/c8/c9.y for the DOF variant.
- The Ep106 swamp's post pass has c5 (0.1814815, 0, −0.3, 0.2), c6 (0.6888889, −0.07037039, 0.8, 0.1), c9.x 0.2 and c37.w 1: the curve of Pivot 0.2, Shoulder 0.5, Toe 0.7.
  [ORACLE ep106 adv_creepyMansionSwampTile frame trace]
- Type 2 scenes: Ep106 adv_creepyMansionSwampTile, Ep103 adv_theEndMansion and its Ep104 copy adv_previouslyOnTheEndMansion. [LOCAL]
- TheEndMansion's chores key the Black and White Points; cs_intoTheLight_1 leaves Black at 0.05, which the exe keeps after the chore ends.
  [ORACLE ep103 cs_intoTheLight_1]

### Luminance tonemap, vignette and levels [EXE 0x97db3c]

- sTonemapParams: Intensity I = max(key, 0), White W = max(key, 1e-6), Black B = max(key, 0). [EXE 0x97db3c]
- With POST_TONEMAP_INTENSITY the tonemap is `(c·x + y)/(lum + 1/I)` with x = (1/I + W)/(W − B), y = −B(1/I + W)/(W − B), lum taken after the RGB curve; otherwise `(c − B)/(W − B)`.
- Vignette (ps 4124): q = uv·2 − 1, `v = (Center + max(Corners − Center, 0)·sat((½|q|²)^Falloff))·Tint.a`, `c += v·(Tint.rgb·lum − c)`, with lum from before the luminance tonemap.
  A negative Center brightens the middle.
- Levels (ps 4073): `sat(c/(W − B) − B/(W − B))^(1/max(Intensity, 0.01))`.
- sTonemapParams (BufferPost[16]) is written at 0x97db3c–0x97dc02. [EXE 0x97db3c, 0x97dc02]
- sVignetteStart = Center, sVignetteRange = max(Corners − Center, 0) and the falloff are written at 0x97e41c–0x97e44c. [EXE 0x97e41c, 0x97e44c]
- The Levels keys' setters (0x493610, 0x493620, 0x493640, 0x5f3240) store plainly; the Tonemap setters clamp Intensity ≥ 0 (0x493c70), White Point ≥ 1e-6 (0x493ca0) and Black Point ≥ 0 (0x493ce0). [EXE 0x493610, 0x493620, 0x493640, 0x5f3240, 0x493c70, 0x493ca0, 0x493ce0]

## Depth of field [EXE 0x659a28–0x659e84, 0x66e040, 0x97e23e–0x97e416] [LOCAL t3fxpack effects 55–63, ps 4593]

### Which DOF [EXE 0x66e1ff, 0x66e29e]

- Project.lua sets the preference `Use Legacy DOF` false, so 0x66e040 takes the new path (`[0xd89592]` = 0, 0x66e1ff → 0x66e29e). [LOCAL Project.lua] [EXE 0x66e040]
- The render feature dof (index 3, 0x46d570(3)) is on at PC quality 0, and the whole post step needs `After Effects Enabled`. [EXE 0x46d570, 0x4854ee]
- With neither the camera's nor the scene's DOF on, 0x66e176–0x66e1df skips the DOF passes. [EXE 0x66e176, 0x66e1df]

### Keys [EXE 0x5fa77a–0x5faaf8, 0x5fb65e–0x5fb7dc, 0x493fa0–0x494180]

- Camera keys are registered at 0x5fa77a–0x5faaf8 with defaults at 0x5fb65e–0x5fb7dc.

| camera key | offset | default |
|---|---|---|
| `Depth Of Field Enabled` | +0x228 | false |
| `Depth of Field - Near` | +0x208 | 2 |
| `Depth of Field - Far` | +0x20c | 4 |
| `Depth of Field Fall Off - Near` | +0x210 | 1 |
| `Depth of Field Fall Off - Far` | +0x214 | 4 |
| `Depth of Field Max - Near` | +0x218 | 1 |
| `Depth of Field Max - Far` | +0x21c | 1 |
| `Depth Of Field Debug` | +0x220 | 0 |
| `Depth Of Field Coverage Boost` | +0x224 | 1.5 |

- `Depth Of Field Type` (1) and `Depth Of Field Blur Strength` (1) are registered, but the new path reads neither.
- Scene keys (setters 0x493fa0–0x494180): `FX DOF Enabled` +0x2e0, `FX DOF FOV Adjust Enabled` +0x2e1, `FX DOF Auto Focus Enabled` +0x2e2, `FX DOF Near` +0x2e4, `Near Falloff` +0x2e8, `Far` +0x2ec, `Far Falloff` +0x2f0, `Near Max` +0x2f4, `Far Max` +0x2f8, `Debug` +0x2fc, `Coverage Boost` +0x300, `Vignette Max` +0x304.
- The camera's DOF key callbacks are 0x5f3b50..0x5f3c40, registered from 0x5fa7ee on. [EXE 0x5f3b50, 0x5f3c40, 0x5fa7ee]

### Who sets the camera keys [LOCAL]

- S1's own Lua sets them.
- Camera.lua turns `Depth Of Field Enabled` on for every camera that inherits cam_lensKit in a scene whose agent inherits `scene`, unless the scene record has the key local.
- CameraLens.lua derives `Depth Of Field - Near/Far` from the lens (focal length, aperture, circle of confusion 1.9e-5, hyperfocal distance) and `Lens - Focus Distance`.
- It takes the fall-offs and maxima from the lens's `DOF Settings Min/Max Zoom` sets, interpolated by the focus distance.
- AutoFocuser.lua racks the focus onto the shot's subjects.
- lens_default's min-zoom settings have every Blur Max at 0, so a camera on the default lens gets no blur; chores key `Lens - Current Lens` (lens_70mm, lens_85mm, …) per shot.
- The camera keys these scripts compute equal the exe's to every printed digit, read by a breakpoint at 0x659a68 dumping camera +0x208..+0x224 at frozen frames; the clip planes there are 0.25 / 1200.
  [ORACLE ep102 cs_ghastEscape_1]
- The debug-menu button for the Axel branch of that scene plays the Olivia branch; the chore and its camera are shared.
  [ORACLE ep102 NetherTransition debug menu]
- Through the treehouse opening (the pre-rack, the rack to the no-subject focus, cam_olivia_OTS) the exe's camera keys equal the scripts' values, and the rack starts 3.6 s before the OTS cut.
  [ORACLE ep101 treehouse opening]
- Chores can also key the camera's DOF directly: `env_theNetherTransition_cs_axelArrival_1` keys from its 4.769 s cut Near 25, Far 0 → 108.3 over 4.769–5.85 s, Max Near 0.083 → 1 over 4.769–6.132 s, Max Far 0.433, auto focus off, so the shot starts with a far plane at about 14 units (the ghast blurred) and racks to the foreground. [LOCAL]
  [ORACLE ep102 env_theNetherTransition_cs_axelArrival_1]

### The view's block [EXE 0x659a28, 0x5f3af0, 0x97e2af, 0x97e327]

- 0x659a28 takes the camera's eight values when its DOF is on (getter 0x5f3af0), else the scene's when `FX DOF Enabled`, else no DOF.
- Clamps: fall-offs ≥ 0.01, maxima in [0, 1], coverage ≥ 0; a far plane ≤ 0 becomes the far clip (+0x178).
- With m = max(back-buffer width, height) and f = 5/m:
  - sDofNearBlurryPlaneZ = −(near − nearFalloff), NearSharp = −near, FarSharp = −far, FarBlurry = −(far + farFalloff), in camera-space z (negative in front);
  - sDofNearScale = f/nearFalloff·0.2m (= 1/nearFalloff), FarScale = 1/farFalloff;
  - sDofNearBlurRadiusPixels = m·f = 5 (0 when < 2), Inv = 1/5, sDofMaxCocRadiusPixels = 5, sDofFarRadiusRescale = f/max(f, 1e-4) = 1;
  - at quality 0 (0x46d100 = 0): sDofResolutionFraction 1, sDofFarResolutionFraction 0.5, far radius 4.
- sGaussianWeights[i] = exp(−i²/18)/√(18π) for i = 0..5, and sDofFarGaussianWeights the same for i = 0..4 (0x97e2af, 0x97e327).
- VignetteMax always comes from the scene (+0x304).
- `FX DOF Vignette Max` is always read from the scene, whichever DOF keys apply. [EXE 0x659e74]
- The clamps are at 0x659af9–0x659bfd and the radii from the back buffer's larger side at 0x659c70–0x659e04; sDofResolutionFraction 1 at quality 0 is stored at 0x659c2a. [EXE 0x659af9, 0x659bfd, 0x659c70, 0x659e04, 0x659c2a]
- The back buffer's width and height the block reads come from 0x4897b0. [EXE 0x4897b0]
- sGaussianWeights is filled at 0x97e2af–0x97e301 (n = MaxCoc) and sDofFarGaussianWeights at 0x97e327 (n = 4). [EXE 0x97e2af, 0x97e301, 0x97e327]
- The DOF post step draws from the view's block, which holds the render camera's DOF keys when its DOF is on and the scene's FX DOF keys otherwise. [EXE 0x66e176, 0x659a28]

### Passes [EXE 0x66e29e, 0x66e367]

- 0x66e29e uses post-table entries 39–47 and render targets 29–36, all RGBA8.
- Pass 39 FX_NewDepthOfFieldPrepare (RT2 → RT29) runs when caps bit 15 is set, else pass 40 PrepareAndMerge, which adds RT8 AlphaMeshLinearDepth: depth = lerp(opaque, alpha-mesh depth r + g/255, a²(3 − 2a)).
- Under WARP the caps word is 0x1f3fc0 (bit 15 clear), so the exe runs PrepareAndMerge.
  [ORACLE harness]
- Then 41 PrepareHalf (RT29 → RT30 at 1/2, one bilinear tap), 42 BlurH (→ RT31 near, RT33 far) and 43 BlurV (→ RT32, RT34).
- When `Max - Far` > 0.5 (0x66e367), 46/47 run the far 2×4 blur (RT35 at 1/4×1/2, RT36 at 1/4).
- FX_PostColor then gets POST_NEW_DEPTH_OF_FIELD; all of it runs after the glow combine and before FX_PostColor's colour features.
- The post passes 0x66e040 runs before FX_PostColor span 0x66e29e–0x66e3e9. [EXE 0x66e040, 0x66e29e, 0x66e3e9]
- The post table runs the glow combine (0x66dfc0) before the DOF and FX_PostColor step (0x66e040), so the depth of field works on the glow-combined image. [EXE 0x66dfc0, 0x66e040]

### The depth it reads is opaque-only

- The frame draws its depth-only prepass (draws 0–114, colour writes off) into the INTZ depth texture, converts it at once into the linear-depth target (draw 115, one full-screen quad reading the depth texture), and only then draws the shadows, the main colour pass and Main_Alpha.
  [ORACLE ep101 treehouse frame trace]
- PrepareAndMerge (draw 282) samples that linear depth, the scene colour and the AlphaMeshLinearDepth target, which no draw of the frame renders into.
- So nothing drawn on the alpha path reaches the DOF's depth: neither Render 3D Alpha's depth pre-draw nor a Depth Write Alpha set.
- The in-world QTE arrow (`ui_action_arrowCurved.prop`, Render 3D Alpha) at Jesse's distance is blurred like the far forest behind it while Jesse stays sharp.
  [ORACLE ep106 env_creepyMansionExterior_cs_Enter_2]
- Under WARP (no INTZ) the G-buffer pass writes the linear depth itself, also before any alpha draw.
  [ORACLE harness]

### Shaders [LOCAL t3fxpack]

- **Prepare** (ps 5639): colour = the decoded back buffer; z = linear depth·sZRange + sZNearClip.
  - near = z ≥ near ? 0 : (min(NearBlurry, −z) − NearSharp)·NearScale.
  - far = (max(−z, FarBlurry) − FarSharp)·FarScale.
  - coc = (far − z ≥ 0) ? near : far, in [−1, 1]; alpha = coc·0.5 + 0.5.
- **Blurs:** effects 58/59 at 1/2 use 11 taps at ±5 target texels × ResolutionFraction; 62/63 use 9 taps at ±4 × FarResolutionFraction of the 1/4-wide target.
  - A tap's a = A.a·2 − 1.
  - Near H: Σ w·(A.rgb·α, α)/Σw with α = sat(4·a·MaxCoc·InvNear); near V: Σ w·N/Σw.
  - Far (both passes and 62/63): c = (0.25 − a·MaxCoc ≥ 0) ? w : 0, s = sat(4·b·MaxCoc) with b the centre's coc, k = s + (1 − s)·c, out = (Σ k·A.rgb/Σ k, centre alpha).
- **Composite** (ps 4593, the DOF part of FX_PostColor):
  - r = RT29.a·2 − 1; x = clamp(2·r·(r ≥ 0 ? 1 : FarRadiusRescale), −1, 1), where the shader's dp2add doubles r; x > 0.1 → min(1.5x, 1).
  - far = lerp(RT34, RT36, FarMax > 0.5 ? 2(FarMax − 0.5) : 0); c = lerp(C, far, 2·min(FarMax, 0.5)·|x|).
  - α = sat(N.a·CoverageBoost); c = c(1 − α) + N.rgb·(N.a ≥ 0.001 ? 1/N.a : 1000)·α; c += (1 − NearMax)·α·(C − c).
- The blur radius is in back-buffer pixels (5 half-size texels), so it is the same pixel size at every resolution and a 1080p frame blurs half as much of the picture as a 576p one.

### Quality levels [EXE 0x659c21, 0x66e381]

- At quality 0 (PC at its top Render Quality): sDofResolutionFraction 1, sDofFarResolutionFraction 0.5, far radius 4 and the 2×4 far blur (effects 62/63).
- Any other level halves the blur step (0.5) and uses FarResolutionFraction 1, radius 2 and the 2×2 far blur (effects 60/61, 5 taps).
- At level 1 the blur targets are also a quarter wide (see "Render Quality"), so the blur reaches as far as at level 0.
- At level 0 the exe's treehouse frames at 1024×576 carry the same background blur as the traced passes give.
  [ORACLE ep101 treehouse opening]
- Public 1080p footage of the opening blurs less than level 0 gives; Render Quality does not explain it, and the cause is open. [FOOTAGE ep101 treehouse] [INF]
- On a quality change (0x66c930 → 0x983230) the DOF blur targets' width goes from 1/2 to 1/4 at the lower level: the 0.25 from 0x983d97 replaces the 0.5 at 0x98456b; the render target record table at 0xe1fce8 holds the sizes at both levels. [EXE 0x66c930, 0x983230, 0x983d97, 0x98456b, 0xe1fce8] [ORACLE harness, both levels]

## Render area [EXE 0x489720, 0x489a90, 0x489ac0, 0x72d280, 0x72d3f0, 0x72d2d0, 0x72d340, 0x72d3b0, 0x74fa30]

- **Device:** the window's back buffer, created from the prefs' `Window Size` (windowed) or `Fullscreen Size` (`[0xd8959c]`, `[0xd895a4]`), so the prefs and the window always agree. [EXE 0x47dbf7]
  `RenderGetDeviceResolution` returns it.
- **Windowed:** the prefs' bool `Windowed` picks between the two sizes, `Window Size` when true and `Fullscreen Size` when false. [LOCAL S1 and S2 AspectRatio.lua, Menu_Options.lua]
  - S2's `project_gamewindow.prop` sets `Windowed` to true and both sizes to 1024 × 768. S1's has both sizes and no `Windowed`. [LOCAL]
  - Both seasons' Options add the toggle `windowed` on a PC or a Mac: `Menu_Add(ListToggle, "windowed", "label_windowed", "Windowed", "inverted", nil, "tooltip_fullScreen")`, which shows the pref inverted as a fullscreen switch. S2 has it on its Audio/Display page after Subtitle Size, S1 on its Graphics page. [LOCAL S1 and S2 Menu_Options.lua]
  - A Resolution slider follows the toggle except on Windows 10's store build (`IsPlatformWin10`). It lists `RenderGetDisplayResolutions` from 800 × 600 up and sets both `Window Size` and `Fullscreen Size` to the chosen size. [LOCAL S1 and S2 Menu_Options.lua]
  - S2's `Options_ExitSettings` asks for a confirmation only when `Window Size` changed. A change of `Windowed` needs none. [LOCAL S2 Menu_Options.lua]
  - Key callbacks on `Windowed` and both sizes refresh the Options page while it shows. AspectRatio.lua's callback on the same keys sets the aspect from the size that `Windowed` picks, outside an episode only. [LOCAL S1 and S2 AspectRatio.lua, Menu_Options.lua]
  - The way the exe applies a change of `Windowed` to its window is not traced. [INF]
- **Screen** (`[0xdd3d58]`, `[0xdd3d5c]`) is set at each device reset. [EXE 0x489720]
  - With the force flag (`[0xdd3d8c]`) and a device aspect 0.01 or more off the render aspect (`[0xdd90b8]`), it is the largest centred area of that aspect, in float32.
  - On a wider device the width is trunc(h·a) (pillarbox); on a narrower one the height is trunc(w/a) (letterbox).
  - Otherwise it is the whole device.
  - The 3D and UI scenes draw on it; `RenderGetScreenResolution` and `GetDeviceDimensions` return it, and `RenderGetAspectRatio` is its width / height.
- `RenderForce_16_by_9_AspectRatio` ignores its argument and sets force on with aspect 16/9; Project.lua calls it.
- `RenderSetAspectRatio(a)` sets the aspect; a change marks the device for a reset.
- EpisodeSystem.lua sets 1.7777778, so episodes keep 16:9. [LOCAL]
- Menu_Main_Start, Menu_EndEpisode and AspectRatio.lua's prefs callback (outside episodes) set the window's aspect from the prefs, so the menus fill the window. [LOCAL]
- The UI's aspect-ratio chores (`ui_aspectRatio.prop`) take RenderGetAspectRatio clamped to 4:3–16:9, so a 21:9 menu lays out as 16:9 in the middle. [LOCAL]
- The exe reads (screen / device / aspect):
  [ORACLE main menu and ep101 at three window sizes]

| window | menu | episode |
|---|---|---|
| 1024×768 | 1024×768 / 1024×768 / 1.3333 | 1024×576 / 1024×768 / 1.7778 |
| 1280×800 | 1280×800 / 1280×800 / 1.6 | 1280×720 / 1280×800 / 1.7778 |
| 2560×1080 | 2560×1080 / 2560×1080 / 2.3704 | 1920×1080 / 2560×1080 / 1.7778 |

- The 21:9 menu shows a darker band at its left edge in the exe.
  [ORACLE main menu at 2560×1080]
- `RenderGetDeviceResolution` returns the device size (`[0xdd3d60]`) as an `{x, y}` table. [EXE 0x511bc0]
- `DeviceToViewport(v)` maps window-normalised to render-area-normalised coordinates: p = trunc(window size · v), minus the render area's offset (device − screen) / 2, over the render area's size; z is 0. [EXE 0x74f5a0, 0x654b10, 0x489820, 0x4897b0]
- `RenderGetScreenResolution` and `GetDeviceDimensions` read the screen through 0x4897b0; `RenderGetAspectRatio` divides width by height in x87 (0x489ae0) before the Lua float. [EXE 0x4897b0, 0x489ae0]
- `RenderForce_16_by_9_AspectRatio` sets the screen's aspect from the float32 16:9 constant at [0xc33bb0]. [EXE 0x72d280, 0xc33bb0]
- The device size is kept at `[0xdd3d60]`; the render aspect starts at 16:9, the float constant at 0xc0b100. [EXE 0xdd3d60, 0xc0b100]
- The screen's offset in the device is centred: (device − screen) / 2 in integers. [EXE 0x489820]
