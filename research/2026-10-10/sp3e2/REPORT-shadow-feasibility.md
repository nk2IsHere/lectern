# SP3e2: S1 per-caster shadows in flutter_scene 0.24.3

Saved verbatim from the feasibility agent's report; subagents can't write report files. The spike's source is in `research/2026-10-10/sp3e2/shadowspike/` (built and run on the toolchain image; its renders show Jesse's rig, so they stay off-repo).

## Bottom line

This works with no patch to flutter_scene, and the spike proves it.

Each frame:
1. Call `Scene.update(dt)` yourself.
2. Render each caster's 1024² orthographic depth map into one r32Float atlas. Use our own Flutter GPU command buffer, our own §1a fit matrix, and flutter_scene's internal `ShadowEncoder`. The encoder already handles skinned, instanced and cutout casters.
3. Call `Scene.render`.

The receivers (TtMesh) run effect-48's maths forward, per fragment: 4 rotated taps, N·L, × intensity, MAX over casters, then `col·(1−occ)` before fog.

Numbers from the spike (Apple M2 Pro, release build, 9 casters ≈ 233 shadow draws):
- **Shadow pass:** about 0.6–0.8 ms GPU and about 1 ms CPU per frame.
- **Animated casters:** the shadow uses the same frame's joint palette; there is no one-frame lag.

Three things don't match exactly:
- **Slope-scaled bias:** it isn't applied. Flutter GPU has no depth-bias call, and the engine's depth fragments write raw `gl_FragCoord.z`.
- **Caster bounds:** the exe's "animated AABB" isn't reverse-engineered yet.
- **Internal API:** a few internals are used, so the code stays tied to the pinned 0.24.3.

## 1. Can we render a subset of nodes (some skinned) from our own orthographic camera into a depth texture each frame?

### (a) CustomRenderPass / RenderPassContext: not suitable
- **Too late in the frame.** Every stage runs after the scene pass: `afterScene`, `beforeToneMapping`, `afterToneMapping`, `afterAntiAliasing` (`lib/src/render/custom_render_pass.dart:62-78`). A shadow map made there could only be sampled by receivers one frame later.
- **`drawObjects` doesn't help.** It draws with the view's own camera (`camera.getViewTransform(dimensions)`, `custom_render_pass.dart:387`) into a view-sized, flat-colour mask (`MaskFragment`, `object_filter.dart:181-183, 240-249`).
- **Internals are private.** The function underneath, `renderObjectMask`, does accept any `cameraTransform` (`object_filter.dart:65-138`), but it's internal. The context also keeps its render graph and render scene private (`custom_render_pass.dart:175-205`).
- **Linear render textures skip custom passes** entirely (`render_texture.dart:145-150`).
- **A deferred "darken afterwards" pass isn't faithful.** TtMesh applies the shadow before fog, exposure and its sRGB clamp (`tt_mesh.fmat:178-185`), and only on receivers. Undoing that per pixel isn't robust.

### (b) A second offscreen view (`RenderView` + `RenderTexture`) with a depth-writing material: rejected
- **One frame stale.** `.fmat` samplers take a plain `gpu.Texture` (`material_parameters.dart:429-442`). A `RenderTexture` hands out a different ring texture every frame (`render_texture.dart:167-175`). Texture views render inside `renderViews`, after the tick and before the screen views (`scene.dart:2427-2475`), so nothing outside can re-bind the new texture in between.
- **Heavy.** Each view runs the whole pipeline, and a linear target is RGBA16F (`render_texture.dart:222-227`).
- **Hacky.** TtMesh would have to switch to writing depth by testing the orthographic flag `view_info.camera_forward.w` (`material_varyings.glsl:26-33`).

### (c) Raw Flutter GPU reusing flutter_scene's skinning: viable, and the recommendation is a version of it
- **Full GPU API is available.** On native, the shim re-exports all of `flutter_gpu` (`lib/src/gpu/impeller/_gpu.dart:7,14`). That gives `gpuContext.createTexture(r32Float, render target + shader read)`, `RenderTarget`, `Viewport` and `CommandBuffer`.
- **Vertex buffers and per-draw uniforms:**
  - `Geometry.bind(pass, transients, model, cameraTransform, cameraPos)` and `Geometry.draw` are public (`geometry.dart:1107-1131`).
  - The skinned version binds `joints_texture` and a FrameInfo built from whatever matrix you pass (`geometry.dart:1817-1870`).
  - `SkinnedGeometry.setJointsTexture` is public (`geometry.dart:1811`).
