# Performance E: a patched Flutter GPU (per-draw native cost) — design

2026-10-16. The user approved patching and building the Flutter engine to cut Flutter GPU's per-draw CPU cost, the last milliseconds to 60 fps in TownFair (status-perf: "Left for 60 fps", C2 plan "D2"). Phase 1 (this spec and the plan) reads the engine sources and measures; phase 2 checks out the engine's dependencies, builds and applies the patch. Phase 2 starts only after the main session has freed disk and confirmed.

Plan: `docs/superpowers/plans/2026-10-16-perf-e-engine.md`.

## Engine revision and sources

- Our Flutter is `data/flutter`: 3.47.7 stable, framework abaf9c5, engine revision **deb287481e3ce9468f3434937ced4240a70539ca** (`bin/internal/engine.version`), engine content hash d8a2d6c768c3. The engine lives in the same repo (`engine/src/flutter`) since the monorepo merge.
- `git diff deb287481e HEAD -- engine DEPS` in `data/flutter` is empty, so the sources read below are exactly the shipped engine's. No download was needed to read them.
- Files: `engine/src/flutter/lib/gpu/{render_pass,render_pipeline,shader}.cc`, `lib/gpu/lib/src/*.dart`; Impeller `renderer/pipeline_descriptor.cc`, `renderer/render_pass.cc`, `renderer/backend/metal/{render_pass_mtl,pipeline_library_mtl,shader_library_mtl,pass_bindings_cache_mtl}.mm`.

## What one draw costs today (read from the sources)

Per `RenderPass.draw`/`drawIndexed`, `flutter::gpu::RenderPass::Draw` (render_pass.cc):

1. **Pipeline, rebuilt and looked up every draw** (`GetOrCreatePipeline`):
   - copies the pass's `PipelineDescriptor` (label string, two `std::map`s with heap nodes, shared_ptrs, a vector), then `SetColorAttachmentDescriptors` copies the colour map again;
   - `RenderPipeline::BindToPipelineDescriptor` resolves both shaders by name: `Shader::GetScopedName` builds `"fg:<library>:<entry>"` with `absl::StrCat`, `ShaderLibraryMTL::GetFunction` builds a `ShaderKey` (another string), takes a reader lock and hashes the string;
   - `PipelineLibraryMTL::GetPipeline` takes the descriptor **by value** (a third copy), hashes it (`GetHash` hashes the label and both shader functions' names) and compares it (`IsEqual`: maps, vertex descriptor vectors), and returns a `PipelineFuture` holding an `optional<PipelineDescriptor>` (a fourth copy) and a `shared_future`.
   - Nothing in the pass's pipeline state changes between most draws; the result is the same pipeline.
2. **Every bound resource re-sent with a fresh metadata copy:** the four binding maps hold everything bound since the last `clearBindings` (flutter_scene clears only on a pipeline change, so a draw re-sends the whole set). Each one goes through `BindDynamicResource` with `std::make_unique<ShaderMetadata>(*metadata)`: the block's name string and its member vector (TtMesh's block has 40 members, each with a name string). **On Metal the copy is never read:** `RenderPassMTL::BindDynamicResource` ignores `metadata` and calls the same `Bind` as the non-copying `BindResource`. Only the GLES/Vulkan base `RenderPass` keeps it.
3. **Vertex and index buffers re-sent** each draw (`SetVertexBuffer` → `PassBindingsCacheMTL::SetBuffer`, a `std::map` lookup per buffer per stage).
4. `RenderPassMTL::SetPipeline` sends winding, cull and fill mode to the encoder each draw; then the Metal draw.

Per bind call (`bindTexture`, `bindUniform`): the uniform name crosses FFI as a `Handle` and is converted to a `std::string` (`tonic::StdStringFromDart`), then looked up in the shader's `unordered_map<string, …>`. flutter_scene already caches the `UniformSlot` objects, but a slot is only (shader, name): the native side still converts and hashes the name on every bind. No Flutter GPU native is a leaf call, so each one pays the full Dart→native transition.

## Measured (main sp4 25e143a, release, TownFair dump route 90–125 s, unattended, `--audio=off`, sim isolate)

`--profile` (no sampling), ms p50 / p95:

