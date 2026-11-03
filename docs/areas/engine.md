# Engine: flutter_scene, the patched Flutter engine and the platforms

## What it is

The port draws through flutter_scene on Flutter GPU (Impeller), on our own patched Flutter engine where one is installed.
macOS renders with Metal; Windows and Linux render with Vulkan where a device works, else GLES.
The player builds and runs on macOS (arm64, x86-64), Linux (x64, arm64) and Windows (x64, arm64); arm64 Linux and Windows are build-only.

## Code

- `third_party/flutter_scene` — flutter_scene 0.24.3 plus our numbered patches (`PATCHES.md`: draw order, binding, joints on demand, prewarm, merged passes, instancing, the joint pool, translucent depth, stale-frame pacing and more); the apps and the `_scene` packages depend on it by path.
- `third_party/flutter_gpu` — the Dart side of Flutter GPU with our patches (`PATCHES.md`), using the patched engine's exports when present and falling back to the stock calls.
- `third_party/flutter_engine` — the engine patches (`patches/`), `build.sh` (macOS), `linux.sh`, `windows.ps1`, `fetch.sh`/`fetch.ps1` and `RELEASE` (the current release tag); its `README.md` is the reference for building, fetching and publishing.
- `tools/gpu_smoke` — checks that Flutter GPU works on an engine and platform (draws, readback, viewport arrays, MRT, instancing).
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
- Per draw, the engine's CPU cost went from about 2 µs (stock) to about 0.6 µs; frames are byte-identical on stock and patched engines.
- `play.sh` (and `linux/play.sh`, `windows/play.ps1`) build on the patched engine whenever one is in `$MCSM_DATA/engine` (fetched or built); `.env` `MCSM_LOCAL_ENGINE=off` builds on stock; `MCSM_LOCAL_ENGINE_NAME` picks the out dir.
- `third_party/flutter_engine/fetch.sh` downloads the release named in `RELEASE` from `$MCSM_ENGINE_REPO` (six targets with SHA-256 sums); the current release is mcsm8.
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
- A slice made on Linux is byte-identical to one made on the Mac.

### Machines

- A Linux workstation with an NVIDIA RTX GPU and Docker runs Linux builds (container `mcsm-linux-player` from `apps/mcsm_player/tool/linux/Dockerfile`), real-GPU Linux runs under a headless compositor, the Wine oracles and the corpus; scripts reach it through `MCSM_WS_HOST` and `MCSM_WS_ROOT`.
- A Windows VM on the workstation builds the Windows player; a Windows laptop with an Intel UHD 620 (`MCSM_TABLET_HOST`) runs real-GPU Windows checks, unattended, treated like a VM.
- Exact commands, paths and accounts for these machines are in the private repo (`private/machines/`); scripts read the settings from the environment or `private/config/` via `tools/toolchain/private_env.sh` or `tools/oracle/machine_config.dart`.

## How to check it

- `tools/gpu_smoke` on each engine and platform after an engine change.
- Captures byte-identical on the stock, the previous and the new engine (D1 and the capture sets, [testing](testing.md)).
- On Vulkan, the validation layer must stay clean (gpu_smoke, treehouse real time, Ep101 routes).
- Windows and Linux builds and the cross-arch checksums are not checked by CI while it is paused; check changes on those paths on the workstation or the Windows VM by hand.

## Open items

- Vulkan's per-command-buffer and per-pass CPU cost is higher than GLES on the UHD 620.
- Bounding frames in flight in the embedder would make the Dart frame limiter unnecessary.
- A Metal binary archive for the remaining pipeline-state compiles at first use.
- Neither Linux nor Windows has been played by hand.
- Impeller's text-shadow cache keys a blurred shadow by the text frame's heap address (`Canvas::AttemptBlurredTextOptimization`, text_shadow_cache.cc), so a reused address draws another text's shadow; the next engine release keys it by content. Captures work around it (player.md).