- **This frame's joint palette** comes from either of two places:
  - After the tick, `RenderItem.jointsTexture` / `jointsTextureWidth` (`render_scene.dart:169-184`). Its upload is deferred until `Skin.flushJointsUpload()`, which is public (`skin.dart:153-160`; the scene calls it at `scene.dart:2296`).
  - Or compute it ourselves from the public `Skin.joints` × `inverseBindMatrices` (`skin.dart:124-140`).
- **Timing.** `Scene.update(dt)` runs the tick early, and `render` then skips its own tick (`scene.dart:1961-1972, 2263-2268`). That gives us a slot after this frame's transforms and joints are final but before the scene pass.
- **`ShadowEncoder` already does all of this** (`lib/src/render/shadow_encoder.dart:59-554`). It takes any light matrix and any render pass, and handles skinned, instanced, mirrored and alpha-cutout casters. It's internal, so it's imported from `src/`.
- **Two rules when using the engine's transient buffers:**
  - Submit through `rendererSubmissions.submit` (`frame_transients.dart:72-84,135`). The transient arena uploads and seals its staged blocks just before a tracked submit (`frame_transients.dart:496-525`). A raw `cb.submit` would read uniform bytes that were never uploaded.
  - The caster list comes from `Scene.renderScene.items` (`scene.dart:589`, documented as engine-internal), filtered by `RenderItem.sourceNode`.

### (d) flutter_scene's own shadow atlas: can't reproduce S1, only approximate it
- **Too few maps, wrong fit.**
  - Only one primary directional light. It has 1–4 cascades (`light.dart:345`) fitted to slices of the view frustum by bounding sphere, with a depth reach of 14 radii and texel snapping to the world origin (`light.dart:333-470, 484-546`).
  - At most 4 shadowed spots (`spot_shadow.dart:10`), and those are perspective (`light.dart:943-969`).
  - One tile size for the whole atlas (`scene.dart:2336` TODO).
- **Wrong sampling model.** A `shadowCatcher` .fmat gets the atlas (`fmat_ast.dart:38-59`), but the engine's `SampleCascade` picks one cascade by view distance and uses Poisson PCF with a normal-offset bias (`material_shadow_sampling.glsl:116-170`). That is not max over casters.
- **No per-caster selection.** Casters are chosen per light by channel mask (`shadow_encoder.dart:35-49`), not per tile.

## 2. Can a surface `.fmat` sample extra textures plus per-caster matrices?

**Yes.**
- **Matrices:** `mat4` parameters are supported (`fmat_ast.dart:103-112`). There are no arrays, so the spike used 9 named mat4s plus 3 vec4s; they compiled and ran.
- **Samplers:** samplers are top-level uniforms. An `unlit` material binds no engine samplers (`preprocessed_material.dart:472-481`), so only the backend limit applies (Metal 16 samplers per stage). TtMesh would go from 3 samplers to 5–6.
- **Reserved name:** `shadow_map` is reserved, along with the other names listed at `fmat_parser.dart:514-550`. The first spike build failed on exactly that.
- **CPU cost of mat4 parameters (spike measurement):**
  - Parameter writes only go into a CPU block, which is copied in per draw (`material_parameters.dart:401-412, 589-601`). So the LookBinding comment saying "every write re-uploads a uniform block" is not accurate; it's the per-call CPU cost that adds up.
  - 9 `setMat4` × 1,000 materials = **1.0 ms**. For the treehouse's 3,525 TtMesh draws that's about 3.6 ms per frame.
  - 1,000 `setTexture` calls = **0.02 ms**.
  - So per-caster matrices belong in a shared RGBA32F data texture: rows u, v, z for each caster, read with `texelFetch`. Use a ring of 3 host-visible textures written with `overwrite`, which is the same pattern flutter_scene uses for joint textures (`skin.dart:59-151`), and re-set the texture on each receiver every frame.
  - The spike checked this against the mat4-parameter version: identical except 1 pixel, max difference 19/255, at a shadow edge from floating-point evaluation order.