| t | gap | tick | shadows | scene render | draws (maps / occlusion / ScenePass / TtGlow) | pass CPU per draw |
|---|---|---|---|---|---|---|
| 92–125 | 18.4 / 33.5 | 8.4 | 4.61 | 3.87 | 236 / 300 / 319 / 323 | 6.0 µs |
| 92–108 (the heavy view) | 25.1 / 36.4 | 12.4 | 6.13 | 5.90 | 184 / 344 / 383 / 380 | 7.9 µs |
| 108–125 | 16.8 / 25.2 | 7.5 | 4.29 | 2.84 | 268 / 157 / 172 / 180 | 8.5 µs |

(Draw counts are about half of plan D's: the views and culling changed on sp4 since. The other agents' load on the machine makes absolute times noisy; ratios are the point.)

`sample` of the main thread for 10 s (t 95–105, 314 frames, 403,417 draws; sampling slows the frame by ~30 %), symbolized with the engine dSYM, in ms of main thread:

| Where | ms / 10 s | Per draw |
|---|---|---|
| `RenderPass::Draw` (all) | 748 | 1.85 µs |
| — `GetOrCreatePipeline` | 286 (38 %): shader-name lookups 89, `GetPipeline` 90 (hash 50, compare 20, copy 16), descriptor copies/destructors 56 | 0.71 |
| — `BindDynamicResource` | 124 (17 %): Metal bindings-cache map lookups 77, ObjC retain/release 31 | 0.31 |
| — `SetVertexBuffer` | 100 (13 %): bindings-cache lookups 79 | 0.25 |
| — new/delete/`~ShaderMetadata` + inlined copies | ~110 (15 %) | 0.27 |
| — the Metal draw itself | 80 (11 %) | 0.20 |
| `BindTexture` + `BindUniformDevice` | 174: name conversion 121, map lookups 40 | 0.43 |
| `BindVertexBufferDevice`/`IndexBuffer` | 37 | 0.09 |
| `RenderPass_Begin` | 76 (per pass, not per draw) | |

`--gpu-bench` (synthetic, µs per draw): bare draw 0.871; a texture bound once and re-sent each draw +0.035; a texture bind call per draw +0.15–0.2; a 1-member block bind +0.2; `clearBindings` +0.18; a pipeline switch 1.06. flutter_scene's `(pass as dynamic)` draw path measures the same as a direct call (0.911 vs 0.937), so it is not worth changing.

**Also found (not per draw):** 269 ms of the sample window is `Shader::RegisterSync` waiting for Metal to compile a shader library on first use (`RenderPipeline_Initialize` → `RegisterSync` → `future.get()`), on the UI thread, during play at t ≈ 95–105. That is a one-off hitch per new shader, not per-draw cost; it belongs to a pipeline prewarm at scene load (outside this spec; reported to the main session).

## Design

Three engine changes (E1–E3) in `engine/src/flutter/lib/gpu` only; Impeller is not changed. One Dart change (E4) in a vendored copy of the `flutter_gpu` Dart package. Each is exact: the same pipeline, the same bindings, the same draws reach Metal in the same order, so frames stay byte-identical.

### E1: the pipeline cached per pass and state (C++ only)

- `flutter::gpu::RenderPass` gets a `pipeline_state_version_` counter. Every export that writes pipeline state bumps it: `SetColorBlendEnable`, `SetColorBlendEquation`, `SetDepthWriteEnable`, `SetDepthCompareOperation`, `SetStencilConfig`, `SetCullMode`, `SetPrimitiveType`, `SetWindingOrder`, `SetPolygonMode`.
- `Draw` keeps the last `(RenderPipeline*, version) → shared_ptr<Pipeline>` and reuses it when both match (the common case: an integer compare).
- On a mismatch it looks in a small per-pass list keyed by `(RefPtr<RenderPipeline>, a POD of the pipeline state: cull, winding, primitive, polygon, the colour attachments' blend descriptors, depth and both stencil descriptors)`, and only on a miss runs today's `GetOrCreatePipeline` (unchanged, so the GLES raster-thread path is kept) and appends the result.
- **Why per pass:** the render target (sample count, colour/depth/stencil formats) is fixed for a pass, so it is not part of the key; a pass lives one frame, so a shader hot reload (debug only) can't leave a stale pipeline behind.
- Saves ~0.65 µs per draw (the measured 0.71 minus a compare).

### E2: no metadata copies on Metal; unchanged bindings not re-sent (C++ only)

