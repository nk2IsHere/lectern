# flutter_scene 0.24.3, vendored

The engine the port renders with: [flutter_scene](https://github.com/bdero/flutter_scene) 0.24.3 (MIT, © 2023 Brandon DeRosier; `LICENSE`, `THIRD_PARTY_NOTICES.md`), copied from the pub.dev archive and patched for mcsm. The project owns its tooling (docs/memory/feedback-own-the-tooling.md), so engine changes live here as reviewable patches rather than in a pub cache.

**What was copied:** `lib/`, `shaders/`, `assets/`, `hook/`, `bin/`, `pubspec.yaml`, the license files, `README.md`, `analysis_options.yaml`, `dartdoc_options.yaml` and the `flutter_scene_generated/` skeleton (its `.gitignore` files; the build hook writes the engine's shader bundles there). The upstream `test/`, `tool/`, `example/`, `skills/` and `screenshots/` were left out.

**Wiring:** `apps/mcsm_player`, `apps/render_proof`, `packages/mcsm_look_scene` and `packages/mcsm_slice_scene` depend on it by path. The players' `tool/sync.sh` mirror it with them.

**To see every change:** `diff -ru $PUB_CACHE/hosted/pub.dev/flutter_scene-0.24.3/lib third_party/flutter_scene/lib` (the pristine archive is in the project's pub cache, `data/pub-cache`).

Each patch is marked `mcsm P<n>` in the code (P23: its own files, `lib/src/gpu/*/mcsm_engine.dart`).

## P0: a standalone path package

`pubspec.yaml` drops `resolution: workspace`: the archive's pubspec carries it from upstream's own workspace, and a path dependency with it fails to resolve.

## P1: run-stable draw order

`lib/src/render/draw_order_keys.dart` (new); `render/render_scene.dart` (`RenderItem.geometryIdentity`, `materialIdentity`); `scene_encoder.dart` (the opaque records' `geometryKey`, `materialKey`, `pipelineKey`).

The opaque, shadow and depth-prepass sorts keyed draws by `identityHashCode` of their pipeline, material and geometry. Those hashes differ from run to run, so surfaces at exactly equal depth drew in a different order each run: HEAD's own captures differed in up to 16 pixels (docs/formats/visual.md). The keys now number each object the first time a sort asks for it, which follows the order the scene creates and mounts them, and that order is the same in every run that loads the same way.

- **Measured:** three captures each of the TownFair route (5 frames) and the treehouse D1 (2 frames, events, audio) are byte-identical run to run.
- **Faithful:** the exe's order among equal-depth surfaces isn't traced; each frame P1 produces is one HEAD also produced (every frame matches one of HEAD's run variants).

## P2: `MaterialParameters.bindSampler`

`material/material_parameters.dart`. Binds one of a material's samplers to another shader's slot exactly as `bind` would: its texture or declared placeholder, its sampler or the default. A custom pass can then take only the samplers it reads.

## P3: a shadow pass's own binder and vertex choice

`render/shadow_encoder.dart`: two optional `ShadowEncoder` hooks.

- **`surfaceBinder(item, pass, fragment, transients) → bool`** binds a depth surface's fragment inputs in place of the material's `bindDepthSurface`, which binds its whole parameter block and every sampler. Returning false leaves the draw to the material.
- **`engineVertexFor(item, fragment) → bool`** draws an item through its geometry's engine vertex shader instead of its material's vertex variant. It is for a material whose `Vertex()` moves no vertex, in a pass whose fragment reads none of that hook's outputs. The position math is the same body; the vertex stage then needs no material block or keep-alive per draw.

TtShadows (packages/mcsm_look_scene) uses them for S1's caster maps and the occlusion pass. Each Flutter GPU binding costs a native call, plus a metadata copy at every draw; the TtMesh block has 40 members.

## P4: joints computed and uploaded on demand

Files: `skin.dart`, `render/render_scene.dart` (`RenderItem.skin`, `flushJoints`, `applyJointsTexture`), `components/mesh_component.dart`, `scene.dart` (`render`), `scene_encoder.dart` (the translucent and display-referred records), `render/velocity_pass.dart`.

**Before:** every skinned node computed its joint matrices in the scene pre-pass, each frame, with two `Matrix4` allocations per joint, and `Scene.render` uploaded them all.

**Now:**
- `getJointsTexture` only claims the frame's ring slot.
- The matrices are computed and uploaded by `Skin.flushJointsUpload`, which every pass calls through `RenderItem.flushJoints` before it first binds the texture, and before the pass is submitted.
- A skin no pass draws in a frame (an agent off screen and outside every shadow map) costs nothing. Its claimed slot, never given to the GPU, is reused by the next frame, as 0.24.3 already did for frames that drew nothing.
- The matrices are the same products of the same values, `joint.globalTransform × inverseBind` in place. Joint transforms are final after `Scene.update`, and nothing moves a node before the passes.
- **Caveat:** the velocity pass's previous-frame slot for a skin that was not drawn the frame before holds an older pose. TAA object motion is off in mcsm.

`Skin.debugJointMatrices` and `debugUploadPending` are test hooks.

## P5: first-use pipeline compiles, measured

`render/pipeline_stalls.dart` (new); `scene_encoder.dart` (`resolvePipeline`); `gpu/render_pass_compat.dart` (`drawCompat`, `drawIndexedCompat`).

On Metal a pipeline compiles in two steps, each blocking the UI thread the first time: `createRenderPipeline` registers (compiles) its two shaders (`Shader::RegisterSync` waits on `newLibraryWithSource`), and the first draw with a new pass state (blend, depth, cull, target formats) waits on `newRenderPipelineState` (`RenderPass::GetOrCreatePipeline`). Both are cached for the process; macOS also keeps compiled shaders in a per-app cache on disk (`$(getconf DARWIN_USER_CACHE_DIR)/<bundle id>/com.apple.metal`), so they are slow only on a cold cache (a new or changed shader, an evicted cache).

`PipelineStalls` counts every pipeline build and its time. With `track` on (the player's `--profile`), it also times each draw call, counts those over 1.5 ms as first-draw compiles, and reports both with where the pipeline was built (`onStall`). Off, a draw costs one static bool read.

## P6: warm-up frames that reach every pipeline

`render/pipeline_warm.dart` (new); `scene.dart` (`warmUp`: `beforeRender`, `region`); `scene_encoder.dart` (`submit`); `render/shadow_encoder.dart` (`submit`); `render/draw_order_keys.dart`.

`Scene.warmUp` encodes one frame offscreen and throws it away, so its pipelines build before the scene is shown. P6 makes it reach what a later frame can draw:
- `PipelineWarm.active` is set while the warm-up frame encodes. The shadow encoder then skips its frustum test, so every caster draws. mcsm's own passes do the same (the glow mask and the occlusion pass in packages/mcsm_look_scene).
- `PipelineWarm.alternates(item, material)`, set by the caller around the warm-up, gives other materials the colour pass also draws the item with: the variants a look may switch it to later.
- `beforeRender` runs between the frame's `update(0)` and its render (mcsm's shadow maps and occlusion buffer run outside the render graph).
- A warm-up frame numbers no draw-order key (P1). An object it is first to sort gets a scratch key, so the shown frames' order is that of a run without it.
- `region` stays 64 × 64 by default. That is smaller than any real view, so no paced frame re-presents the warm-up image (pacing re-presents a view's last image only when its size matches).

The warm-up draws only into its own discarded frame. The player runs it in real time only (`--prewarm`), when a scene is first shown.

## Tests

- `test/draw_order_keys_test.dart` covers P1 and P6's scratch keys.
- `apps/mcsm_player/integration_test/fscene_patches_test.dart` covers P4 (GPU).
- `look_shadow_pass_test.dart` checks that the occlusion pass uploads the joints of every skin it draws.
- `packages/mcsm_look_scene/test/shadow_caster_layout_test.dart` checks the P3 surfaces' inputs.

## P7: mip chains on long-lived workers

`lib/src/texture/mipmap_async.dart`. `generateMipChainAsync` sends each chain to one of four worker isolates spawned once, instead of a `compute` isolate per texture. A scene's realize asks for all its textures at once (`ResourceRealizer.preload`); a few hundred isolate spawns together held the UI isolate on the isolate group's locks for 100–300 ms at a time (the player's TownFair host, 2026-10-16). The chain is the same function on the same pixels, so the textures are identical.

## P8: Metal libraries compiled at build time

Files: `fmat/target_shader_bundle.dart` (`precompileMetalShaderBundle`, `metalCompilerIdentity`, `metalPrecompileFlags`, the stamp) and `gpu/web/shader_bundle_generated.dart` (`BackendShader.compiled`, flatbuffer field 6, written only when present).

**What it does:**
- Every bundle a build makes goes through `buildTargetShaderBundleJson`: flutter_scene's engine shaders (`base`), the `.fmat` materials, and mcsm_look_scene's `tt_*` bundles.
- For a macOS target, after trimming, each `metal_desktop` shader's MSL source is compiled with `xcrun -sdk macosx metal` into a `.metallib`, which goes into the new `compiled` field. The source stays.
- **With prismarine's third_party/flutter_engine patch 0004**, the engine loads that library (`newLibraryWithData`) instead of compiling the source at run time (`newLibraryWithSource`). Engines without the patch ignore the field.
- **Without Xcode's Metal Toolchain** (`xcodebuild -downloadComponent MetalToolchain`), bundles carry source only, as before.
- **Recompiles:** the bundle stamp includes the Metal compiler's version and flags, so a toolchain update recompiles.

**Flags:** none, which means the toolchain's defaults: the SDK's macOS (AIR v29 on the macOS 27 SDK) and the newest language.
- That matches the run-time compile pixel for pixel. Captures with the precompiled libraries are byte-identical to the stock engine's source compile.
- Targeting the app's minimum macOS (`-mmacosx-version-min=12.0`, AIR v24) moved 4–20 pixels a frame.
- A library newer than the running macOS fails to load, and the engine then compiles the source.

**Cost:** the app grows ~2.8 MB; the bundle build is ~1 min slower the first time.

## P9: portable maths on the render path

Files: `pubspec.yaml` (a git dependency on prismarine's `prismarine_math`, pinned as mcsm pins it), `camera.dart` (the perspective projection's `tan`, the fit helpers), `texture/mipmap.dart` and `material/material_parameters.dart` (the sRGB ↔ linear `pow`), `scene_encoder.dart` (the LOD field of view), `render/lod.dart`, `scene.dart` (exposure, probe face FoV, near fit), `coplanar_overlaps.dart`, `math_extensions.dart` (the quaternion slerp).

dart:math calls the platform's C library, whose `tan`/`pow`/`atan`/… differ between Apple's arm64 and x86_64 libm, glibc and the MSVC CRT. These calls now go through prismarine_math's port of the Rust libm crate, so the projection and the mip chains are the same bits on every OS and CPU (docs/memory/decision-portable-float.md). `sqrt` and the rest of the exact operations stay dart:math. The rest of the package (the kit, IBL, primitives, splats, particles) is off mcsm's path and unchanged.

- **Checked:** the treehouse D1 capture (10.53/40 s, events, audio) is byte-identical before and after on the Mac (arm64) and on Linux x64.

## P10: parameter sets kept in place

File: `material/material_parameters.dart` (`_assignCopy`, `copyStateFrom`).

**Before:** `setVec2`/`setVec3`/`setVec4`/`setMat4` stored a fresh copy of the value in the parameter record (`assignedValues`) on every call. mcsm's look sets a few dozen constants per material each frame while lights move (TownFairDestroyed's Wither), and each copy lived until the next set: an old map pointing at a new object each time, so every young collection copied them and rescanned the maps (part of the 13 % of wall time GC took there).

**Now:** a name that already holds a vector or matrix of the same type has that copy rewritten in place (`setFrom`); a new name or another type still stores a fresh copy. `copyStateFrom` copies vectors and matrices instead of sharing them, so no two materials hold one record. The uniform bytes written are unchanged; `assignedValues` still returns the values as last set.

## P11: one set of intermediate render targets for every scene

Files: `surface.dart`, `render/render_graph.dart`, `render/depth_prepass.dart`.

**Before:** every `Scene` had its own `Surface`, each view of it a `TransientTexturePool` with a ring of 2 textures per descriptor, kept for as long as the scene lived. mcsm keeps a scene per game scene (72 UI scenes loaded at startup, the shown 3D scene, preloads, the Ep102 recap's copies), each rendering at the full window (3600 × 2026 px at a Retina 1800-point window): HDR scene colour and the display decode in RGBA16F, linear depth in RGBA32F, one RGBA8 target per display step, twice over, plus a swapchain ring of 2. The user's Ep102 run held 3.1–4.1 GB of render targets.

**Now** (`Surface.shareTransients`, off by default; the player turns it on):
- Every surface's views take their intermediates from one process-wide pool (`Surface.sharedTransients`) with one texture per descriptor. The scenes render one after another on one GPU queue, Metal tracks the hazards between them (no heap, default tracking), and no pass reads an attachment a previous frame wrote, so one set serves them all, as one set of render targets serves every scene in a D3D9 engine.
- `Surface.endDisplayFrame()` (once per display frame): shared attachments no frame used for 120 frames go, and so do the swapchain rings and pools of surfaces that rendered nothing for 120 frames (a hidden UI scene); a later frame allocates them again.
- `TransientTexturePool.stamp` / `evictIdle` back the eviction.
- `Surface.forgetLastImage()`: the app skipped a scene's render (it would draw nothing), so GPU pacing must not re-present an older image for it later.
- Linear depth is `r32Float` when the prepass writes no normals (the depth-only shader writes (z, 0, 0, 1); samplers read an R32F target's g, b, a as 0, 0, 1). It was RGBA32F only because Flutter GPU lacked r32Float (the TODO there).

**Checked:** captures byte-identical to before: the treehouse D1 (10.53/40 s, events, audio) and the Ep102 recap (run 20261020-002116 at 24, 31, 45 s: two 3D scenes and the UI scenes, events, audio).

## P12: one GPU copy of each texture file

File: `fscene/realize/resource_realizer.dart`.

**Before:** each realizer decoded and uploaded every texture it realized, so scenes using the same image (the recap's eight Ep101 copies share their characters, the UI scenes their atlases) each held a copy.

**Now** (`ResourceRealizer.shareAssetTextures`, off by default; the player turns it on): an asset-backed texture resource is shared by its asset key and content across realizers (a file path with mcsm's file bundle); loads in flight are joined and results are held weakly. A realized texture is never written after its upload. Captures as P11.

## P14: a submission hook for the GPU pass log

`render/frame_transients.dart`: `GpuSubmissionTracker.debugOnSubmit`, called with each submission's id as it is submitted. The player's `MCSM_GPU_PASS_LOG` (apps/mcsm_player `debug/gpu_pass_log.dart`) names each command buffer by its submitting pass, so the command buffers of a Metal System Trace (one render pass each, ids in submission order) can be read pass by pass. Unset, nothing changes.

## P15: a depth prepass override

`render/depth_prepass.dart`, `scene.dart`: `Scene.depthPrepassOverride` (a `DepthPrepassOverride`) is called in the depth prepass's place each frame it runs (not when it writes normals); returning true means it drew the prepass's outputs itself through `DepthPrepassRun` (the prepass's camera, view-projection, clears, item filter `takes`, pool targets, its encoder `encode(pass, skip:)` and `publish`). `Scene.customPassesWantDepth` says whether an enabled custom pass asks for depth (the prepass's trigger in mcsm). mcsm's shadow occlusion pass draws the opaque TtMesh items anyway, so it writes their linear depth as a second target and the prepass encodes only the rest (as the exe's G-buffer holds the linear depth). Unset, nothing changes.

## P16: display-referred tone mapping

`tone_mapping.dart`, `shaders/flutter_scene_resolve.frag`: `ToneMappingMode.display` (index 5) exposes and clamps like `linear` and writes the colour without the sRGB encode, for a scene buffer that already holds display-encoded colour. mcsm's Tt look blends in display space as the exe does (D3D9, Gamma Correct off), so its scenes resolve this way instead of decoding to linear in a pass of their own and encoding back.

## P17: vec4 parameter sets by identity

`material/material_parameters.dart`: `setVec4` keeps, per name already set as a vec4, its block offset and its kept copy in an identity map, so a repeated set writes them directly. The layout's names are parsed strings and callers pass literals (other objects), so each set compared the strings in three lookups (`_overridden`, `_assigned`, `_layout`); mcsm's look sets thousands a frame. The map is cleared with the layout or the copied state, and a name leaves it when set as another type.

## P18: a render target memory report

`surface.dart`, `render/render_graph.dart`: `Surface.debugMemoryReport()` lists the shared transient pool's textures by descriptor and each live surface's swapchain ring and own pools in bytes (`Surface.debugLabel` names a surface); `TransientTexturePool.debugResidentByDescriptor`. The player logs it at the end of a bounded run.

## P19: two display-step targets in turn

`scene.dart`: the display chain's intermediate outputs alternate between `display_step_0` and `display_step_1` instead of one target per step. Each step reads only the display colour the previous step published (`kDisplayColorBlackboardKey`), so a third target was never read while another step wrote it; mcsm's chain (resolve, glow, depth of field, post colour, SMAA) held four full-size RGBA8 targets, now two.

## P20: what a surface binder may skip

`render/shadow_encoder.dart`: `ShadowEncoder.bindingsEpoch`, bumped each time the encoder clears the pass's bindings for a new pipeline; bindings persist across the draws in between, so a surface binder can bind the frame's shared inputs once per run of one pipeline. `material/material_parameters.dart`: `resolvedSampler(name)`, the texture and sampler `bindSampler` would bind, for a caller that skips a bind its slot already holds. mcsm's shadow maps and occlusion pass bind the atlas, the caster rows, the random lookup, the projector map and the prepass camera once per pipeline run, and a set's diffuse map only when it differs from the previous set's.

## P21: unboxed sort keys in the scene encoder

`scene_encoder.dart`: the opaque and translucent sorts compare doubles through `_compareDoubles` (the same order as `double.compareTo`, which takes a `num` and so boxed its argument on every comparison), and the records' `fade`/`depth` are plain fields (a `late double` field is stored boxed, so each record reset allocated). The opaque sort was the UI isolate's top allocation site (~470,000 boxed doubles a second in WildernessTile).

## P22: mip-chain workers in the app's background role

`texture/mipmap_async.dart` (exported from `fscene.dart`): `mipJobThreadRole`, a pair of functions the app sets before the first texture loads; each mip-chain job calls `lower` on its worker's thread before it builds and `restore` with the result after (the pool thread serves other isolates next). mcsm sets prismarine_jobs' `lowerThreadQos`/`restoreThreadQos`, so texture loads during play stay off the frame's threads: utility QoS on macOS, below normal in EcoQoS on Windows, a higher nice or `SCHED_BATCH` and the lowest best-effort I/O level on Linux. Unset, the jobs run with whatever their thread has, as upstream.

**P22b:** a niced process keeps its threads where they are (prismarine_jobs' `processNiced`). Agents' unattended runs and the land gate run at nice 15; there a utility-QoS thread ranked below every other nice-15 job's default-QoS threads, and on a busy machine the realtime isolate integration test's second session waited over 120 s for its treehouse textures' mip chains (the four workers in `_downsampleColor`/`dpow`, VM-service stacks).

## P23: the mcsm6 engine's capabilities

Files: `lib/src/gpu/impeller/mcsm_engine.dart` (with `dart:ffi` and `dart:io` imports in `impeller/_gpu.dart`), and stubs in `stub/` and `web/`.

The patched engine (prismarine's third_party/flutter_engine, patch 0006) exports `InternalFlutterGpu_McsmFeatures`, a set of bits. This package and its users build against Flutter's own flutter_gpu (the player's vendored copy is only an override), so the capabilities are found by symbol here, through the shim (`gpu.<name>`):
- `mcsmEngineFeatures`: the bits, 0 on Flutter's prebuilt engine and on mcsm5. `MCSM_ENGINE_FEATURES=<mask>` in the environment keeps only those bits (0 makes every caller take the paths it takes on other engines, for A/B runs and byte-identity checks in one build).
- `mcsmMixedColorAttachmentFormats` (bit 1): a pass's pipelines take each colour attachment's own format. Flutter's engine builds every attachment with attachment 0's, so a pass whose targets differ in format needs this, and a backend that binds more than one target (Metal; Impeller's GLES binds only the first).
- `mcsmColorWriteMask` (bit 2) and `mcsmSetColorWriteMask(pass, mask, colorAttachmentIndex:)`: a colour attachment's write mask, part of the pipeline state like the blend.

- `mcsmRetainedDraws` (bit 8, patch 0008) and `McsmDrawList`, `mcsmBeginRecording(pass, list)`, `mcsmEndRecording(pass)`, `mcsmReplay(pass, list, indices, count)`: draws recorded from a pass (everything each sent: pipeline, bindings, vertex and index buffers, counts) and sent again in later passes with the same targets' formats. The buffers and textures stay alive; their contents may change (a caller rewriting a buffer the GPU may still read keeps a copy per frame in flight). `mcsmReplay` passes the indices as a handle: a leaf call taking a typed list's `.address` beside a native-wrapper argument never reached the engine (it returned null) in this Dart.

Nothing in this package changes behaviour with them; mcsm_look_scene's occlusion buffer uses bit 1 (RGBA8 as the exe's, `TtShadows.rgba8Occlusion`) and its occlusion pass bit 8 (retained draws, P24).

## P24: retained draws in the shadow encoder

`render/shadow_encoder.dart`: `ShadowEncoder.retainedDraw` is asked, in the encoder's own order, about each caster it would draw alone (not merged into an instanced batch); returning true means the caller drew it or queued its replay, and the encoder skips it. `beforeOwnDraw` runs before each draw of the encoder's own and at the end of `flush`, so queued replays go first and the draw order stays the encoder's. `invalidatePassState()` makes the encoder bind its pipeline, bindings and cull mode again (and bumps `bindingsEpoch`, P20). Unset, nothing changes. mcsm_look_scene's occlusion pass uses them (`retained_occlusion.dart`).

## P25: render-to-texture views for the game's render textures

Files: `render_view.dart`, `render/scene_pass.dart`, `scene.dart`.

- `RenderView.clearColor`: the scene pass clears the view's scene colour to it (null: transparent black, as before). A Telltale render texture clears to its texture instance's `Render Clear Color` (default opaque black).
- `Scene.renderViews(keepTick: true)`: the call leaves the tick `update` ran for the next call, so the frame's render-to-texture views, rendered before the frame's own view, see the same scene state and the frame's render doesn't tick a second time (a tick refreshes every item's layers from its node, which would undo the look's per-view exclusions).

Unset, nothing changes.

## P26: a material's own blend on the translucent path

Files: `material/material.dart`, `material/preprocessed_material.dart`, `scene_encoder.dart`.

`Material.depthCompareOverride`: the depth test a translucent record draws with in place of the material's own (S1's `Render Depth Test` false draws with none).

`Material.translucentBlendEquation`: the colour blend a translucent record draws with, in place of the premultiplied "over" (ONE, ONE_MINUS_SOURCE_ALPHA) every translucent record gets. The encoder sets it per record where it changes. S1's alpha modes 6/13/14 (DESTCOLOR, ZERO), 7 (ZERO, INVSRCCOLOR) and 9 (REVSUBTRACT, SRCALPHA, ONE) blend in ways the shader's output can't express under "over" [EXE 0x4f67a0]; mcsm_look_scene's TtMesh sets it for them.

Unset, nothing changes.

## P27: joint uploads batched per submission

Files: `skin.dart`.

`Skin.flushJointsUpload` no longer calls `Texture.overwrite` per skin. That call stages the bytes in a new device buffer and records, commits and wakes a command buffer of its own (Impeller's `EncodeAndSubmitOverwrite`): with ~100 skinned items drawn a frame it was ~1 ms of the UI thread, nearly all per-call overhead (Ep103 TheEndMansionLab: 5 % of the main thread in `InternalFlutterGpu_Texture_Overwrite`, of which the data copy was nothing). The matrices now go into `JointUploads`, one staging array for the process; a `rendererSubmissions` before-submit listener uploads what is queued just before the next submission, in one device buffer and one command buffer of `copyBufferToTexture` copies (one blit pass), committed ahead of the pass that reads them. The textures, their ring slots and their bytes are the same as before.

## P28: a pass's own shadow depth surfaces

Files: `render/shadow_encoder.dart`.

`ShadowEncoder.shadowSurfaceFor`: the shadow depth surface a material draws with in this encoder's pass in place of its own (null keeps its own). mcsm_look_scene's occlusion pass draws the opaque TtMesh materials with its occlusion surface through it; before, it rewrote every such material's set of depth surfaces before the pass and back after it, two walks over every opaque material each frame (~1.5 % of the UI thread in TownFairHall).

## P29: a bounds revision

Files: `render/render_scene.dart`, `components/mesh_component.dart`, `components/instanced_mesh_component.dart`.

`RenderScene.boundsRevision` is bumped whenever an item is added or removed or any item's world bounds change (BVH members through `markBvhStructureDirty`/`markBvhBoundsDirty`, the others through the new `noteItemBoundsChanged`). While it holds, every item's `worldBounds` is as it was, so a caller can keep a union of them: mcsm_look_scene's shadow pass keeps its opaque items' box across frames.

## P30: translucent double-sided materials may draw both faces

Files: `material/preprocessed_material.dart`.

`PreprocessedMaterial.translucentDoubleSided`: a double-sided material on the translucent path draws both faces (cull none), as the opaque path does. flutter_scene culls a translucent double-sided surface's back faces (one face per draw keeps its depth sort stable). S1's mesh pass culls back faces unless the set is DoubleSided on the alpha path too [EXE; docs/formats/visual.md "Translucent draws"]: the reticle's verb backings, turned 180° about Y by `ui_reticle_textBlocking*`, show their back face. mcsm_look_scene's TtMesh sets it.

Unset, nothing changes.

## P31: a material change counter

Files: `render/render_scene.dart`.

`RenderItem.materialChanges` is bumped by every `RenderItem.material` change (any item, any scene). While it and `RenderScene.structureRevision` hold, every item has the material it had, so a caller can keep a list of the items whose material is of some kind: mcsm_look_scene's occlusion pass keeps its opaque items instead of looking every scene item's material up each frame (~1.3 % of the UI thread in TownFairHall).

## P32: direct calls in render_pass_compat

Files: `gpu/render_pass_compat.dart`.

Every backend this package builds for (flutter_gpu at Flutter 3.47, the web facade, the stub) has `bindVertexBuffer(view, slot:)`, `bindIndexBuffer(view, type)`, `draw(n, instanceCount:)` and `drawIndexed(n, instanceCount:)`, so the compat helpers call them directly. The dynamic calls with a `NoSuchMethodError` fallback (for older flutter_gpu versions) cost a dynamic dispatch on every draw (~1 % of the UI thread in TownFairHall).

## P33: joint textures written in place (mcsm7)

Files: `skin.dart`, `gpu/*/mcsm_engine.dart`.

On the mcsm7 engine (`mcsmDirectTextureWrites`, feature bit 16) a skin's joint texture is written straight into its memory (`mcsmWriteTextureDirect`: Metal's replaceRegion on the host-visible texture; no staging buffer, no blit, no command buffer), when every submission that may still read that ring slot has completed (`rendererSubmissions.completedThrough`; the slot records the newest submission when the ring moves past it). Otherwise, and on other engines, it joins P27's batch. The bytes and textures are the same. `JointUploads.directWrites`/`batchedWrites` count them.

`mcsm_engine.dart` also has `mcsmPassesPerCommandBuffer` (feature bit 64): a command buffer may hold several render passes in turn (creating one ends the previous one's encoder).

## P34: viewport index on Metal (mcsm7)

Files: `fmat/target_shader_bundle.dart`, `gpu/*/mcsm_engine.dart`.

- A vertex stage that declares `flat out uint mcsm_viewport_index` gets, in the bundle's metal_desktop source, `uint mcsm_viewport_index [[viewport_array_index]]` in place of the `[[user(locnN)]]` output impellerc wrote (`metalViewportIndexBundle`, before P8 compiles the library). impellerc's SPIRV-Cross refuses `gl_ViewportIndex` below MSL 2.1, while the source is compiled with the newest language version. Bundles without it pass unchanged; other backends keep a plain output nobody reads.
- `mcsmViewportArrays` (feature bit 256, macOS/iOS only) and `mcsmSetViewports(pass, viewports, scissors:)`: up to 16 viewports for the draws that follow (patch 0011); false elsewhere, where the caller draws per tile. An empty list goes back to one viewport.
- `mcsmFirstInstanceDraws` (bit 512): flutter_gpu G7's `firstInstance` is one engine call (patch 0012).

## P35: a draw recorder across the graph's passes (perf3)

Files: `render/render_graph.dart`, `render/draw_recorder.dart`.

A `DrawRecorder` installed outside the render graph (`activeDrawRecorder`) stays installed across its passes (the graph used to clear it after each pass even when it had installed none), and `debugGraphPassName` names the pass being executed (null outside the graph). The player's draw census (`MCSM_DRAW_CENSUS`, apps/mcsm_player `debug/draw_census.dart`) records every draw of a frame with its pass this way. Unset, nothing changes.

## P36: the joint pool (perf3)

Files: `skin.dart`.

`JointPool` (off unless `JointPool.enabled`; the player turns it on with `--instancing`): a second copy of the joint matrices of the skins an instanced pass draws, in one square RGBA32F texture (a ring of 3, 128² to start: 4,096 matrices; it grows), each skin at the base it claims when the first instanced pass of a render draws it (`Skin.claimPoolBase`; `Skin.poolBase` afterwards). Those passes read it with a base per instance (mcsm_look_scene's shadow maps by default; the G-buffer and colour passes on request, P37/P38). A caller starts each render's claims in a slot of their own (`JointPool.beginRender`: TtShadows.render, the colour instancer's pass).
- Every other draw keeps the skin's own texture and the body's own lookup. A copy, not a move: with the lookup reading a `joint_base` from FrameInfo, even 0, Metal (which compiles with fast math) gave some vertex positions other bits, and frames changed. Claimed on demand, so a scene that instances nothing pays nothing.
- A claim computes the skin's matrices if no pass did yet this frame (P4) and copies them into the slot's CPU copy. Before each submission the rows copied since the last one go to the GPU: a slot's first upload as a direct write where its readers are done (bit 16, as P33), later ones as a blit of those rows (P27's batch, sent at once). `JointUploads` is made before the pool registers its listener (a listener added while a submission runs the listeners threw).
- A skin the slot can't hold has no place that render (its draws stay single) and the pool grows for the next.

## P37: instanced skinned vertex stages (perf3)

Files: `shaders/flutter_scene_skinned_body.glsl`.

A vertex shader including the skinned body may first define `SKIN_JOINT_BASE` with `SKIN_JOINT_BASE_SET` (the skin's first matrix in a shared joints texture, the joint pool's), `SKIN_CAMERA_TRANSFORM` (default `frame_info.camera_transform`) and `SKIN_VIEW_INDEX` (then the body declares `flat out uint mcsm_viewport_index` after the varyings and writes it, and `gl_ViewportIndex` on Vulkan). mcsm_look_scene's `tt_skinned_tiled.vert` (the shadow maps across atlas tiles) and `tt_skinned_instanced.vert` (the G-buffer pass) take the base per instance; the arithmetic is the body's (captures identical to the single draws'). Without the defines the body preprocesses to the same source as before.

## P38: an opaque instancer (perf3)

Files: `scene_encoder.dart`, `render/instance_batching.dart`.

`SceneEncoder.opaqueInstancer` (an `OpaqueInstancer`; null by default): each opaque record may take a key from it (`keyOf`, after the pipeline is resolved; not for coverage pre-draws or the debug fallback). A key's records sort together (they take the first member's material order key) and draw as one run through `encode(OpaqueRunContext, items)`, the context giving the pass, transients, lighting, camera and the encoder's depth offsets for a material. The encoder forgets its bound state around the run. For materials flutter_scene's own batching can't merge: each item its own material instance, skinned items. mcsm_look_scene's `TtMeshInstancer` (instanced TtMesh colour stages with per-instance constant blocks) is the one user. Unset, nothing changes.

P38 also takes `OpaqueInstancer.minRun`: a key's run shorter than that draws record by record as usual (`opaqueBatchEnd(minInstancerRun:)`).

## P39: a sampler revision (perf3)

Files: `material/material_parameters.dart`.

`MaterialParameters.samplerRevision` is bumped whenever a sampler's texture or options may have changed (`setTexture`, `clearTexture`, a layout refresh, `copyStateFrom`), so a caller can keep what it read from them: mcsm_look_scene's TtMesh instancer keeps each item's instancing key while its material, geometry, pipeline and this revision hold.

## P40: per-draw walks without allocation (perf4)

Files: `material/material_parameters.dart`, `geometry/geometry.dart`.

`MaterialParameters.bind` binds the samplers from a name list and a slot list kept while the sampler map is the same object (same order as the map); it used to walk the map's entries, an iterable, an iterator and a `MapEntry` per sampler on every draw. `Geometry.customAttributeBuffers` returns a shared empty list when there are no custom attributes (every draw's `defaultVertexLayout` walked the empty map). Same binds in the same order.

## P41: a render-order bias per mesh component (render5)

Files: `components/mesh_component.dart`.

`MeshComponent.renderOrderBias` (default 0) is added to the node's `renderOrder` for that component's render items. The look adds a second mesh component to a node for S1's `Render 3D Alpha` depth pre-draw: the same node's transform and skin, sorted just ahead of the node's colour draws. With the default 0 every item's order is the node's, as before.

## P42: translucent depth kept out of the linear depth (ep106b)

Files: `scene.dart`.

`Scene.patchTranslucentDepth` (default true): false skips the `TranslucentDepthPatchPass`, so depth-writing translucent surfaces never reach the linear depth custom passes and depth of field read. S1's depth of field and projected lights read the linear depth the exe makes from the depth buffer right after the opaque prepass, before the alpha pass; its alpha-mesh depth target (AlphaMeshLinearDepth) is never drawn into [ORACLE: apitrace, docs/formats/visual.md "Depth of field"]. mcsm_look_scene turns it off.

## P43: a display-step format (fx3g)

Files: `scene.dart`.

`Scene.displayStepFormat` (default null): when set, the display chain's intermediate steps (all but the last, which writes the output) use that format instead of the output's. S1's glow combine hands FX_PostColor its unclamped colour (the exe's RGBM target holds up to 16) and only PostColor's output saturates, so a vignette or tone curve over a bloomed highlight starts from above 1 [EXE: research/2026-10-14/REPORT-post-effects.md; ORACLE: docs/formats/visual.md "Glow"]. mcsm_look_scene sets RGBA16F on frames where the glow and FX_PostColor both run. Null keeps every step in the output's format, as before.

## P44: shader-bundle includes declared by the hook (fx4)

Files: `fmat/target_shader_bundle.dart`.

`buildTargetShaderBundleJson` scans the manifest's shaders for `#include` (transitively, resolved as impellerc resolves them: the manifest's directory, then the include directories with flutter_scene's `shaders/` last) and declares every file found as a hook dependency before compiling (`shaderBundleIncludeDependencies`). flutter_gpu_shaders already adds the files impellerc lists in its `--depfile` (both the stock and the mcsm engines' impellerc write one in `--shader-bundle` mode, with transitive includes; checked 2026-10-31), so this is a second source that doesn't depend on the compiler writing a depfile: with one that doesn't, an edit to an included `.glsl` alone left the old bundle in place. A shader error throws from the hook and fails `flutter build` (`Target build_hooks failed`, `** BUILD FAILED **`, exit 1) on every rerun.

## P45: updatable geometry rings that wait for the GPU (tri1)

Files: `geometry/mesh_geometry.dart`, `geometry/geometry.dart`, `render/frame_transients.dart`.

An updatable `MeshGeometry` writes each stream into the next buffer of a ring of four, on the CPU, straight into host-visible memory. The ring turned once per write, not per frame, so a geometry updated every tick while frames were paced (the particles: 120 Hz ticks over a GPU two frames behind) came back to a buffer a submitted command buffer still read, and that draw could take half old, half new vertices. Each ring buffer now keeps the newest submission when it was written and when the ring moved past it; when the next buffer may still be read (`GpuWriteHazards.unsafe`), the ring takes a new buffer in front of it instead (up to 64; a grown ring keeps its size). `GpuWriteHazards` counts writes that would have raced, by writer (the player's run log prints them; `gateRings = false`, the player's `MCSM_GPU_RING_GATE=off`, writes in place as before and counts each race). Measured on Ep106 Creepy Mansion (user route, t 140–320): 25,000–157,000 such writes in 3 minutes before, 0 after. Not the cause of the 2026-11-01 white triangles (no visible tear found in the frames), but a real race. `Geometry.debugVertexStreams` for tests.

## P46: GPU pacing re-presents only the image shown last frame (tri1)

Files: `surface.dart`, `scene.dart`.

`Surface.lastSwapchainColorTexture` is null when the surface showed nothing in the previous display frame (`Surface.endDisplayFrame` counts them; held frames call `markShown`). GPU pacing re-presents that image when the GPU is behind; a UI scene that had been closed or hidden for a while and opened again used to flash the picture it showed back then (Ep106: the peek prompt's white arrows from 80 frames earlier, the reticle from 140) whenever its first frame was paced, and under steady GPU load every paced frame could repeat it. Such a frame now renders. `allowStaleImages` (the player's `MCSM_STALE_HOLD=allow`) restores the old behaviour; `staleImages`/`staleBySurface` count the cases; `debugOnStaleImage` is a debug hook (the player's `MCSM_STALE_DUMP`). Without `endDisplayFrame` (captures, tests) nothing changes.