- **View-space N isn't needed.** `view_info` only holds `camera_forward` (`material_varyings.glsl:30-33`). But N_view·L_view = N_world·L_world because V_main is rigid. Use the raw `v_normal`, which is readable, rather than `GetWorldNormal()`: that function flips back faces, and the G-buffer normal doesn't.

## 3. Spike: it works

The spike is at `/Volumes/mcsm-toolchain/research-sp3e2/shadowspike/` (source copied to `research/2026-10-10/sp3e2/shadowspike/`): `lib/main.dart` and `assets/materials/spike_receiver.fmat` / `spike_flat.fmat`, plus a `run.sh` wrapper. Its README covers build and run.

What it does:
- **Fit:** the §1a fit (pad, texel snap, N=1022, gutter scale s=1022/1024 into texels [0,1022)²).
- **Bias:** 0.15 world units, converted with /(far−near).
- **Atlas:** an r32Float strip of 1024² tiles, cleared to 1, with a memoryless depth attachment.
- **Pass:** `ShadowEncoder` per tile, run between `Scene.update` and `Scene.render`.
- **Receiver:** 4 taps with the S1 kernel, a noise texture, N·L, × 0.6, MAX over casters. It has an optional 2×2 bilinear-compare ("PCF") variant.

Results (renders are in `/Volumes/mcsm-toolchain/research-sp3e2/out/`; they show Jesse's rig, so they're game-derived and must not be committed):

| Test | Result |
|---|---|
| Cube + sphere (t1) | Correct shadows. The cube's discard pattern shows in its shadow, which proves the cutout path (alpha_to_coverage → generated `*ShadowSurface` running `Surface()`, `fmat_emitter.dart:200-202, 447-517`). |
| Skinned Jesse rig, 29 items, 1 skin (t2) | Correct T-pose shadow. |
| Same-frame joints (t3) | Jesse's root **joint** moved ±2.5 every other frame. Frames 4 and 5 both show the shadow under the current pose, so there's no lag. |
| 9 casters, ordinary opaque materials (t4) | Encode 0.67 ms CPU per frame. Shadow pass submit→complete median **0.56 ms** (min 0.48). Whole frame (update + shadows + render + toImage, 1920×1080) 1.10 ms vs 0.58 ms without shadows. PCF adds about 0.07 ms. |
| 9 casters, TtMesh-like masked materials (t5) | Encode **1.05 ms** CPU. Pass median **0.82 ms** (min 0.66). Frame 1.53 ms. |
| Overlapping shadows | Combined by max, with no double darkening. |

Two notes on the spike itself:
- **Noise scale bug:** it scaled the noise lookup by 20/W on both axes. The port must use (20/W, 20/H).
- **GPU timings are upper bounds:** they include about 0.1 ms of polling granularity.

## 4. Recommended approach

### Per-frame data flow
1. `session.apply()` runs: the binding writes node transforms, then `LookBinding.update` runs.
2. In paint (real-time `_ScenePainter.paint`, `realtime_mode.dart:127-135`) and in the capture loop: `scene.update(dt)`, then `ttShadows.render()`, then `scene.render(...)`.
3. `ttShadows.render()`, a new file in `mcsm_look_scene`:
   - **a. Casters.** For each type-3 light that is on, take the Cast-Shadow, visible agents that pass the cast-group test. Their `RenderItem`s are cached at attach by agent node.
   - **b. Fit.** Run the exact §1a fit in the Telltale frame. Build two matrices:
     - Raster: flutter_scene world → tile NDC with the gutter, plus a u-mirror so the transform keeps flutter_scene's handedness. Mapping through F=diag(1,1,−1) alone would flip winding and therefore culling.
     - Sample: flutter_scene world → (u, v, z−bias′).
   - **c. Render.** Flush the casters' joint uploads. One command buffer and one pass into a persistent atlas (3×3 grid of 1024² tiles, about 36 MB). For each caster: `setViewport(tile)`, `ShadowEncoder(pass, uniformTransients, raster, camPos, front)`, submit its items, flush. Then `rendererSubmissions.submit`.
   - **d. Data texture.** Write per-caster rows, tile origins, the toward-light vector and intensity into the RGBA32F ring texture, then `setTexture` on every receiver (about 0.07 ms).