- `Begin` records whether the backend is Metal.
- **On Metal**, `Draw` binds through `BindResource(stage, type, slot, const ShaderMetadata*, …)`, the overload that takes the reflected metadata by pointer (the shader owns it). `RenderPassMTL` handles both overloads identically; only the allocation and copy go. GLES and Vulkan keep `BindDynamicResource` with the copy, as today.
- **On Metal**, the encoder keeps its bindings between draws (`PassBindingsCacheMTL` exists only to skip redundant sets), so `Draw` sends only the bindings, vertex buffers and index buffer that changed since the previous draw on this pass. Each binding entry gets a dirty flag set by `BindUniform`/`BindTexture`/`BindVertexBuffer`/`BindIndexBuffer`; `ClearBindings` empties the maps (flutter_scene re-binds a full set after it). Other backends record per-command bindings and keep re-sending all of them.
- `SetPipeline` on the Impeller pass is skipped when the pipeline is the one the previous draw set (Metal only: the encoder keeps it).
- Saves ~0.6 µs per draw (copies ~0.27, most of the bindings-cache and buffer re-sends ~0.35).

### E3: binds by resolved slot, and leaf calls (C++ exports)

- `Shader` gets an index table: `InternalFlutterGpu_Shader_ResolveUniformStruct(shader, name)` and `…_ResolveUniformTexture(shader, name)` return a small int (the position in a per-shader list of resolved names; `ResetFrom` re-resolves the list by name, so indices survive a hot reload; a name that disappears binds nothing and returns false, as an unknown name does today).
- New exports without `Handle` arguments: `InternalFlutterGpu_RenderPass_BindUniformIndexed(pass, shader, index, buffer, offset, length)` and `…_BindTextureIndexed(pass, shader, index, texture, min, mag, mip, wrapS, wrapT, maxAnisotropy)`. Same checks and results as the name-based calls.
- `InternalFlutterGpu_RenderPass_DrawIndexedCached`/`DrawCached`: a draw that only succeeds when E1's fast path hits (returns 2 otherwise and does nothing), so Dart can make it a leaf call that never blocks; on 2 Dart calls today's non-leaf draw, which may wait for a Metal pipeline compile. (A leaf call that blocked would stall the isolate group's safepoints: the sim and audio isolates.)
- The existing exports and their behaviour stay, so the stock Dart package still works with the patched engine.

### E4: the Dart side (vendored `flutter_gpu`, `third_party/flutter_gpu`)

- A copy of `engine/src/flutter/lib/gpu/lib` + pubspec at deb287481e, patched (`PATCHES.md`, `mcsm G<n>` markers), used by path from `apps/mcsm_player`, `apps/render_proof`, `third_party/flutter_scene`, `packages/mcsm_look_scene` and `packages/mcsm_slice_scene` (`dependency_overrides` in the apps). `@Native` symbols without an asset resolve through the process (Flutter GPU sets no resolver), so a package copy binds to the same engine functions.
- **Feature detection:** `DynamicLibrary.process().providesSymbol('InternalFlutterGpu_RenderPass_BindUniformIndexed')` once; with the stock engine every call takes today's path, so `play.sh` keeps working until the patched engine is adopted.
- `UniformSlot` resolves its index lazily on its first bind (one `Handle` call per slot, ever; flutter_scene already caches slots per shader and name). `bindUniform`/`bindTexture` then call the indexed exports as `isLeaf: true`.
- `isLeaf: true` also for the calls that take no `Handle` and never block: `bindPipeline`, `bindVertexBuffer`, `bindIndexBuffer`, `clearBindings`, the state setters, and the cached draw.
- Saves the name conversion and lookup (~0.4 µs per bound slot per draw) and ~20–40 ns per FFI transition (measured with `--gpu-bench` after E3/E4).

## Estimate

From the sample (per draw, sampled; the sample inflates the frame ~30 %, so the unsampled saving is ~0.75×):

| Change | Removed per draw (sampled) |
|---|---|
| E1 pipeline cache | ~0.65 µs |
| E2 no copies, no unchanged re-sends | ~0.6 µs |
| E3+E4 resolved slots, leaf calls | ~0.4 µs + FFI transitions |
| **Total** | **~1.6 µs sampled ≈ 1.2 µs unsampled** (of ~2.4 µs native per draw) |

- TownFair today (~1,300 draws a frame): **~1.5–2 ms** per frame; the heavy view (t 92–108, ~1,400 draws, frame 25 ms) ~1.7–2.2 ms. At plan D's counts (~2,300 draws) ~3 ms.
- E1+E2 alone (C++ only, no Dart change) are ~75 % of it.
- `--gpu-bench` targets: bare draw 0.87 → ≤ 0.4 µs; a texture bind call 0.15 → ≤ 0.05 µs; a re-sent unchanged binding 0.035 → ~0.
- Alone this does not make TownFair's heavy view 60 fps (25 ms frame there today); with C2-3 (look constants on the sim, ~1.6 ms) and particles on the sim (~0.6 ms) it closes most of the 92–125 s window (p50 18.4 ms → ~15–16 ms). The heavy view needs the shader prewarm (its p95) and still more paint work.

## Building and using it (phase 2)

**Where:** a separate source tree, never `data/flutter` (the live toolchain): `data/engine/flutter`, a `git clone --shared` of `data/flutter` at deb287481e (shares its objects; ~0.7 GB working tree), plus `data/engine/depot_tools`. Internal disk (APFS, case-insensitive like `data/flutter`). No external volume is mounted now (`/Volumes` has only the Fedora partitions); the exFAT backup drive would need a case-sensitive APFS sparse bundle and would be slow, so it is not recommended.

**Size and time (estimates; checked with `du` as phase 2 goes):**

| Step | Disk | Time |
|---|---|---|
| Metal Toolchain (`xcodebuild -downloadComponent MetalToolchain`; Xcode 27 ships without it, Impeller's own shaders need `metal`) | ~1 GB (system) | 5 min |
| depot_tools | ~0.5 GB | 2 min |
| source tree (shared clone) | ~0.7 GB | 1 min |
| `gclient sync --no-history` without Android, JDK, esbuild, Fuchsia (both mac clang toolchains, both mac Dart SDK prebuilts, Dart, Skia, ANGLE, SwiftShader, ICU, Vulkan deps…) | ~8–11 GB | 20–40 min (network) |
| `out/host_release_arm64` (framework, gen_snapshot, patched SDK, artifacts; release, no LTO, prebuilt Dart SDK, no unit tests) | ~4–6 GB | first build 60–100 min at `-j6` (shared machine); a rebuild after a `lib/gpu` edit 1–3 min |
| player mirror built against it | +~1 GB | ~10 min |
| **Total** | **~15–20 GB; have ≥ 25 GB free before starting** | ~2–3 h first time |

A profile engine (`host_profile_arm64`, for `tool/profile.sh`) would add ~4 GB and another ~60 min; not needed for the release measurements.

**Build target:** macOS arm64, release, `host_release_arm64` (the M2 Pro). Today's app is universal (x86_64 + arm64) because the prebuilt `darwin-x64-release` framework is universal (the directory name is historical); with `--local-engine=host_release_arm64` the Flutter tool sets `ARCHS=arm64` (xcode_build_settings.dart), so the app becomes arm64-only. That is fine on this Mac.

**How the player uses it:** `flutter build macos --release --local-engine-src-path=<…>/data/engine/flutter/engine/src --local-engine=host_release_arm64 --local-engine-host=host_release_arm64` (the tool then takes `FlutterMacOS.xcframework`, `gen_snapshot`, `flutter_patched_sdk_product` and `sky_engine` from that out dir). An env var `MCSM_LOCAL_ENGINE` (path to `engine/src`, set in `.env`) makes `tools/toolchain/env.sh` export it and `play.sh`, `run.sh`, `profile.sh` (release only) and the agents' mirror builds add those flags. Unset, everything builds with the stock engine as today. Switching an existing mirror between engines needs `flutter clean` (or a fresh mirror).

## Fidelity and checks

- No rendering change: the same pipelines and bindings reach Metal. Captures (TownFair route frames, treehouse 10.53/40 s with events and audio, run 013210 frames) are byte-identical between the stock-engine build and the patched-engine build of the same tree; `route_bench --fingerprint` doesn't involve the engine.
- The engine's own `lib/gpu` unit tests (`render_pass_unittests`, `shader_library_unittests`) aren't built by default; the player's integration tests (`fscene_patches_test` and the look tests) run against the patched engine.
- Risks: the local engine must match the Dart SDK of `data/flutter` exactly (same revision, so it does); the shader-library hot reload path (debug only) is covered by per-pass caching and name-based re-resolution.

## Not in scope

- Upstreaming (possible later: E1/E2 are general fixes).
- Impeller changes (`PipelineLibraryMTL::GetPipeline` by value, `PassBindingsCacheMTL`'s `std::map`s): E1/E2 avoid those paths in the common case.
- The shader prewarm (the 269 ms `RegisterSync` stall) and `RenderPass_Begin`'s per-pass cost (76 ms / 10 s): separate items.
