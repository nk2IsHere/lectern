# Perf E: a patched Flutter engine for Flutter GPU's per-draw cost

Status: decided 2026-10-16; E1–E4 built 2026-10-17 and made the default for `play.sh` the same day; extended by the mcsm6, mcsm7 and mcsm8 engine releases (the current release is `engine-deb287481e3c-mcsm8`, tag in `third_party/flutter_engine/RELEASE`).

## Decision

Decided 2026-10-16: patch and build the Flutter engine to cut Flutter GPU's per-draw CPU cost, the last milliseconds to 60 fps in crowd scenes after phase D, and ship the build as prebuilt release archives.

Why (read from the engine sources at revision deb287481e and measured with `sample`, ~2.4 µs native per draw):
- `RenderPass::Draw` copied, hashed and looked up a whole pipeline descriptor every draw, with two string-keyed shader lookups, although the pipeline rarely changes between draws;
- every bound resource was re-sent with a `ShaderMetadata` copy that the Metal backend never reads;
- every bind converted the uniform's name from a Dart string and hashed it.

Rulings:

- **Exact changes only:** the same pipelines, bindings and draws reach the GPU in the same order, so frames stay byte-identical to the stock engine.
- **Patches in `engine/src/flutter/lib/gpu` first; Impeller only where needed**, each as a numbered patch file in the repo.
- **The stock engine keeps working:** the vendored Dart package detects the new exports and falls back to the stock calls, and `MCSM_LOCAL_ENGINE=off` builds on the stock engine.
- **A separate source tree**, never the live Flutter SDK; the engine revision matches the SDK's Dart exactly.

Alternatives considered: changing flutter_scene alone (its `(pass as dynamic)` path measured the same as direct calls; the floor was native); upstreaming first (possible later, not a dependency).

## Current design

- **E1:** the pipeline is cached per render pass and pipeline state (a state version bumped by every state setter); a miss runs the stock lookup.
- **E2:** bindings go by metadata pointer, and only bindings, vertex and index buffers that changed since the previous draw are sent; `SetPipeline` is skipped when unchanged.
- **E3:** uniform and texture binds by a slot index resolved once per shader and name; a cached draw that only succeeds on E1's fast path, so Dart can make it a leaf call that never blocks.
- **E4:** `third_party/flutter_gpu`, a vendored copy of the `flutter_gpu` Dart package with patches G1–G8 (`PATCHES.md`): engine detection, slot binds, leaf calls, repeated texture binds skipped, first-instance draws, GPU memory accounting.
- **Later engine patches** (`third_party/flutter_engine/patches/0001–0018`): precompiled Metal shader libraries, the ANGLE program cache on Windows, per-attachment formats, release Dart GC flags, retained draw lists, cheaper draws and passes, GLES MRT, Metal viewport arrays, and Impeller on Vulkan for the Windows and Linux embedders (mcsm8, with GLES as fallback and `MCSM_RENDERER=gles`).
- **Feature bits** (`InternalFlutterGpu_McsmFeatures`) tell the Dart side which paths the running backend has; `MCSM_ENGINE_FEATURES=0` forces the stock paths for A/B runs.
- **Getting it:** `third_party/flutter_engine/fetch.sh` (or `fetch.ps1`) downloads the release for this machine's target into `$MCSM_DATA/engine/<target>/` (release repo from `MCSM_ENGINE_REPO`; `MCSM_ENGINE_ARCHIVE` for an offline file); `build.sh`, `linux.sh` and `windows.ps1` build it from source.
  Six targets: macOS arm64/x86_64, Linux x64/arm64, Windows x64/arm64.
- **Using it:** `tools/toolchain/env.sh` finds a fetched or built engine and `play.sh` (and the Linux and Windows play scripts) build release on it; `MCSM_LOCAL_ENGINE=off` means stock.
  An app built on the patched engine is single-architecture; `apps/mcsm_player/tool/universal_app.sh` joins two.
  Debug builds always use the stock engine.
- **Equivalence:** the treehouse D1 capture (frames, events, `audio.wav`) is byte-identical between the stock and patched engines on the same OS; `tools/gpu_smoke` checks per-draw cost, instancing and G-buffer paths on each backend.
- **Each Flutter upgrade** needs the patches re-applied and new releases built.

## Links

- docs/areas/engine.md, docs/areas/perf.md
- `third_party/flutter_engine/README.md` (targets, build, patches), `third_party/flutter_gpu/PATCHES.md`, `third_party/flutter_scene/PATCHES.md`
- docs/superpowers/specs/2026-10-26-mcsm8-vulkan-desktop-design.md, docs/superpowers/specs/2026-10-13-performance-design.md