4. **TtMesh receiver** (opaque `tt_mesh.fmat` only, gated by a per-material "receives this light" flag from the §1d group rule):
   - Loop over casters: 4 taps with tap coordinates saturated. Don't early-out for u,v < 0, because those taps clamp onto texel 0, not the gutter.
   - `occ = max_c(...)`, then `col *= 1 − occ·ShadowIntensity` (general form: `mix(ShadowColor, col, …)`) **before** the fog mix.
   - Sample `random_lookup.png` raw, nearest, repeat.

### Cost estimate for the treehouse D1 shot
- **CPU:** about 1–1.2 ms per frame (fits, joint flush, roughly 150–250 masked draws, data texture).
- **GPU:** about 0.6–0.8 ms for the 9 maps, plus well under 1 ms of receiver work at 1080p.
- **Memory:** about 36 MB.

## 5. Where it won't match exactly, and risks

1. **No slope-scaled bias.** There's no `setDepthBias` in Flutter GPU (`flutter_gpu/lib/src/render_pass.dart:412-678`; see the TODO at `shadow_encoder.dart:74-76`), and the generated depth fragment writes raw z (`fmat_emitter.dart:516-517`).
   - **Impact:** the constant 0.15 m bias outweighs the 1.0×slope term unless the surface is within about 1° of grazing (one texel is about 2–3 mm), so this is visually negligible.
   - **Exact fix:** a one-line local patch to `fmat_emitter.dart:517` adding `+ max(abs(dFdx(z)), abs(dFdy(z)))`, or our own depth fragment.
2. **Caster AABB.** The spike used engine bounds plus joint positions ±0.3. The exe's animated `+0x31c` bounds need reverse-engineering, because the box changes resolution and texel snapping.
3. **Cutout casters.** `TtMeshShadowSurface` cuts with `d.a·vc.a·lm.z` (`tt_mesh.fmat:162-166`). PS 3925 uses `diffuse.a` only. TtMesh's per-vertex lighting also runs in the shadow pass, which only costs time.
4. **Coupling to internals.** We rely on `renderScene`, `RenderItem`, `ShadowEncoder`, `uniformTransients` and `rendererSubmissions` (src-only). The project is already pinned to 0.24.3 for `importGlbToSceneDocument`; keep all of this in one file with a smoke test.
5. **Pipeline warm-up.** `ShadowEncoder` skips casters whose pipelines aren't built yet (`shadow_encoder.dart:301-305`), so capture mode should warm up before its first frame.
6. **Pacing.** When the scene holds a frame (`maxGpuFramesInFlight` = 1, `scene.dart:683`), our pass has already run. We can skip it when `rendererSubmissions.framesInFlight >= maxGpuFramesInFlight`.
7. **D3D9 half-pixel convention.** It shifts the map content by half a texel and the noise lookup by half a pixel. This is optional to correct (an NDC offset in the raster matrix); it only matters for pixel-exact oracle diffs.

## 6. Open questions
- What exactly is the exe's animated caster AABB (0x6a8910 and its `+0x31c` source)?
- Does the PCF variant use bilinear compare, or a point sampler (RE "Still open" 1)? Both are implemented in the spike.
- Does caster *i*'s map contain only caster *i*, or every caster inside its box ("Still open" 2)? Either is trivial here: submit the extra casters' items to that tile, and `ShadowEncoder` frustum-culls them.
- Do alpha-blended caster batches go into the map? `ShadowEncoder` drops non-opaque materials (`shadow_encoder.dart:155`).
- Is it acceptable to vendor a one-line flutter_scene patch for the exact slope bias? Deciding whether to keep that deviation needs a check against the oracle.
