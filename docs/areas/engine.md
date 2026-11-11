# Engine: flutter_scene, the patched Flutter engine and the platforms

## What it is

The port draws through flutter_scene on Flutter GPU (Impeller), on our own patched Flutter engine where one is installed.
macOS renders with Metal; Windows and Linux render with Vulkan where a device works, else GLES.
The player builds and runs on macOS (arm64, x86-64), Linux (x64, arm64) and Windows (x64, arm64); arm64 Linux and Windows are build-only.

## Code

- `third_party/flutter_scene` — flutter_scene 0.24.3 plus our numbered patches (`PATCHES.md`: draw order, binding, joints on demand, prewarm, merged passes, instancing, the joint pool, translucent depth, stale-frame pacing and more); the apps and the `_scene` packages depend on it by path.
- `third_party/flutter_gpu` — the Dart side of Flutter GPU with our patches (`PATCHES.md`), using the patched engine's exports when present and falling back to the stock calls.
- `third_party/flutter_engine` — the engine patches (`patches/`), `build.sh` (macOS), `linux.sh`, `windows.ps1`, `fetch.sh`/`fetch.ps1` and `RELEASE` (the current release tag); its `README.md` is the reference for building, fetching and publishing.
- `tools/gpu_smoke` — checks that Flutter GPU works on an engine and platform (draws, readback, viewport arrays, MRT, instancing, and S2's additions: large uniform blocks, storage buffers, array and 3D textures, texture views, the added formats, multisampled depth reads, compute); `tool/s2_bundle.sh` builds its S2 shaders with the engine's impellerc first.
- `apps/mcsm_player/{macos,linux,windows}` — the runners.

## How it works

### flutter_scene

- Flutter ≥ 3.47 is required; the project uses Flutter 3.47.7 stable (Dart 3.13) from `data/flutter`.
- Scenes load from the slice's `.fscene` documents and GLB prefabs; the player composes prefab instances itself, rebases texture keys to file paths and re-applies the slice's samplers.
- Our materials are `.fmat` GLSL materials built by flutter_scene's build hook; `telltale.*` components are kept through registered codecs.
- Clips bind joints by node name under the bind root; joint 0 comes from the pose layer, `#root` layers are skipped.
- Skinned nodes are culled with exact skinned bounds, not the bind pose.
- Engine changes go into `third_party/flutter_scene` as a new numbered patch with its reason in `PATCHES.md`.

### The patched engine

- The patches cut Flutter GPU's per-draw cost (pipeline cache, retained bindings, slot binds, shared command buffers, direct texture writes), load precompiled Metal shaders, allow mixed colour-attachment formats and a larger Dart new generation in release builds, add viewport arrays, MRT and first-instance draws, and bring Impeller on Vulkan to the Windows and Linux embedders.
- Since mcsm9 they add what S2's frame needs, on Metal and Vulkan only (GLES refuses them): the formats Metal and Vulkan share (float, integer, signed, 10-bit, BC), 2x MSAA, 2D array, 3D and cube-array textures, texture views of mip levels and layers, depth-only render targets and sampled depth, layered passes (the vertex stage picks the layer), indirect draws and dispatches, storage buffers in render passes, compute pipelines with storage buffers and images, whole sampler states (comparison, borders, LOD clamps) and samplers bound apart from textures, texel buffers (with image atomics, whose Metal companion buffer takes an index after the shader's uniform and storage buffers), half, normalized and packed vertex formats with step rates, draw parameters and clip distances, copies between mips and slices, mip generation over layers, and impellerc's per-block uniform limit of 64 KB (Direct3D 11's) with per-shader bundle targets and per-shader options for Metal (preserved invariance, IEEE math) and for spirv-opt (off: its folds aren't IEEE-exact); S2's bundles use only preserved invariance.
- Since mcsm9 Impeller's text-shadow cache reuses a blurred text only for the same content, style and sub-pixel position, so captures are a pure function of the game state without a workaround.
- S2's shader bundles need the engine's own impellerc (the SDK's refuses large uniform blocks and storage resources): `tools/toolchain/env.sh` exports it as `MCSM_IMPELLERC`.
- Per draw, the engine's CPU cost went from about 2 µs (stock) to about 0.6 µs; frames are byte-identical on stock and patched engines.
- `play.sh` (and `linux/play.sh`, `windows/play.ps1`) build on the patched engine whenever one is in `$MCSM_DATA/engine` (fetched or built); `.env` `MCSM_LOCAL_ENGINE=off` builds on stock; `MCSM_LOCAL_ENGINE_NAME` picks the out dir.
- `third_party/flutter_engine/fetch.sh` downloads the release named in `RELEASE` from `$MCSM_ENGINE_REPO` (six targets with SHA-256 sums); the current release is mcsm9.
- An app built on the patched engine is single-architecture; `universal_app.sh` makes a universal macOS app.
- Profile and debug builds run on the stock engine (the patched engine is release-only), so VM-service profiling uses `MCSM_LOCAL_ENGINE=off`.
- Each Flutter upgrade needs the patches re-applied and a rebuild; patch author lines are neutral.

### Backends per platform

- macOS: Metal; Impeller's composite buffers are protected by the player's frame limiter (`metal_frames.dart`).
- Windows and Linux: Vulkan where a device works, GLES (ANGLE on Windows) as fallback, `MCSM_RENDERER=gles` to force it; the engine and the player log which backend runs and its feature bits.
- Shader bundles carry SPIR-V next to GLSL ES 3.00 on Windows and Linux.
- On GLES, `asImage().toByteData()` of a raw Flutter GPU texture gives zeros; captures read back through a Picture instead.
- The Linux runner gives the Dart UI isolate its own thread (GTK's main thread otherwise ran Dart's frame work late).
- The Windows runner's engine switches reach the engine through patch 0007 (the statically linked CRT reads a copy of the environment).
- A machine with no sound device plays on silent with a warning.

### Cross-platform guarantees

- Events and `audio.wav` are bit-identical on macOS arm64, Linux x64 and Windows x64 for the D1 capture and a full Ep101 replay; route fingerprints and corpus fingerprints match Mac and Linux.
- Frames differ only by GPU rounding; compare every frame, not one, when checking a backend.
- A slice made on Linux is byte-identical to one made on the Mac, except S2's Metal bundles, which carry compiled libraries only when sliced on a Mac.

### Machines

- A Linux workstation with an NVIDIA RTX GPU and Docker runs Linux builds (container `mcsm-linux-player` from `apps/mcsm_player/tool/linux/Dockerfile`), real-GPU Linux runs under a headless compositor, the Wine oracles and the corpus; scripts reach it through `MCSM_WS_HOST` and `MCSM_WS_ROOT`.
- A Windows VM on the workstation builds the Windows player; a Windows laptop with an Intel UHD 620 (`MCSM_TABLET_HOST`) runs real-GPU Windows checks, unattended, treated like a VM.
- Exact commands, paths and accounts for these machines are in the private repo (`private/machines/`); scripts read the settings from the environment or `private/config/` via `tools/toolchain/private_env.sh` or `tools/oracle/machine_config.dart`.

## How to check it

- `tools/gpu_smoke` on each engine and platform after an engine change.
- Captures byte-identical on the stock, the previous and the new engine (D1 and the capture sets, [testing](testing.md)).
- On Vulkan, the validation layer must stay clean (gpu_smoke, treehouse real time, Ep101 routes).
- Windows and Linux builds and the cross-arch checksums are not checked by CI while it is paused; check changes on those paths on the workstation or the Windows VM by hand.

## The mcsm10 batch (in progress)

The owner's go (2026-11-11, [decisions](../memory/decisions.md) "Engine releases come in batches"): every engine change our own renderer needs, built for all six targets and released at once. Work happens on the engine checkout's `mcsm-engine` branch (`$MCSM_DATA/engine/flutter`), exported as patches 0023 on; each item's state is kept here until the release, then this section becomes the patch list and the open items below lose what it fixed.

1. A vertex stage without inputs loads (the bundle reader takes a null input list as empty).
2. Storage buffers bound to a pixel stage on Metal.
3. Unsigned (`R32G32B32A32_UINT`) texel buffers bound to a pixel stage on Metal.
4. More bindings per draw: Vulkan's `kMaxBindings` (32, `pipeline_vk.h`) and Metal's flat binding caches (32 slots, patch 0010) raised to what a pulled pass binds (a scene's material arrays, lightmap pages and frame textures: ~50).
5. The binding resend: a pass keeps what it last sent to each storage and uniform slot and sends only changes (`McsmSendStorageBuffers`, the uniforms' `BindResource`).
6. Indirect draws as leaf calls (answered without waiting for a pipeline, as `DrawCached`).
7. sRGB texture views (Metal `newTextureViewWithPixelFormat:`, Vulkan mutable-format images), so S2's sRGB twins and their copies go.
8. The FramebufferBlend pipelines built before a colour format is known (15 validation errors at every start).

## Open items

- Vulkan's per-command-buffer and per-pass CPU cost is higher than GLES on the UHD 620.
- Bounding frames in flight in the embedder would make the Dart frame limiter unnecessary.
- A Metal binary archive for the remaining pipeline-state compiles at first use.
- For the next engine release: Flutter GPU's draw resends every S2 binding each draw (`McsmSendStorageBuffers`, the uniforms' `BindResource`); keeping what the pass last sent per slot, and answering an indirect draw without waiting for a pipeline (so it can be a leaf call), would cut ~1.5 ms of a heavy S2 shot's record ([perf](perf.md) "Open items").
- For the next engine release (found by our renderer's pulled passes, the own-renderer design in [specs](../superpowers/specs/2026-11-11-own-renderer-design.md)): a shader bundle whose vertex stage declares no inputs crashes the bundle reader (a null `ShaderInput` list; pulled vertex stages keep a float input of 0–191 for it); storage buffers bound to a pixel stage crash in Metal's `setFragmentBuffer` (pulled pixel stages read their material from a 64 KB uniform block instead); an `R32G32B32A32_UINT` texel buffer bound to a pixel stage crashes in `setFragmentTexture`.
- For the next engine release: texture views that change an RGBA8 texture's format between UNORM and sRGB (Metal's `newTextureViewWithPixelFormat:`, Vulkan's mutable-format images). S2 draws and samples several targets through sRGB views, which Flutter GPU can't make, so each such target has an sRGB twin and the runner copies bytes between the two through a buffer (`s2_runner_srgb.dart`); at the owner's 3600 × 2074 window those copies are two blit passes a frame of 0.47 and 0.83–0.92 ms of GPU time on the reference Mac (dump 5's shot), and the twins and their staging buffer hold ~120 MB; with the views both go, and FinalResolve could draw straight into the presentation texture ([perf](perf.md) "Open items").
- Neither Linux nor Windows has been played by hand.
- On Metal (mcsm9), every start logs 15 Impeller validation errors, "Could not create render pipeline for FramebufferBlend Pipeline: … a color attachment whose pixel format is MTLPixelFormatInvalid": the framebuffer-fetch pipelines of the advanced blend modes are built before a colour format is known. Nothing the player draws uses those modes; for the next engine release.
- S2's additions: a texture view tracks its own subresources' layout on Vulkan, which holds while views rest in shader-read between passes; storage buffers and indirect draws aren't recorded into draw lists; a 3D texture is no render target and gets no Vulkan mip generation; Metal has no sampler LOD bias; storage-image format support and the vertex attribute divisor are per device; first-instance draws (0012) assume a step rate of one.
