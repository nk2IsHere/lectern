# Shadows: shadow maps, cascades, occlusion and projector lights

This file covers how S1's GameApp.exe draws shadows: type-3 per-caster shadow maps, type-9 cascades, the screen-space occlusion buffer and its filter, the apply's screen tiles, view culling, and the projector lights (types 5 and 6).
How lights and receivers are otherwise shaded is in [shading](shading.md).

## Type 3 "Directional shadows": one map per caster [EXE] [LOCAL pixel and integration tests]

- A type-3 light draws one 1024² orthographic map per Cast-Shadow agent that passes the cast-group test.
- The map is fitted to the caster's box.
  - A skinned agent's box is every bone-palette sphere that has vertices (hidden meshes included), through its bone's agent-root skinning matrix.
  - A rigid agent's box is the stored D3DMesh mBoundingBox.
  - The corners go through the agent transform with its render scale (Render Axis × Global Scale, which also scales the agent's meshes in the main pass): world = T + R·(scale ⊙ c). [EXE 0x674320]
- The eye is C − dir·0.7·|c0 − c7|, using the box's local XY diagonal.
- The light-view box is padded by half a texel and snapped to texels of N = 1022.
- The map holds only that caster's own sets (below).
- The fit is redone every frame from the animated bounds, and the snap uses texels of the frame's own extent ((max − min)/N after the half-texel pad), so the snap doesn't stabilise the map between frames; the occlusion filter is what keeps the result steady. [EXE 0x987f80]

### Each map holds only its own caster [EXE 0x6aa970, 0xc4b768, 0x481810, 0x4865e0, 0x6a4540, 0x6a1ba0, 0x681a00, 0x681c47–0x681c62]

- Render objects submit their draws per frame through vtable slot 2 (0x6aa970, vtable 0xc4b768).
- 0x481810 calls it for every render-list entry (stride 0x18) with `&entry+0x10`, the entry's own list of passes: a chunked list, 4 per chunk, appended by 0x4865e0.
- 0x6aa970 walks that list (0x6ac118..0x6ac83b) and keeps each pass, with a frustum test only when the object's +0x335 and the pass's +0x48 are set. [EXE 0x6ac118, 0x6ac83b]
- 0x6a4540 → 0x6a1ba0 then adds each triangle set to every kept pass.
- A set goes into a pass's caster step (step type 10, pass mask +0x5c bit 10) when the object has Cast Shadow (+0x40a) and the set has CastShadows (mFlags 0x100). [EXE 0x6a3cfa–0x6a3d8a]
- Every Ep101 TtMesh set has mFlags 0x100. [LOCAL]
- Main views are appended to every entry their camera does not cull. [EXE 0x481860, 0x5f9d90]
- A type-3 light's per-caster map pass is built by 0x681a00: a "ShadowMap %s" pass from 0x680e10 → 0x65a950, with step type 10 set at 0x680f52 and pass +0x48 = 0. [EXE 0x680e10, 0x65a950, 0x680f52]
- That pass is appended **only to the caster's own entry**: `0x4865e0(casterEntry+0x10)` with the map's pass. [EXE 0x681c47–0x681c62]
- So no other object is drawn into a caster's map, not even a character inside a large static caster's box, and there is no per-map culling of the caster's own sets beyond the clip volume.
- Type 9 (0x6819a0 → 0x681250) and type 4 (0x681d40) append their passes at 0x6818ed and 0x682013. [EXE 0x6819a0, 0x681250, 0x681d40, 0x6818ed, 0x682013]
  Which entries type 4 appends to is untraced.
- A type-3 map's pass is appended to the caster's own render-list entry alone, at entry+0x10. [EXE 0x681c54]

### The caster list [EXE 0x680450, 0x680492, 0x68049b, 0x6a7100]

- The caster list comes from the frame's render list. [EXE 0x680450]
- An entry is taken if Cast Shadow is set (+0x40a, 0x680492), the visible flag is set (+0x3c & 0x10000, 0x68049b) and it passes the cast-group test (0x6a7100).
- There is no caster cap. [EXE 0x680450]
- That the visible flag is the agent's visibility is inferred from the entry setup, which sets it. [INF] [EXE 0x6bc367]
- **The list is not camera-culled**: it holds every render object of the scene. [EXE 0x481860, 0x5f9d90]
  0x481860 appends the main view to each entry the camera's exclusion set doesn't name; 0x5f9d90 is that set's lookup, not a frustum test.
- The map pass has no frustum test (pass +0x48 = 0 in 0x6aa970), so an agent outside the frame still casts into it.
- Toon-outline hulls cast nothing: the caster pass draws the triangle set itself, not the outline hull (see [post](post.md) "Toon outline"). [LOCAL]
- A type-3 caster's fit is 0x680910 → 0x987f80. [EXE 0x680910, 0x987f80]

### Cast Shadow is read per frame

- The caster list is rebuilt each frame from the agents' current Cast Shadow (+0x40a), and chores key it.
  [ORACLE ep108 adv_arenaLavaRace amb_leapOverMoat_1]
- Ep108's lava race `amb_leapOverMoat_1` keys Em's and Nell's Cast Shadow false from 6.0 to 9.5 s, while its master switches the shadow light from `light_CHAR_shared_shadow_vineWall` to `lightrig_light_char_shared_shadow` at 6.1789 s. [LOCAL]
- The exe's frame then renders one shadow map, Jesse's sets (`skM1_jesseMale`), and the harness reads Em's and Nell's Cast Shadow false.
- The exe's frame has no TNT or Green01 caster map; see [KD-ep108-lava-race-extra-casters](../../../known-differences/KD-ep108-lava-race-extra-casters.md).

### The software-rendered oracle draws no character shadows

- Under the WARP software renderer the exe draws no character shadows: turning `lightrig_light_char_shared_shadow` off, raising its Light Intensity to 20, or `RenderSetFeatureEnabled("shadows", false)` changes no pixel beyond frame noise.
  [ORACLE ep101 adv_forestTreehouse]
- The same holds in Ep103's sorenValleyDestroyed.
  [ORACLE ep103 sorenValleyDestroyed]
- So shadow questions can't be settled with frames from that renderer, and such a frame matches one drawn without shadows.

### One shared map target [EXE 0x681a00, 0x65fc20, 0x46d100]

- The exe renders each caster's map into one shared render target (0x681a00 → 0x65fc20, targets 0x2f/0x30) and applies it before drawing the next map, so the target holds one map at a time.
- The map is 1024², or 512² when Render Quality is not 0 (0x46d100); see [post](post.md) "Render Quality".

### First depth and the slope bias [EXE 0x674820, 0x672880, 0x6a32ae, 0x987e1f]

- The map holds the faces the material's culling keeps as seen from the light camera: the light-facing faces (first depth).
- The shadow camera is a right-handed look-at with OrthoOffCenterRH, like every camera. [EXE 0x674820, 0x672880]
- The SceneShadowMap state mask 0x20003f leaves CULLMODE and its invert to the material, and the invert is never set. [EXE 0x6a32ae]
- The caster pass sets SLOPESCALEDEPTHBIAS +1.0 and DEPTHBIAS 0, so D3D9 writes `z + 1.0·max(|∂z/∂x|, |∂z/∂y|)` per map pixel and depth-tests that biased value. [EXE 0x987e1f]
- A mirrored light projection would keep the light-away faces and, with a 0.15 bias, leave a lit strip under contacts (Reuben's head in the treehouse). [FOOTAGE ep101 treehouse 312.6 s]
- The caster map takes the material's cull mode, never inverted, also in the caster pass's state set at 0x987be6. [EXE 0x6a32ae, 0x987be6]
- The caster pass's D3DRS_SLOPESCALEDEPTHBIAS +1.0 and DEPTHBIAS 0 are set by the code from 0x987e1f to 0x987e61. [EXE 0x987e1f, 0x987e61]

### Map viewport, sampling offset and bias [EXE]

- The map is drawn with a [1, 1023) viewport; the gutter keeps the clear depth.
- It is sampled without the intended 1-texel offset (an integer-division bug), which is a 1-texel shift.
- The bias is the light's Light Shadow Bias in world units (treehouse 0.15).
- A local box's 8 corners are taken in the order c0 (mnx, mny, mnz), c1 (mnx, mny, mxz), c2 (mnx, mxy, mxz), c3 (mnx, mxy, mnz), c4..c7 the same with mxx, so |c0 − c7| is the local XY diagonal. [EXE 0x6a8f30]

## The occlusion buffer [EXE 0x9836e3, 0xe1f978]

- Occlusion (effect 48 DirectionalLightShadow_High, program 41425 = VAR_PCF_SAMPLE, ps 5610) is computed per screen pixel, not in the receiver.
- The apply passes write RT10 "Occlusion", RGBA8 at full size (usage 1 at 0x9836e3, record 0xe1f978):
  - rg = the linear depth (view depth / far), packed as x = frc(d) − frc(255d)/255, y = frc(255d) and read back as x + y/255;
  - b = the view-space normal's x (UNORM8, so negatives store 0);
  - a = occ.
- occ is 4 taps rotated by `random_lookup.d3dtx` (at screen × 20/size), with the kernel kᵢ = (−sin(iπ/2), cos(iπ/2))·0.375(i+1)/1024.
- Each tap is a bilinear 2×2 hardware compare (D24X8 with a linear sampler).
- The apply pass samples `random_lookup.d3dtx` (64 × 64) with POINT filters and WRAP addressing and the map with
  LINEAR filters and CLAMP addressing. [ORACLE ep101 adv_forestTreehouse, apitrace of the debug start's first choice]
- occ is × `sat(N·L + doublesided)` × Light Intensity.
- Casters combine by MAX (BLENDOPALPHA MAX).
- The rotation leaves per-pixel noise on slanted faces where the PCF reach (the bilinear 2×2 plus the 1-texel sampling shift) spans about 2.5 texels against a small bias (the Wilderness light's 0.015 at 28° above the horizon), and FX_OcclusionFilter blurs it away.
  [FOOTAGE ep101 Wilderness combat: smooth self-shadows with soft edges and no grain on the zombie's shirt and Jesse's sleeves]
- RT10 "Occlusion" is set up as a full-size RGBA8 target (its usage-1 entry) by the render-target table code from 0x9836dc to 0x983708. [EXE 0x9836dc, 0x983708]

### FX_OcclusionFilter [EXE 0x485700–0x485809, 0x4857f3, 0x66c930, 0x66de05, 0x67c11f–0x67c142]

- The filter is effect 33, "ScreenSpaceFX/FullScreenOcclusionFilter.fx": post pass 22, RT10 → RT10 in place, added right after the apply passes at 0x4857f3; the post table is built by 0x66c930.
- It has two passes, ps 5556 horizontal then ps 5557 vertical; pass 1 reads pass 0's output, as in every multi-pass post effect. [EXE 0x66de05]
- Per pixel, step = min(sBackbufferParams = 1 pixel, sCameraFilterSize / d), with d = sLinearDepthMap.
- sCameraFilterSize = 1/(800 · sCameraParams · far), from BufferCamera floats 38/39 (0x67c11f–0x67c142), with sCameraParams.xy = 2·tan(fov/2) = 2/P00, 2/P11 and far 600.
  So the step is one pixel, or 1/800 world unit where that is smaller.
- The taps are at ±3 and ±6 steps (LINEAR, CLAMP).
- Each tap's weight is wᵢ = max(1 − 2|n.x − nᵢ.x| − 8000|d − dᵢ|, 0), with dᵢ the tap's packed depth.
- The result is a = (a + Σ wᵢ·aᵢ)/(1 + Σ wᵢ), with rgb kept.
- It removes the rotation noise and softens shadow edges over about 6 px while keeping depth and normal edges.
- With VAR_SHARP_SHADOWS ("FX Sharp Shadows Enabled", ps 5558/5559) the taps are at ±1 and ±2 steps; that key is false in every Ep101 scene. [LOCAL]
- FX_OcclusionFilter (programs 41236/41237) is added in place on RT10 right after the apply passes, by the code from 0x4857d8 to 0x485809. [EXE 0x4857d8, 0x485809]

### Receivers [EXE]

- Receivers (Receive Shadows, and the light in the material's light group) read RT10.a at their own pixel (program 22, ps 19: texld at (vPos + 0.5)·sBackbufferParams).
- They apply `lerp(ShadowColor, col, 1 − occ·ReceiveShadowIntensity)` before fog, lightmapped receivers included.
- A texture-hidden set is skipped by the mesh pass. [EXE 0x6a1ed4]
  Whether the caster pass skips it too is untraced. [INF]
- The receive test (Receive Shadows or Decal, and the light in the receive group when set, else in the material's light group) is at 0x6a2151. [EXE 0x6a2151]

## View culling [EXE 0x6aa970, 0x6ac309–0x6ac437, 0x6a8910, 0x69dac0]

- The exe bounds a skinned agent per frame by its bone-palette spheres (0x6a8910 → 0x69dac0); the shadow fits and the apply's tiles use that box.
- The palette spheres don't bound the posed vertices exactly: in the Ep101 rigs (`skM1_*`), 238 of 95,261 dominant-bone vertices lie outside their bone's sphere (by up to 0.073), and 2,272 of 5,355 minor-weight ones (by up to 0.29). [LOCAL]

### The view test is the unposed mesh box without the render scale [EXE 0x6aa970, 0x6ac309–0x6ac437]

- A render object's view pass is kept unless all eight corners of its stored mesh box (+0x2f4..+0x308, the D3DMesh bounds, not posed), placed by the agent's own transform without Render Axis or Global Scale, lie outside one frustum plane.
  [ORACLE ep108 WorldChickenZombie auto_acted_4]
- So a scaled agent can vanish while its drawn body is in frame.
- World Chicken Zombie's chickens have Render Global Scale 2.2. [LOCAL]
  `Chicken38` placed under the camera at y −0.3 with scale 2.2 or 6 draws nothing, and at y 0.13 it fills the frame.
  In `auto_acted_4` it passes the camera at 13.326 s and is not drawn.
- The port keeps such agents in the view by scaled spheres and posed boxes ([look](../../../areas/look.md) "Passes").

### Equal-depth surfaces

- Among exactly coplanar surfaces of different agents, the agent earlier in the scene list wins, whatever the depth order of their bounds.
  [ORACLE ep104 SorenCourtyard104Destroyed]
- In Ep104's SorenCourtyard104Destroyed, the build animation's `obj_redstoneMachineCowapultLauncherWitherCBlocks` (200 block meshes, scene agent index 184) and the assembled `obj_redstoneMachineLauncherWitherC` (186) are both shown at 583.8–598.9 s at the same transform with exactly coplanar obsidian faces.
  The Blocks agent's faces show, stable over frames, both from the play camera and from above, where the Blocks' bounds centre is nearer.
- Showing the launcher beside the Blocks changes nothing on screen in cs_launch_4's wide shot (6.23–6.53 s): the picture is the Blocks' alone, whose own nearly edge-on side faces still fight among themselves in dark stripes that change from frame to frame.
  [ORACLE ep104 SorenCourtyard104Destroyed cs_launch_4]

## Type 9 "Directional scene shadows" (cascades) [EXE 0x6819a0, 0x681250, 0x67fa10, 0x5f95f0, 0x987f80, 0x9882a0, 0x6830b0, 0x6834e0] [LOCAL mcsm_look cascade_test]

### Casters and keys [EXE 0x680450, 0x6819b6, 0x6818c7]

- Casters are chosen as for type 3 (0x680450: Cast Shadow, visible, the cast-group test against this light); with no caster there is no pass. [EXE 0x6819b6]
- Each cascade's map holds every caster: 0x6818c7 appends the cascade's pass to every caster's render-list entry.
- The keys are read only here: Light Shadow Max Distance (+0xf0) and Light Shadow Cascades (+0xf8, clamped to 1..10).
- Light Shadow Distance Falloff (+0xf4) has no reader in this path.
- The `Light Shadow Cascades` setter clamps the value to 1..10. [EXE 0x6bc560, 0x6bc640]

### Splits [EXE 0x681250, 0xda6164, 0xc4ab98]

- near and far are the camera's +0x174 and +0x178.
- far' = Max Distance when far − Max Distance ≥ 0, else far.
- a(0) = near, and for i in 1..n−1 with t = i/n: a(i) = (1 − λ)·(near + (far' − near)·t) + λ·near·(far'/near)^t, with λ = 0.4 (the float at 0xda6164, never written).
- Cascade i spans [a(i), b(i)], with b(i − 1) = 1.005·a(i) (0xc4ab98) and b(n − 1) = far'.
- The cascades are walked from the last to the first.
- A type-9 light's cascades reach `Light Shadow Max Distance` from the camera: the pass builder reads it and hands it to the split code. [EXE 0x6819bf, 0x681250]

### Fit [EXE 0x67fa10, 0x6a8910, 0xc307ec, 0x5f95f0, 0x987f80, 0x9882a0, 0xc63078, 0x680250]

- The casters' corners (0x6a8910) give a world box.
- The eye is the box's centre − travel·0.7·|max − min| (0xc307ec, the 3D diagonal), with a look-at at the centre.
- The x, y window is the light-view box of the camera frustum between the cascade's two planes: 0x5f95f0 takes the camera's projection with near/far = a(i), b(i) and unprojects it at NDC ±1, z 0 and 1.
- The window is padded by half a texel and snapped to texels of N = 1022, as a caster's map is. [EXE 0x987f80]
- Its depth range is that of the caster box clipped to the window.
  0x9882a0 is the DirectX SDK CascadedShadowMaps11 sample's ComputeNearAndFar: the box's 12 triangles (index table 0xc63078) are clipped against the 4 planes, and near = −max z, far = −min z of the clipped vertices.
  It returns false when nothing survives, and the cascade then draws nothing.
- The ortho projection, map size, gutter, slope bias and sample matrix (0x680250) are as for type 3.
- The light camera's view is the right-handed look-at 0x5f5460. [EXE 0x5f5460]
- The cascade's caster box is every caster's corners (0x6a8910) merged at 0x6bac10; a box that misses the window makes the cascade draw nothing (0x681757). [EXE 0x6a8910, 0x6bac10, 0x681757]

### Apply [EXE 0x6834e0, 0x6830b0, 0x47e127, 0x680e10]

- The apply uses the same deferred pass and effect as type 3; BufferShadow (0x6834e0) carries the light's direction and Light Intensity.
- 0x6830b0 first marks the light's receivers in the stencil with a quad at the projected Max Distance (ZFUNC GREATEREQUAL, written as bit 128), so the light shadows only pixels nearer than Max Distance.
- The cascade's depth bounds (proj a(i), proj b(i), the last one to 1.0) go to its **map** pass, as 0x680e10's floats, where NVDB is off.
- NVDB support is caps bit 4, set by 0x47e127.
- Every apply pass runs with NVDB on and bounds [0, 1]: SetRenderState ADAPTIVETESS_Z/W goes out before each map draw, and X = 'NVDB' with Z = 0, W = 1 before each apply.
  [ORACLE ep106 Graveyard Trap pit]
- So the depth bounds don't limit the apply; each cascade covers the receiver pixels its map reaches within its tile quads (below), MAX-blended with the rest.
- Without NVDB the exe adds a "Clear Cascade Stencil" draw (pass +0xc4) instead.
- The applies are drawn as per-cell quads of a screen-tile grid, not full-screen.

## The apply's screen tiles [EXE 0x682f20, 0x98bf00, 0x989dc0, 0x680890, 0x69dd00, 0x989bc0, 0x989540, 0x989910, 0x6845c0, 0x989e00, 0x680c50, 0x680820, 0x989f50, 0x9f4af0, 0xda7e20, 0xda7cd0, 0x9f71c0, 0x9f59f0, 0x989190, 0x988f10, 0x6804e0, 0x6834e0, 0x683755–0x6837dc]

- Every type-3 and type-9 map's apply pass is a list of quads, one per marked cell of a 20 × 10 grid of frustum columns.
  The grid is the same at any render size; column 0 is at the left and row 0 at the bottom.
- In the Ep106 Graveyard Trap pit frame two apply draws carry 63 and 32 quads, drawn ZFUNC LESSEQUAL.
  [ORACLE ep106 Graveyard Trap pit apply draws]

### Receivers mark cells [EXE 0x680890, 0x999ff0, 0x69c080]

- Per light, the receivers (Receive Shadows, visible, the light's group) are found by 0x680890, which walks the scene's render objects.
- Each is rasterised by its bounding sphere: centre q·c + T of the render object's sphere (+0x2f4/+0x300), with no node or render scale.
  That sphere is its meshes' D3DMesh mBoundingSphere merged by 0x999ff0 in 0x69c080.
- The view box v ± r is clamped to [near, far], and the cells come from trunc of the low edges and ceil of the high ones at both depths.
- A cell keeps the min and max depth of what marks it.
- A light's (type 9) or caster's (type 3) marked-cell grid has 24-byte cells (0x98b940): a cell-local rectangle, empty (1, 1, −1, −1), and a depth range, min +max float, max −1. [EXE 0x98b940]

### Casters clip the cells [EXE 0x6a8910, 0x9f4af0, 0x9f59f0]

- Each caster's world box (0x6a8910) is swept along the light to where it leaves the view frustum (ext = 2|corner0 − centre| + the exit distance).
- Its silhouette planes, an unbounded prism, clip each occupied cell's slab.
- The clipped box gives the cell a sub-rectangle (cell-local u, v) and a depth range.
- Type 9 has one grid per light, marked by every caster; type 3 has one grid per caster.

### Quads per map [EXE 0x988f10]

- A map with the depth range [a, b] has a quad in each cell whose max ≥ a and b > min; with no such cell there is no apply.
  0x988f10 counts min ≤ b.
- For type 9, [a, b] is its cascade's a(i), b(i) as view depths; for type 3 it is the camera's near and far.
- The quad covers the cell's sub-rectangle at the projected depth of max(cell min, a), drawn LESSEQUAL.
- So a cascade never shades a pixel nearer than its own near split, and a cell whose shadowed receivers all lie past b gets nothing from that cascade, even where its map reaches.
- A pixel no quad of a light reaches keeps the occlusion buffer's clear values, as a non-receiver does.

### Silhouette plane orientation [EXE 0x9f4af0, 0x9f59f0, 0xc42c90, 0xda7e20, 0xda7cd0]

- There is no fix-up of plane orientation.
- A face's normal is (P[q1] − P[q0]) × (P[q3] − P[q0]) of its view-space corners in table 0xda7e20's winding: outward in a right-handed frame, so inward in the mirrored view.
- It is normalised unless |n|² < 1e-20.
- The face is in the set when n·L > −1e-6 (0xc42c90): the lit and edge-on faces in the mirrored view.
- An edge of table 0xda7cd0 whose two faces are split by the set gives the plane n = (Pb − Pa) × ((Pa + L·ext) − Pa), d = −n·Pa.
  The plane runs a → b, or b → a when the face in the set is the edge's swap face.
- The clip 0x9f59f0 keeps n·p + d ≥ 0.
- The swap entries make every plane face the prism's inside in either handedness: the mirror flips both the face set and the cross product.
- A caster's 6 planes read with a breakpoint at 0x98a8c0 in the Ep106 swamp match this rule.
  [ORACLE ep106 swamp shadow tiles]
- The sweep vector is computed as (Pa + L·ext) − Pa at 0x9f4cbc–0x9f4cf1, and normals with |n|² < 1e-20 are left unscaled (the threshold float at 0xc2d460). [EXE 0x9f4cbc, 0x9f4cf1, 0xc2d460]

## Projector lights: types 5 "Gobo Shadows" and 6 "Gobo Color" [EXE 0x682e90–0x683e5c]

### Light types [EXE 0x841fb0–0x84203c, 0x6b8ee0, 0x6bc5e0]

- The light type names (enum strings 0x841fb0–0x84203c) are: 0 Directional, 1 Point Light, 2 Local Ambient Light, 3 Directional shadows, 4 Point shadows, 5 Gobo Shadows, 6 Gobo Color, 7 Point Light Simple, 8 Local Ambient Falloff, 9 Directional scene shadows, 10 Lightmap Specular.
- The light gather (0x6b8ee0) skips types 5 and 6.
- IsShadowLight (0x6bc5e0) counts 5 and 6 together with 3, 4 and 9.

### Keys [EXE 0x6bc430–0x6bc520, 0x6bcdc0, 0x6bcdf0, 0x6bfdc0]

- The keys live on the light object; their setters are 0x6bc430–0x6bc520, 0x6bcdc0/0x6bcdf0 and 0x6bfdc0.
  - `Light Spot Inner Radius` +0x60 (read by neither pass);
  - `Light Spot Outer Radius` +0x64;
  - `Light Spot Alpha` +0x68;
  - `Light Spot Texture` +0x6c;
  - `Light Spot Alpha Mode` +0x70 (a BlendMode);
  - `Light Spot Texture Translate/Scale/Shear/Shear Origin/Rotate/Rotate Origin` +0x74..+0x9c.
- module_light.prop's defaults are Outer 0.9, Alpha 1, Alpha Mode 1, Scale (1, 1) and origins (1, 1). [LOCAL]

### Dispatch [EXE 0x682e90, 0x4953f0, 0x68308c, 0x682100, 0x682760, 0x6843f0, 0x40de10, 0x682194, 0x6827f1]

- The shadow-light dispatch 0x682e90 walks the scene's light list (appended in creation order, 0x4953f0) and, for each light that is on, jumps by type (table 0x68308c): 5 → 0x682100, 6 → 0x682760.
- Both first load `Light Spot Texture` (0x6843f0, 0x40de10) and **build nothing when it doesn't load** (0x682194, 0x6827f1).
- Every Ep101 Gobo Color light projects nothing. [LOCAL]
  light_spotlightSpot and light_spotlightWitherA (townFairHall), light_spotlightWitherA/B/C (townFairDestroyed, wildernessTile) and light_diorama_episode5WitherConeA/B (ui_diorama) all name the texture handle 9b0f546faa71e7ad.
  No file of the S1 install hashes to it (the catalog's 194,290 names), and no chore keys another texture.
  The wither and spotlight beams light the scene only through their ordinary lights (light_spotlightConeWither, light_spotlightCone, light_CHAR_spotlight) and the cone meshes.
- A shadow light that is off builds no pass; the test that a light is on is at 0x682f50. [EXE 0x682f50]

### Projection [EXE 0x6800e0, 0x672740, 0x67c620]

- Both types use the light's view (0x6800e0: the inverse of its world rotation and position; it looks along its local +Z) × PerspectiveFovRH(fovY = Outer Radius × π/180, aspect 1, near 1, far 300) (0x672740).
- Clip w = −z is negative in front of the light.
- The pixel's position comes from the G-buffer's linear depth (VS 5608 rays, the PS adds row 3).
- A pixel is inside iff x − w, y − w, −x − w and −y − w are all ≥ 0: a square frustum with no near/far test.
- uv = ((x, y)/w, 1)·T, sampled with texldp.
- T (sShadowTextureMatrix0/1 = m00, m01, m10, m11, m30, m31) comes from 0x67c620: scale, shear about Shear Origin, rotate about Rotate Origin, then + Translate, then u = x/2 + 1/2, v = y/2 + 1/2 (no flip).
- The rotation is a quaternion about +Z; its sense is inferred. [INF]
- The projector's texture matrix is built by 0x67c620 called from 0x6839fb; its shear rows are m10 = shear x, m01 = shear y and m30/m31 = −(origin·shear) (0x67c84b); the rotation is a quaternion about +Z from the constant axis at 0xd893a4. [EXE 0x67c620, 0x6839fb, 0x67c84b, 0xd893a4]

### Passes [EXE 0x680be0, 0x680890]

- Each light gets an "Apply Deferred Light" pass with the shadow passes' state (0x680be0): stencil NOTEQUAL 0 under mask 0x80, so only that light's receivers (Receive Shadows and the light in the material's light group); cull none; z LESSEQUAL.
- The pass is tiled over its receivers' screen bounds (0x680890).

### Type 5: Gobo Shadows [EXE 0x6839e6]

- Type 5 is effect 49 ProjectedTextureShadow (ps 5630), in list 0, drawn into RT10 "Occlusion" right after the shadow light's apply passes with the same blend (RGB ONE/ZERO, alpha MAX).
- Inside, rg = s0.xy and b = a = gobo.r × `Light Intensity` (c0.w); outside, 0.
  That s0 is the G-buffer's encoded normal, as in effect 48, is inferred. [INF]
- There is no ×0.5 on the intensity for types 5 and 6. [EXE 0x6839e6]
- Receivers darken by it exactly as by shadows.
- Because RGB is overwritten, the shadow light's packed depth and normal under a projector's receivers are lost when the projector follows it in the light list, so FX_OcclusionFilter's tap weights there go to 0 and the occlusion stays unfiltered.
- Ep101's type-5 lights are light_ShadowEntrance_GOBO/01 (townFair) and light_ShadowBridge/HallEnt/HallExit*_GOBO (townFairDestroyed). [LOCAL]
  All use fx_bridgeShadow2_GOBO (a soft white disc), Intensity 0.5–0.6, Outer Radius 90 and group b756933e692222b9 (the characters'), and each comes after lightrig_light_char_shared_shadow.

### Type 6: Gobo Color [EXE 0x680fa0, 0x682d8d, 0x4f67a0, 0x682dd3]

- Type 6 is effect 50 ProjectedTextureColor (ps 5633), in list 1, drawn into the colour buffer by 0x680fa0(…, 1, …) after Main_Alpha and before Glow.
- oC0 = inside ? gobo × (rgb = (dark + (colour − dark)·dimmer)·intensity, a = Light Spot Alpha) : gutter.
- gutter = 1 for the multiply modes (6, 13, 14), else 0. [EXE 0x682d8d]
- The blend comes from Light Spot Alpha Mode through 0x4f67a0, without alpha test:
  - 5, 8, 11, 12: SRCALPHA/ONE;
  - 6, 13, 14: DESTCOLOR/ZERO;
  - 7: ZERO/INVSRCCOLOR;
  - 1: SRCALPHA/INVSRCALPHA.
- Colour writes are RGB only when blending. [EXE 0x682dd3]
- Modes the table doesn't list are not traced. [INF]
